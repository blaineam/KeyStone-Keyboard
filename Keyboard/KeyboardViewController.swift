// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

final class KeyboardRootView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
/// A faint light wash and hairline along the top of a themed keyboard so its edge reads as designed, not cut.
final class TopEdgeView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    private let line = UIView()
    override init(frame: CGRect) { super.init(frame: frame); addSubview(line) }
    required init?(coder: NSCoder) { fatalError() }
    func tint(_ c: UIColor) {
        let g = layer as! CAGradientLayer
        g.colors = [UIColor.clear.cgColor, UIColor.clear.cgColor]      // no coloured glow: just a faint neutral hairline
        line.backgroundColor = UIColor.gray.withAlphaComponent(0.25)
    }
    override func layoutSubviews() { super.layoutSubviews(); line.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1 / max(traitCollection.displayScale, 1)) }
}
/// iOS 26 fades the edges of scroll views under bars, which showed up as a blurry strip at the top of every panel.
func hideScrollEdgeEffects(in view: UIView) {
    if #available(iOS 26.0, *), let sv = view as? UIScrollView {
        sv.topEdgeEffect.isHidden = true; sv.bottomEdgeEffect.isHidden = true
        sv.leftEdgeEffect.isHidden = true; sv.rightEdgeEffect.isHidden = true
    }
    for v in view.subviews { hideScrollEdgeEffects(in: v) }
}
final class PassthroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

class KeyboardViewController: UIInputViewController, KeyGridDelegate {
    /// Where the word lists are read from. The keyboard's own bundle; tests point it at theirs.
    nonisolated(unsafe) static var resourceBundle = Bundle.main
    var engineReady: Bool { engine != nil }
    var currentPage: Page { page }
    var keyboardHeight: CGFloat { heightConstraint.constant }
    private let settings = Settings.shared
    let bar = SuggestionBar()
    let grid = KeyGrid()
    private let overlay = PassthroughView()
    var panel: UIView?
    var topPanel: UIView?
    weak var sink: TextSink?
    private var heightConstraint: NSLayoutConstraint!

    private var page = Page.letters
    private var shift = ShiftState.off
    private var autoShifted = false
    private var lastShiftTap = Date.distantPast

    private(set) var engine: SuggestionEngine?
    private(set) var emojiIndex: EmojiIndex?
    private var decoder: SwipeDecoder?
    private var history = EditHistory()
    private var lastAutocorrect: (typed: String, corrected: String, terminator: String)?
    /// A word changed as a full stop was typed. If a web address ending comes next, the change is taken back.
    private var dotCorrection: (typed: String, corrected: String)?
    private var swipeAlternatives: (word: String, alts: [String])?
    private var pendingResult = SuggestionResult()
    private let impact = UIImpactFeedbackGenerator(style: .light)
    static var defaultUserLexiconURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("user-lexicon.json")
    }
    private var userLexiconURL = KeyboardViewController.defaultUserLexiconURL
    private var learnedSinceSave = 0
    let clipboard = ClipboardStore()
    private var tokenEdited = false
    var proxy: UITextDocumentProxy { textDocumentProxy }

    // MARK: Lifecycle

    override func loadView() {
        let v = KeyboardRootView(frame: .zero, inputViewStyle: .keyboard)
        v.allowsSelfSizing = true
        inputView = v
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        grid.delegate = self; grid.overlay = overlay
        for v in [bar, grid, overlay] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        overlay.addSubview(grid.popup); overlay.addSubview(grid.alternates)
        grid.popup.isHidden = true; grid.alternates.isHidden = true
        heightConstraint = view.heightAnchor.constraint(equalToConstant: 260); heightConstraint.priority = .defaultHigh
        let barH = bar.heightAnchor.constraint(equalToConstant: 44); barHeight = barH
        NSLayoutConstraint.activate([
            heightConstraint, barH,
            bar.topAnchor.constraint(equalTo: view.topAnchor), bar.leadingAnchor.constraint(equalTo: view.leadingAnchor), bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.topAnchor.constraint(equalTo: bar.bottomAnchor), grid.leadingAnchor.constraint(equalTo: view.leadingAnchor), grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            overlay.topAnchor.constraint(equalTo: view.topAnchor), overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor), overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        bar.onPick = { [weak self] in self?.pick($0) }
        bar.onTool = { [weak self] in self?.tool($0) }
        bar.onShowTools = { [weak self] in self?.gridTick(); self?.toolsPinned = true; self?.bar.showTools() }
        bar.onSwipe = { [weak self] down in self?.stepNumberRow(down: down) }
        bar.onDigit = { [weak self] d in self?.gridTick(); self?.typeText(d) }
        bar.onLongPress = { [weak self] in self?.gridTick(); self?.showSettings() }
        bar.onHandleTap = { [weak self] in guard let self else { return }; self.setNumberRowLevel((self.settings.numberRowLevel + 1) % 3) }
        settings.onChange = { [weak self] in self?.settingsChanged() }
        ProStore.shared.onChange = { [weak self] in self?.settingsChanged() }
        Diag.startWatchdog()
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (self: KeyboardViewController, _) in self.rebuildKeys(animated: false) }   // landscape uses shorter rows
        ProStore.shared.start()
        for (dir, _) in [(UISwipeGestureRecognizer.Direction.left, 0), (.right, 1)] {
            let g = UISwipeGestureRecognizer(target: self, action: #selector(threeFingerSwipe(_:)))
            g.direction = dir; g.numberOfTouchesRequired = 3; g.cancelsTouchesInView = false; view.addGestureRecognizer(g)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitVerticalSizeClass.self, UITraitHorizontalSizeClass.self]) { (vc: KeyboardViewController, _) in vc.refreshAppearance(); vc.rebuildKeys(animated: false) }
        impact.prepare()
        view.layer.cornerRadius = 0; view.layer.masksToBounds = false     // square, solid: rounded corners only let the host app's background show
        for (v, top) in [(extTop, true), (extBottom, false)] {
            v.isUserInteractionEnabled = false; v.translatesAutoresizingMaskIntoConstraints = false
            view.insertSubview(v, at: 0)
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                         { let h = v.heightAnchor.constraint(equalToConstant: top ? 0 : 200); if top { extTopHeight = h }; return h }(),
                                         top ? v.bottomAnchor.constraint(equalTo: view.topAnchor) : v.topAnchor.constraint(equalTo: view.bottomAnchor)])
        }
        topEdge.isUserInteractionEnabled = false; topEdge.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topEdge)
        NSLayoutConstraint.activate([topEdge.topAnchor.constraint(equalTo: view.topAnchor), topEdge.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                                     topEdge.trailingAnchor.constraint(equalTo: view.trailingAnchor), topEdge.heightAnchor.constraint(equalToConstant: 16)])
        NotificationCenter.default.addObserver(forName: UIPasteboard.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pasteboardChanged() }
        }
        loadData()
        rebuildKeys(animated: false)
    }
    private let topEdge = TopEdgeView()
    private let themeBack = UIView()
    private let themeFade = CAGradientLayer()
    private func layoutThemeFade() {
        let h = max(view.bounds.height, 1)
        themeFade.frame = themeBack.bounds
        // Solid to the top edge (rounded, see fitTopExtension); fades only into the globe band below.
        themeFade.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        themeFade.locations = [0, NSNumber(value: Double(1 - 12 / h)), 1]
        themeBack.layer.mask = themeFade
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); if view.window?.traitCollection.userInterfaceStyle != lastWindowStyle { refreshAppearance() }; CATransaction.begin(); CATransaction.setDisableActions(true); layoutThemeFade(); CATransaction.commit(); fitTopExtension() }
    private let extTop = UIView(), extBottom = UIView()
    private var extTopHeight: NSLayoutConstraint?
    /// iOS draws its own rounded sheet behind the keyboard and starts our view a little below the sheet's top. That strip is
    /// drawn by the system outside this extension and has never taken a theme colour, so a coloured theme rounds its own top
    /// corners to sit inside the sheet as a card instead of meeting it at a square edge.
    private func fitTopExtension() {
        extTop.backgroundColor = nil; extTopHeight?.constant = 0
        themeBack.layer.cornerRadius = 20; themeBack.layer.cornerCurve = .continuous
        themeBack.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    }
    /// Another app (or this field) copied something. With auto-save on we read it now; otherwise just flag it.
    private func pasteboardChanged() {
        if hasFullAccess, settings.clipboardAuto, panel == nil { clipboard.capture() }
        bar.setClipboardBadge(!settings.clipboardAuto && clipboard.hasUnseenChange)
    }
    private var barHeight: NSLayoutConstraint!

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        SharedFlags.setAsync(SharedFlags.fullAccessKey, hasFullAccess)
        Diag.resumeWatchdog()
        DispatchQueue.main.async { [weak self] in self?.refreshAppearance() }     // the container exists by now
        let before = ProStore.cachedPro; ProStore.reloadTestOverride(); if before != ProStore.cachedPro { settingsChanged() }
        // This process can stay alive for days. A purchase made in the app reaches it through the shared keychain, and StoreKit is
        // asked again each time the keyboard appears in case the update listener missed it.
        ProStore.shared.syncFromShared()
        Task { await ProStore.shared.refresh() }
        tailValid = false; refreshAppearance(); refreshReturnKey(); refreshState()
        if hasFullAccess, settings.clipboardAuto { clipboard.capture() }
        bar.setClipboardBadge(!settings.clipboardAuto && clipboard.hasUnseenChange)
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        refreshAppearance()         // the host's keyboard appearance and the window's style are settled by now
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated); saveLearning(); saveScore();
    }
    // The host reports every edit we make back to us. Ignore those echoes; only react when something else changed the text.
    private var idleOfLocalEdits: Bool { Date().timeIntervalSince(lastLocalEdit) > 0.6 }
    override func textDidChange(_ textInput: UITextInput?) {
        externalChange(); guard idleOfLocalEdits else { return }
        refreshAppearance(); refreshReturnKey(); refreshState()
    }
    override func selectionDidChange(_ textInput: UITextInput?) { externalChange(); guard idleOfLocalEdits else { return }; refreshState() }
    private func externalChange() { if Date().timeIntervalSince(lastLocalEdit) > 0.6 { tailValid = false } }

    private nonisolated static func loadResources(userURL: URL) -> (SuggestionEngine, SwipeDecoder, EmojiIndex)? {
        guard let lexURL = resourceBundle.url(forResource: "en.lex", withExtension: "txt"),
              let emojiURL = resourceBundle.url(forResource: "emoji.en", withExtension: "tsv"),
              let lexText = try? String(contentsOf: lexURL, encoding: .utf8),
              let emojiText = try? String(contentsOf: emojiURL, encoding: .utf8) else { return nil }
        let proper = resourceBundle.url(forResource: "casing.en", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(ProperForms.init(text:)) ?? ProperForms()
        let lex = Lexicon(tsv: lexText, extraWords: proper.words), emoji = EmojiIndex(tsv: emojiText)
        // Mapped, not read: the table is searched in place.
        let next = resourceBundle.url(forResource: "next.en", withExtension: "txt").flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }.map(NextWords.init(data:)) ?? NextWords()
        return (SuggestionEngine(lexicon: lex, user: UserLexicon.load(from: userURL), emoji: emoji, proper: proper, nextWords: next), SwipeDecoder(lexicon: lex), emoji)
    }
    private func loadData() {
        let url = userLexiconURL
        Task { @MainActor [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { Self.loadResources(userURL: url) }.value
            guard let self, let (engine, decoder, emoji) = loaded else { return }
            self.engine = engine; self.decoder = decoder; self.emojiIndex = emoji
            self.refreshState()
            self.loadSystemLexicon()
        }
    }
    /// The user's own text replacements (Settings > General > Keyboard > Text Replacement) and the names in their contacts,
    /// as iOS hands them to keyboards. A contact name that is also an ordinary word ("Will", "Rose") is left alone.
    private func loadSystemLexicon() {
        requestSupplementaryLexicon { [weak self] lexicon in
            let pairs = lexicon.entries.map { ($0.userInput, $0.documentText) }
            DispatchQueue.main.async {
                guard let self, let engine = self.engine else { return }
                self.engineLock.lock(); defer { self.engineLock.unlock() }
                for (typed, text) in pairs {
                    let key = typed.lowercased()
                    guard !key.isEmpty, !key.contains(" "), text != key else { continue }
                    if text.lowercased() == key { if engine.lexicon.contains(key) || engine.proper[key] != nil { continue } }
                    engine.proper.add(typed: key, replacement: text)
                }
            }
        }
    }
    // MARK: Typing score (counts only; nothing typed is stored)
    private var score = Settings.shared.typingScore
    private var scoreDirty = 0
    private var lastScoreError = Date.distantPast
    private func scoreTyped() {
        guard settings.scoreEnabled else { return }
        if let m = score.typed() { bar.flash("Streak \(m)"); if settings.haptics { impact.impactOccurred(intensity: 1) } }
        noteScoreChange()
    }
    private func scoreDeleted() {
        guard settings.scoreEnabled, Date().timeIntervalSince(lastScoreError) > 0.8 else { return }   // holding delete counts once
        lastScoreError = Date(); score.deleted(); noteScoreChange()
    }
    private func noteScoreChange() { scoreDirty += 1; if scoreDirty >= 40 { saveScore() } }
    func saveScore() { scoreDirty = 0; let s = score; ioQueue.async { Settings.shared.typingScore = s; SharedFlags.saveScore(s); Diag.flush() } }
    func resetScore() { score.reset(); saveScore() }
    var currentScore: TypingScore { score }

    /// Snapshots the learned words under the lock, then writes the file on a background queue.
    func saveLearning() {
        guard let e = engine else { return }
        engineLock.lock(); let snapshot = e.user; engineLock.unlock()
        learnedSinceSave = 0
        let url = userLexiconURL
        ioQueue.async { snapshot.save(to: url) }
    }
    private let ioQueue = DispatchQueue(label: "keystone.io", qos: .utility)
    func resetLearning() { engine?.user = UserLexicon(); try? FileManager.default.removeItem(at: userLexiconURL) }

    // MARK: Layout

    private var isPad: Bool { traitCollection.userInterfaceIdiom == .pad }
    private var compact: Bool { !isPad && traitCollection.verticalSizeClass == .compact }
    /// Emoji, clipboard and writing panels are no taller than the keyboard they replace.
    var panelMinHeight: CGFloat { isPad ? 340 : (compact ? 200 : 262) }
    /// Asks iOS not to hold back touches near the screen edges, so P and A register as quickly as the middle keys.
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [] }   // was .all (build 23); removed to test whether the deferral gates touches
    private var rowHeight: CGFloat { isPad ? 64 : (compact ? 33 : 54) }
    private var returnInfo: (title: String, accent: Bool) {
        switch proxy.returnKeyType ?? .default {
        case .go: return ("Go", true); case .search, .google, .yahoo: return ("Search", true); case .send: return ("Send", true)
        case .done: return ("Done", true); case .next: return ("Next", true); case .join: return ("Join", true)
        case .route: return ("Route", true); case .continue: return ("Continue", true); case .emergencyCall: return ("Emergency", true)
        default: return ("", false)
        }
    }

    private func charKeys(_ chars: [String], units: CGFloat = 1) -> [KeyView] {
        chars.map { c in KeyView(spec: KeySpec(kind: .char(c), units: units), text: cased(c)) }
    }
    private func cased(_ c: String) -> String { page == .letters && shift != .off ? c.uppercased() : c }

    /// What the host field wants. Number, decimal and phone pads get a pad; URL, email and Twitter fields get their own bottom row.
    private var fieldType: UIKeyboardType { proxy.keyboardType ?? .default }
    private var isNumericPad: Bool { [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad].contains(fieldType) }
    /// A password, code or card field, also while the app shows what is typed in it. Undo keeps nothing from it.
    private var isSecretField: Bool {
        if proxy.isSecureTextEntry == true { return true }
        guard let content = proxy.textContentType.flatMap({ $0 }) else { return false }
        return [.password, .newPassword, .oneTimeCode, .creditCardNumber, .creditCardSecurityCode, .creditCardExpiration,
                .creditCardExpirationMonth, .creditCardExpirationYear].contains(content)
    }
    /// Fields where words are not prose: no autocorrect, suggestions, learning or swipe typing.
    private var isPlainField: Bool {
        isNumericPad || fieldType == .URL || fieldType == .emailAddress || isSecretField || proxy.textContentType.flatMap({ $0 }) == .username
    }
    /// Apps turn autocorrection off where words are not the person's own prose, such as a password they show in clear text.
    private var learnsHere: Bool { !isPlainField && proxy.autocorrectionType != .no }

    private func numericRows() -> [(CGFloat, [KeyView])] {
        let u: CGFloat = 10.0 / 3
        func row(_ cs: [String]) -> (CGFloat, [KeyView]) { (0, cs.map { KeyView(spec: KeySpec(kind: .char($0), units: u), text: $0) }) }
        var rows = [row(["1", "2", "3"]), row(["4", "5", "6"]), row(["7", "8", "9"])]
        let del = KeyView(spec: KeySpec(kind: .delete, units: u), text: "")
        switch fieldType {
        case .phonePad:
            rows.append(row(["*", "0", "#"]))
            rows.append((0, [KeyView(spec: KeySpec(kind: .char("+"), units: 5), text: "+"), KeyView(spec: KeySpec(kind: .delete, units: 5), text: "")]))
        case .decimalPad:
            let sep = Locale.current.decimalSeparator ?? "."
            rows.append((0, [KeyView(spec: KeySpec(kind: .char(sep), units: u), text: sep), KeyView(spec: KeySpec(kind: .char("0"), units: u), text: "0"), del]))
        default:
            rows.append((0, [KeyView(spec: KeySpec(kind: .char("0"), units: 2 * u), text: "0"), del]))
        }
        return rows
    }

    private func buildRows() -> [(CGFloat, [KeyView])] {
        if isNumericPad { return numericRows() }
        let showNum = settings.showsNumberRow && !isNumericPad && topPanel == nil     // never under the GIF or emoji search
        var rows: [(CGFloat, [KeyView])] = []
        let digits = charKeys(KeyboardData.numberRow)
        let del = KeyView(spec: KeySpec(kind: .delete, units: 1.5), text: "")
        func fnRow(_ left: KeyKind, _ leftTitle: String, _ chars: [String]) -> (CGFloat, [KeyView]) {
            (0, [KeyView(spec: KeySpec(kind: left, units: 1.5), text: leftTitle)] + charKeys(chars, units: 1.4) + [del])
        }
        switch page {
        case .letters:
            if showNum { rows.append((0, digits)) }
            rows.append((0, charKeys(KeyboardData.lettersEN[0])))
            rows.append((0.5, charKeys(KeyboardData.lettersEN[1])))
            let shiftKey = KeyView(spec: KeySpec(kind: .shift, units: 1.5), text: ""); shiftKey.shiftState = shift
            rows.append((0, [shiftKey] + charKeys(KeyboardData.lettersEN[2]) + [del]))
        case .numbers:
            rows.append((0, digits)); rows.append((0, charKeys(KeyboardData.numbersPage[0])))
            if showNum { rows.append((0, charKeys(KeyboardData.symbolsPage[0]))) }
            rows.append(fnRow(.page(.symbols), "#+=", KeyboardData.numbersPage[1]))
        case .symbols:
            if showNum { rows.append((0, digits)) }
            rows.append((0, charKeys(KeyboardData.symbolsPage[0]))); rows.append((0, charKeys(KeyboardData.symbolsPage[1])))
            rows.append(fnRow(.page(.numbers), "123", KeyboardData.symbolsPage[2]))
        case .developer:
            if showNum { rows.append((0, digits)) }
            for r in KeyboardData.developerPage { rows.append((0, charKeys(r))) }
            // Developer rows are full-width key rows; the delete key sits in the last row.
            let tab = KeyView(spec: KeySpec(kind: .tab, units: 1.5), text: "")
            rows[rows.count - 1].1 = [tab] + charKeys(Array(KeyboardData.developerPage[2].prefix(7))) + [del]
        }
        var bottom: [KeyView] = [KeyView(spec: KeySpec(kind: .page(page == .letters ? .numbers : .letters), units: 1.3), text: page == .letters ? "123" : "ABC")]
        var spaceUnits: CGFloat = 10 - 1.3 - 2.1
        func extra(_ t: String, _ units: CGFloat) { bottom.append(KeyView(spec: KeySpec(kind: .char(t), units: units), text: t)); spaceUnits -= units }
        if settings.emojiKey, fieldType != .URL { bottom.append(KeyView(spec: KeySpec(kind: .emoji, units: 1), text: "")); spaceUnits -= 1 }
        switch fieldType {
        case .URL: extra(".", 1); extra("/", 1); extra(".com", 1.8)
        case .emailAddress: extra("@", 1.2); extra(".", 1.2)
        case .twitter: extra("@", 1.2); extra("#", 1.2)
        default: break
        }
        if needsInputModeSwitchKey { bottom.append(KeyView(spec: KeySpec(kind: .globe, units: 1), text: "")); spaceUnits -= 1 }
        bottom.append(KeyView(spec: KeySpec(kind: .space, units: spaceUnits), text: "space"))
        let r = returnInfo
        bottom.append(KeyView(spec: KeySpec(kind: .returnKey, units: 2.1, accent: r.accent), text: r.title))
        rows.append((0, bottom))
        return rows
    }

    func rebuildKeys(animated: Bool) {
        let rows = buildRows()
        grid.rowHeight = rowHeight
        grid.letterRowOffset = (page == .letters && settings.showsNumberRow && !isNumericPad && topPanel == nil) ? 1 : 0
        for r in rows { for k in r.1 { k.twoTone = settings.twoTone } }
        grid.setRows(rows.map { (indent: $0.0, keys: $0.1) })
        barHeight.constant = topPanel != nil ? (topPanel is GifPanel || topPanel is ClipEditorPanel ? (compact ? 96 : 134) : (compact ? 76 : 100)) : (isPad ? 52 : (compact ? 32 : 44))
        bar.setHandleVisible(settings.numberRowMode == .swipe)
        applyTools()
        let total = max(barHeight.constant + CGFloat(rows.count) * rowHeight + 6, panel != nil ? panelMinHeight : 0)   // panels keep their height when settings change under them
        if animated && heightConstraint.constant != total {
            heightConstraint.constant = total
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) { self.view.superview?.layoutIfNeeded(); self.view.layoutIfNeeded() }
        } else { heightConstraint.constant = total }
    }
    private func applyTools() {
        var t: [SuggestionBar.Tool] = []
        if settings.toolAI { t.append(.ai) }
        if settings.toolGIF { t.append(.gif) }
        if !settings.emojiKey { t.append(.emoji) }      // one emoji button: the key, or the toolbar when the key is off
        if settings.toolClipboard { t.append(.clipboard) }
        if settings.developerPage { t += [.developer, .tab] }
        if settings.toolSettings { t.append(.settings) }
        bar.setDigitMode(settings.digitsInBar)
        bar.setUndoRedoVisible(settings.toolUndoRedo)
        bar.setTools(t); bar.setUndoRedo(canUndo: history.canUndo, canRedo: history.canRedo)
    }
    private func applyShiftToKeys() {
        guard page == .letters else { return }
        for r in grid.rows { for k in r.keys {
            switch k.spec.kind {
            case .char(let c): k.setText(shift != .off && c.count == 1 && c.first!.isLetter ? c.uppercased() : c)
            case .shift: k.shiftState = shift
            default: break
            }
        } }
    }
    private func refreshAppearance() {
        let theme = Theme.current
        // The theme tints the system's own keyboard material instead of replacing it, so the keyboard shares one backdrop with
        // iOS's globe/mic band and the strip above; there is no hard edge to see.
        // iOS does not deliver touches that land on fully transparent parts of a keyboard extension, so a tap in the gap between
        // keys was lost on the System theme. A background that is almost, but not quite, clear makes every point touchable.
        let touchable = UIColor(white: 0.5, alpha: 0.02)
        // The colour goes on the toolbar and key area, never the root view: a background on the root view switches off the system's
        // keyboard material inside it, which left the keyboard darker than the strips iOS draws above and below.
        // A coloured theme is painted by a backdrop view that fades out at the top and bottom edges, so it blends into the strips
        // iOS draws above and below the keyboard (which an extension cannot colour) instead of meeting them at a hard line.
        view.backgroundColor = nil
        if themeBack.superview == nil {
            themeBack.isUserInteractionEnabled = false; themeBack.frame = view.bounds; themeBack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.insertSubview(themeBack, at: 0)
        }
        themeBack.backgroundColor = theme.background; themeBack.isHidden = theme.background == nil
        layoutThemeFade()
        grid.backgroundColor = touchable; bar.backgroundColor = touchable
        extBottom.backgroundColor = nil; fitTopExtension()
        // The views behind the keyboard stay clear: colouring them filled in the theme's rounded top corners with square ones.
        var host = view.superview; var depth = 0
        while let h = host, depth < 8 { h.backgroundColor = nil; host = h.superview; depth += 1 }
        topEdge.isHidden = true            // no edge blur: panels use glass headers instead
        bar.applyTheme()
        topEdge.tint(theme.text)
        let wanted: UIUserInterfaceStyle
        if let forced = theme.style { wanted = forced }
        else {
            switch proxy.keyboardAppearance ?? .default {
            case .dark: wanted = .dark
            case .light: wanted = .light
            default: wanted = .unspecified
            }
        }
        lastWindowStyle = view.window?.traitCollection.userInterfaceStyle
        if view.overrideUserInterfaceStyle != wanted { view.overrideUserInterfaceStyle = wanted }
        // Keys read the style when they are built, and a key built before it joined the window saw "unspecified" (light). Whatever
        // changed, bring every key up to date, so a dark system never keeps light keys.
        grid.refreshKeyColors()
    }
    /// The system's own style for the keyboard window, which our override on the view does not touch. A change here means the
    /// system switched between light and dark while the keyboard was alive.
    private var lastWindowStyle: UIUserInterfaceStyle?
    private func settingsChanged() { refreshAppearance(); rebuildKeys(animated: true); refreshState() }

    /// A swipe up opens the number row one step (digits in the toolbar space, then digits plus toolbar); a swipe down closes it.
    func stepNumberRow(down: Bool) {
        guard settings.numberRowMode == .swipe, topPanel == nil else { return }
        setNumberRowLevel(settings.numberRowLevel + (down ? -1 : 1))
    }
    func gridVerticalSwipe(down: Bool) { stepNumberRow(down: down) }

    func setNumberRowLevel(_ requested: Int) {
        let t0 = ProcessInfo.processInfo.systemUptime; defer { Diag.record("numberRow", (ProcessInfo.processInfo.systemUptime - t0) * 1000) }
        guard settings.numberRowMode == .swipe, topPanel == nil else { return }
        let level = min(max(requested, 0), 2), old = settings.numberRowLevel
        guard level != old else { return }
        settings.numberRowLevel = level           // remembered for next time
        gridTick()
        bar.setDigitMode(level == 1)
        if level == 1 { scheduleSuggestions() } else if old == 1 { scheduleSuggestions() }
        guard (old == 2) != (level == 2) else { return }     // only the digit row under the toolbar changes the keys
        setNumberRow(visible: level == 2)
    }

    private func setNumberRow(visible: Bool) {
        // On the letters page the digit row slides in or out; the other keys just move. Other pages rebuild.
        guard page == .letters, topPanel == nil, panel == nil else { rebuildKeys(animated: true); return }
        let digits = visible ? charKeys(KeyboardData.numberRow) : []
        digits.forEach { $0.twoTone = settings.twoTone }
        grid.setNumberRow(digits, visible: visible, animated: true)
        grid.letterRowOffset = visible ? 1 : 0
        let total = barHeight.constant + CGFloat(grid.rows.count) * rowHeight + 6
        heightConstraint.constant = total
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut]) { self.view.superview?.layoutIfNeeded(); self.view.layoutIfNeeded() }
    }

    // MARK: State, suggestions, auto-shift

    private var typingAllowed: Bool {
        proxy.autocorrectionType != .no && panel == nil && !isPlainField
    }

    /// Cheap work happens now; the suggestion bar is refreshed once typing pauses (a burst of keys costs one update).
    func refreshState() { updateAutoShift(); scheduleSuggestions() }
    private var lastFieldType = UIKeyboardType.default
    private func refreshReturnKey() {
        if fieldType != lastFieldType {      // a different kind of field: start on the page it expects
            lastFieldType = fieldType
            page = fieldType == .numbersAndPunctuation ? .numbers : .letters; shift = .off
            rebuildKeys(animated: true); return
        }
        // The return key's label depends on the host field.
        if let rk = grid.rows.last?.keys.last, case .returnKey = rk.spec.kind, rk.text != returnInfo.title { rebuildKeys(animated: false) }
    }
    private var suggestWork: DispatchWorkItem?
    private func scheduleSuggestions() {
        suggestWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.updateSuggestions() }
        suggestWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: w)   // only when typing pauses, never between fast keystrokes
    }
    private var pendingToken = ""
    // Where the finger landed for each letter of the word being typed. Autocorrect reads a tap near the border of two keys as
    // either letter; a tap in the middle of a key is trusted. Only kept while the word is typed straight through.
    private var trail: [TouchPoint] = []
    private var trailToken = ""
    private func noteTap(before token: String, typed: String) {
        if token.isEmpty { trail = []; trailToken = "" }
        guard token == trailToken else { trail = []; trailToken = "\u{0}"; return }      // edited some other way: stop trusting it
        let p = page == .letters ? grid.tapPoint : nil
        trail.append(p.map { TouchPoint(x: Double($0.x), y: Double($0.y)) } ?? TouchPoint(x: -9, y: -9))
        trailToken = token + typed
    }
    private func touches(for token: String) -> [TouchPoint]? { token == trailToken && trail.count == token.count ? trail : nil }
    /// The user asked for the tools instead of next-word predictions; holds until they type another word.
    private var toolsPinned = false

    private func updateSuggestions() {
        suggestGen += 1          // anything still being looked up is now stale
        if settings.digitsInBar { return }
        bar.setUndoRedo(canUndo: history.canUndo, canRedo: history.canRedo)
        guard settings.suggestions, panel == nil, !isPlainField else { bar.showTools(); return }
        let token = currentToken()
        if token.isEmpty {
            if let s = swipeAlternatives { bar.show(SuggestionResult(slots: s.alts.map { Suggestion($0, .word) })); return }
            // After a finished word and one space: the words likely to come next.
            let before = ctxBefore()
            if settings.nextWord, !toolsPinned, let engine, before.hasSuffix(" "), !before.hasSuffix("  ") {
                engineLock.lock(); let next = engine.predictions(before: before); engineLock.unlock()
                if !next.isEmpty {
                    pendingResult = SuggestionResult(); pendingToken = ""
                    bar.show(SuggestionResult(slots: next.map { Suggestion($0, .word) })); return
                }
            }
            pendingResult = SuggestionResult(); pendingToken = ""; bar.showTools(); return
        }
        toolsPinned = false
        guard let engine else { bar.showTools(); return }
        // The lookup runs off the main thread so a tap is never kept waiting; only the newest result is shown.
        let gen = suggestGen, swaps = settings.emojiSwaps, prev = previousWord(before: token), taps = touches(for: token)
        let noCorrect = proxy.autocorrectionType == .no || !settings.autocorrect
        suggestQueue.async { [weak self] in
            guard let self else { return }
            self.engineLock.lock(); var r = engine.suggest(for: token, emojiSwaps: swaps, after: prev, touches: taps); self.engineLock.unlock()
            if noCorrect { r.autocorrect = nil }
            DispatchQueue.main.async { [weak self] in
                guard let self, gen == self.suggestGen else { return }
                self.pendingResult = r; self.pendingToken = token
                self.bar.show(r)
            }
        }
    }
    private let suggestQueue = DispatchQueue(label: "keystone.suggest", qos: .userInitiated)
    private let engineLock = NSLock()
    private var suggestGen = 0

    /// The text in front of the word being typed, and the word that precedes it.
    private func textBefore(_ token: String) -> String { String(ctxBefore().dropLast(token.count)) }
    private func previousWord(before token: String) -> String? { SuggestionEngine.context(before: textBefore(token)).previous }
    /// Records a word the keyboard wrote for the user (a correction, a pick from the bar, a swipe).
    private func observe(_ word: String, before: String) {
        guard let engine, learnsHere else { return }
        engineLock.lock(); engine.observe(word: word, before: before, byHand: false); engineLock.unlock()
        learnedSinceSave += 1
        if learnedSinceSave >= 20 { saveLearning() }
    }

    private func currentToken() -> String {
        let before = ctxBefore()
        var chars: [Character] = []
        for ch in before.reversed() { if ch.isLetter || ch == "'" || ch == "’" { chars.append(ch) } else { break } }
        var token = String(chars.reversed())
        let rest = before.dropLast(token.count)
        if token.count >= 2, rest.last == ":", (rest.dropLast().last.map { $0.isWhitespace } ?? true) { token = ":" + token }
        return token
    }

    private func shouldCapitalize() -> Bool {
        let before = ctxBefore()
        switch proxy.autocapitalizationType ?? .none {
        case .none: return false
        case .allCharacters: return true
        case .words: return before.isEmpty || before.last!.isWhitespace
        case .sentences:
            if before.isEmpty || before.last == "\n" { return true }
            guard before.last == " " else { return false }
            let trimmed = before.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty || ".!?".contains(trimmed.last!) || trimmed.hasSuffix("\n")
        @unknown default: return false
        }
    }
    private func updateAutoShift() {
        guard settings.autoCap, page == .letters, shift != .caps, sink == nil else { return }
        let want = shouldCapitalize()
        if want, shift == .off { shift = .once; autoShifted = true; applyShiftToKeys() }
        else if !want, shift == .once, autoShifted { shift = .off; autoShifted = false; applyShiftToKeys() }
    }


    // MARK: Local copy of the text before the cursor
    // The host applies our edits asynchronously, so reading its context right after an edit returns stale text.
    // Typing fast then made autocorrect delete the wrong characters. We track the tail ourselves and only
    // re-read the host when the user moves the cursor or the field changes under us.
    private var tail = ""
    private var tailValid = false
    private var lastLocalEdit = Date.distantPast
    func ctxBefore() -> String {
        if !tailValid { tail = textDocumentProxy.documentContextBeforeInput ?? ""; tailValid = true }
        return tail
    }
    private func ins(_ s: String) {
        proxy.insertText(s)
        if tailValid { tail += s; if tail.count > 240 { tail = String(tail.suffix(180)) } }
        lastLocalEdit = Date()
        scheduleHostCheck()
    }
    /// Half a second after the last edit, compares what we think we typed with what the host app actually holds.
    /// A difference means the host dropped or reordered input, which the typing log records.
    private var hostCheck: DispatchWorkItem?
    private func scheduleHostCheck() {
        hostCheck?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.tailValid, Date().timeIntervalSince(self.lastLocalEdit) > 0.4 else { return }
            let host = self.textDocumentProxy.documentContextBeforeInput ?? ""
            let n = min(12, min(host.count, self.tail.count))
            guard n > 0 else { return }
            if host.suffix(n) != self.tail.suffix(n) {
                Diag.bump("hostMismatch"); Diag.log("HOST DIFFERS in the last \(n)ch")
                self.tail = host; self.tailValid = true            // trust the host from here
            }
        }
        hostCheck = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }
    private func del(invalidate: Bool = false) {
        proxy.deleteBackward()
        if invalidate || !tailValid { tailValid = false } else { tail.removeLast(tail.isEmpty ? 0 : 1); if tail.isEmpty { tailValid = false } }
        lastLocalEdit = Date()
    }
    private func moveCursor(_ n: Int) {
        proxy.adjustTextPosition(byCharacterOffset: n); tailValid = false; lastLocalEdit = Date()
    }

    // MARK: Editing primitives (all edits go through here so undo/redo sees them)

    /// Remembers an edit for undo. A password or code field is left out, and edits from before it no longer fit what is there.
    private func record(_ op: EditOp, coalesce: Bool = false) {
        if isSecretField { history.clear() } else { history.record(op, coalesce: coalesce) }
    }
    func insert(_ s: String, coalesce: Bool = false) {
        ins(s)
        record(EditOp(inserted: s), coalesce: coalesce)
    }
    func replaceBeforeCursor(_ old: String, with new: String) {
        // Only the part that differs is edited: fewer round trips to the host, so fast typing stays in step.
        let o = Array(old), n = Array(new)
        var p = 0
        while p < o.count, p < n.count, o[p] == n[p] { p += 1 }
        for _ in 0..<(o.count - p) { del() }
        if p < n.count { ins(String(n[p...])) }
        record(EditOp(removed: old, inserted: new))
    }
    private func apply(_ op: EditOp) {
        for _ in 0..<op.removed.count { del() }
        if !op.inserted.isEmpty { ins(op.inserted) }
        lastAutocorrect = nil; swipeAlternatives = nil
        bar.setUndoRedo(canUndo: history.canUndo, canRedo: history.canRedo)
    }
    func undo() { if let op = history.undo() { apply(op); gridTick(); refreshState() } }
    func redo() { if let op = history.redo() { apply(op); gridTick(); refreshState() } }
    @objc private func threeFingerSwipe(_ g: UISwipeGestureRecognizer) { g.direction == .left ? undo() : redo() }

    /// Replaces the typed word with its autocorrection when one is pending. Returns the terminator-aware result.
    private func applyAutocorrect(terminator: String) -> Bool {
        guard settings.autocorrect, typingAllowed, let engine else { return false }
        let all = ctxBefore()
        let run = String(all.reversed().prefix { !$0.isWhitespace }.reversed())          // everything since the last space
        // "disciples church." followed by "com" was a site's name all along: put it back the way it was typed.
        if let d = dotCorrection, SuggestionEngine.domainEndings.contains(currentToken().lowercased()), terminator != ".",
           all.hasSuffix(d.corrected + "." + currentToken()) {
            let ending = currentToken()
            replaceBeforeCursor(d.corrected + "." + ending, with: d.typed + "." + ending)
            engineLock.lock(); engine.user.reject(typed: d.typed, replacement: d.corrected); engineLock.unlock()
            dotCorrection = nil
            return false
        }
        dotCorrection = nil
        guard !tokenEdited, terminator != "/" else { return false }
        // A finger one row too high on the number row: "th3" is "the".
        if run.contains(where: \.isNumber), let fix = { engineLock.lock(); defer { engineLock.unlock() }; return engine.numberRowSlip(for: run) }() {
            replaceBeforeCursor(run, with: fix + terminator)
            observe(fix, before: String(all.dropLast(run.count)))
            lastAutocorrect = (run, fix, terminator)
            return true
        }
        let token = currentToken()
        guard !token.isEmpty, !token.hasPrefix(":") else { return false }
        // Web and mail addresses, paths and file names are typed on purpose, letter by letter.
        if SuggestionEngine.insideAddress(runBefore: String(run.dropLast(token.count))) { return false }
        // Units and endings typed straight after a number ("5mins", "10pts", "3rd") are left as typed.
        if SuggestionEngine.followsDigit(runBefore: String(run.dropLast(token.count))) { return false }
        if terminator == ":", ["http", "https", "ftp", "mailto", "tel", "sms"].contains(token.lowercased()) { return false }
        let corrected = pendingToken == token ? pendingResult.autocorrect : { engineLock.lock(); defer { engineLock.unlock() }; return engine.suggest(for: token, emojiSwaps: false, after: previousWord(before: token), touches: touches(for: token)).autocorrect }()
        guard let corrected else { return false }
        Diag.log("autocorrect \(token.count)ch -> \(corrected.count)ch")
        let before = textBefore(token)
        replaceBeforeCursor(token, with: corrected + terminator)
        if corrected.contains(" ") {            // a missed space put back: two words, each learned on its own
            var lead = before
            for w in corrected.split(separator: " ") { observe(String(w), before: lead); lead += w + " " }
        } else {
            engineLock.lock(); engine.user.accept(typed: token, replacement: corrected); engineLock.unlock()
            observe(corrected, before: before)
        }
        lastAutocorrect = (token, corrected, terminator)
        if terminator == "." { dotCorrection = (token, corrected) }
        return true
    }
    private func learnCurrentToken() {
        let token = currentToken()
        guard let engine, learnsHere, !token.isEmpty, !token.hasPrefix(":") else { return }
        let before = textBefore(token)
        engineLock.lock(); engine.observe(word: token, before: before, byHand: true); engineLock.unlock(); learnedSinceSave += 1
        if learnedSinceSave >= 20 { saveLearning() }
    }

    // MARK: Typing

    private func typeText(_ s: String) {
        if let sink {
            sink.sinkType(sink.preservesCase ? s : s.lowercased())
            if sink.preservesCase, shift == .once { shift = .off; autoShifted = false; applyShiftToKeys() }
            return
        }
        swipeAlternatives = nil
        if !(s.count == 1 && (s.first!.isLetter || s == "'" || s == "’")) { tokenEdited = false }
        let isLetter = s.count == 1 && (s.first!.isLetter || s == "'" || s == "’")
        if isLetter { noteTap(before: currentToken(), typed: s) }
        if s == "/" { _ = applyAutocorrect(terminator: "/") }           // only ever takes back a change to a site's name
        if !isLetter, ".,!?;:".contains(s), applyAutocorrect(terminator: s) {
            // corrected word + punctuation inserted together
        } else if page == .developer, s.count == 1, let ch = s.first {
            lastAutocorrect = nil
            switch PairedInsertion.edit(typing: ch, before: ctxBefore(), after: proxy.documentContextAfterInput ?? "") {
            case .stepOver: moveCursor( 1)
            case .insert(let t, let back): insert(t); moveCursor( -back)
            case .plain(let t): insert(t)
            case .deletePair: break
            }
        } else {
            if !isLetter { learnCurrentToken() }
            lastAutocorrect = nil
            insert(s, coalesce: isLetter)
            scoreTyped()
        }
        if shift == .once { shift = .off; autoShifted = false; applyShiftToKeys() }
        // As on the stock keyboard, an apostrophe typed from the numbers page goes straight back to the letters ("don't").
        if (s == "'" || s == "’"), autoReturnsToLetters { backToLetters() }
        refreshState()
    }
    /// The numbers and symbols pages are a detour: a space or return after punctuation, or an apostrophe, returns to the letters.
    /// Fields that asked for numbers and punctuation stay where they are.
    private var autoReturnsToLetters: Bool { (page == .numbers || page == .symbols) && sink == nil && fieldType != .numbersAndPunctuation && !isNumericPad }
    private func backToLetters() { page = .letters; shift = .off; rebuildKeys(animated: false); updateAutoShift() }

    private func handleSpace() {
        if let sink { sink.sinkType(" "); return }
        defer { if autoReturnsToLetters { backToLetters() } }
        swipeAlternatives = nil
        defer { tokenEdited = false }
        let before = ctxBefore()
        if applyAutocorrect(terminator: " ") {
        } else if settings.doubleSpacePeriod, !isPlainField, before.hasSuffix(" "), !before.hasSuffix("  "),
                  let prev = before.dropLast().last, !prev.isWhitespace, !".!?,;:".contains(prev), before.dropLast().count > 0 {
            replaceBeforeCursor(" ", with: ". ")
            lastAutocorrect = nil
        } else {
            learnCurrentToken(); lastAutocorrect = nil
            insert(" ")
        }
        refreshState()
    }

    private func handleReturn() {
        if let sink { sink.sinkSubmit(); return }
        swipeAlternatives = nil
        _ = applyAutocorrect(terminator: "\n")
        if lastAutocorrect?.terminator != "\n" { learnCurrentToken(); insert("\n") }
        lastAutocorrect = nil
        if autoReturnsToLetters { backToLetters() }
        refreshState()
    }

    private func pick(_ s: Suggestion) {
        gridTick()
        if let sw = swipeAlternatives, currentToken().isEmpty {     // replace the word that was just swiped
            let before = ctxBefore()
            if before.hasSuffix(sw.word + " ") {
                replaceBeforeCursor(sw.word + " ", with: s.text + " ")
                swipeAlternatives = (s.text, sw.alts.filter { $0 != s.text } + [sw.word])
            }
            refreshState(); return
        }
        let token = currentToken()
        switch s.kind {
        case .typed:
            if learnsHere, pendingToken == token, let fix = pendingResult.autocorrect {     // choosing what was typed over a correction teaches it
                engineLock.lock(); engine?.user.reject(typed: token, replacement: fix); engineLock.unlock()
            }
            learnCurrentToken(); lastAutocorrect = nil
            pendingResult.autocorrect = nil
            insert(" ")
        case .word, .correction:
            let before = textBefore(token)
            replaceBeforeCursor(token, with: s.text + " "); lastAutocorrect = nil
            if s.kind == .correction, learnsHere { engineLock.lock(); engine?.user.accept(typed: token, replacement: s.text); engineLock.unlock() }
            observe(s.text, before: before)
        case .emoji:
            replaceBeforeCursor(token, with: s.text + " "); lastAutocorrect = nil; remember(emoji: s.text)
        case .shortcode:
            replaceBeforeCursor(token, with: s.text); lastAutocorrect = nil; remember(emoji: s.text)
        }
        if shift == .once { shift = .off; autoShifted = false; applyShiftToKeys() }
        refreshState()
    }
    func remember(emoji: String) { settings.recentEmoji = [emoji] + settings.recentEmoji.filter { $0 != emoji } }

    /// Inserts text coming from a panel (emoji picker, AI result, GIF link).
    func insertFromPanel(_ s: String) { swipeAlternatives = nil; lastAutocorrect = nil; insert(s); refreshState() }

    // MARK: Deleting

    private func deleteBackwardOnce() {
        if !currentToken().isEmpty { tokenEdited = true }
        let selected = proxy.selectedText
        let before = ctxBefore()
        if let la = lastAutocorrect, before.hasSuffix(la.corrected + la.terminator) {      // undo an autocorrection
            replaceBeforeCursor(la.corrected + la.terminator, with: la.typed + la.terminator)
            engineLock.lock(); engine?.user.reject(typed: la.typed, replacement: la.corrected); engineLock.unlock()
            tokenEdited = true; lastAutocorrect = nil; return
        }
        lastAutocorrect = nil
        if let sel = selected, !sel.isEmpty { del(invalidate: true); record(EditOp(removed: sel)); return }
        guard let last = before.last else { del(); return }
        if settings.developerPage, page == .developer, PairedInsertion.backspace(before: before, after: proxy.documentContextAfterInput ?? "") != nil {
            moveCursor( 1); del(); del()
            record(EditOp(removed: String(last) + (proxy.documentContextAfterInput?.first.map(String.init) ?? "")))
            return
        }
        del()
        record(EditOp(removed: String(last)), coalesce: true)
    }

    // MARK: KeyGridDelegate

    var swipeTypingEnabled: Bool { settings.swipeTyping && !isPlainField && page == .letters && decoder != nil && panel == nil }

    func hapticTick() { if settings.haptics { impact.impactOccurred(intensity: 0.7); impact.prepare() } }
    func gridTick() {
        hapticTick()
        if settings.keyClick { UIDevice.current.playInputClick() }
    }

    func gridPrefersNeighbour(touched: String, neighbour: String, nearness: Double) -> Bool {
        guard settings.autocorrect, sink == nil, !isPlainField, proxy.autocorrectionType != .no, let engine,
              let t = touched.first, let n = neighbour.first else { return false }
        return engine.prefersNeighbour(prefix: currentToken(), touched: t, neighbour: n, nearness: nearness)
    }

    func gridPrefersVertical(touched: String, neighbour: String, borderDistance: Double) -> Bool {
        guard settings.autocorrect, sink == nil, !isPlainField, proxy.autocorrectionType != .no, let engine,
              let t = touched.first, let n = neighbour.first else { return false }
        let before = ctxBefore()
        let run = String(before.reversed().prefix { $0.isASCII && ($0.isLetter || $0.isNumber) }.reversed())
        if t.isNumber {
            guard SuggestionEngine.letterBelowDigit[t] == Character(n.lowercased()), borderDistance < engine.tuning.digitZone else { return false }
            let lead = before.dropLast(run.count)
            let afterNumber = run.isEmpty && lead.reversed().drop { $0 == " " }.prefix { $0.isLetter || $0.isNumber }.contains { $0.isNumber }
            return engine.prefersLetterBelowDigit(run: run, afterNumber: afterNumber, digit: t, nearness: 1 - borderDistance / engine.tuning.digitZone)
        }
        guard SuggestionEngine.digitAboveLetter[Character(t.lowercased())] == n, borderDistance < engine.tuning.letterTopZone else { return false }
        return engine.prefersDigitAboveLetter(run: run, letter: t, nearness: 1 - borderDistance / engine.tuning.letterTopZone)
    }

    func gridTap(_ spec: KeySpec, text: String) {
        switch spec.kind {
        case .char: typeText(text)
        case .shift:
            let now = Date()
            if shift == .caps { shift = .off }
            else if shift == .once, now.timeIntervalSince(lastShiftTap) < 0.35 { shift = .caps }
            else { shift = shift == .off ? .once : .off }
            autoShifted = false; lastShiftTap = now; applyShiftToKeys()
        case .page(let p): page = p; shift = .off; rebuildKeys(animated: false); updateAutoShift()
        case .space: handleSpace()
        case .returnKey: handleReturn()
        case .emoji: showEmojiPanel()
        case .tab: typeText("\t")
        case .delete, .globe: break
        }
    }

    func gridDelete() { if let sink { sink.sinkDelete(); return }; swipeAlternatives = nil; scoreDeleted(); deleteBackwardOnce(); refreshState() }
    func gridDeleteWord() {
        if let sink { sink.sinkDelete(); return }
        swipeAlternatives = nil; lastAutocorrect = nil
        let before = ctxBefore()
        var chars = Array(before); var n = 0
        while let c = chars.last, c.isWhitespace { chars.removeLast(); n += 1 }
        while let c = chars.last, !c.isWhitespace { chars.removeLast(); n += 1 }
        let removed = String(before.suffix(n))
        for _ in 0..<max(n, 1) { del() }
        if !removed.isEmpty { record(EditOp(removed: removed)) }
        refreshState()
    }
    func gridDeleteSentence() {
        if let sink { sink.sinkDelete(); return }
        swipeAlternatives = nil; lastAutocorrect = nil
        let before = ctxBefore()
        var chars = Array(before); var n = 0
        while let c = chars.last, c.isWhitespace { chars.removeLast(); n += 1 }          // trailing space
        while let c = chars.last, !".!?\n".contains(c) { chars.removeLast(); n += 1 }   // back to the previous sentence end
        let removed = String(before.suffix(n))
        for _ in 0..<max(n, 1) { del() }
        if !removed.isEmpty { record(EditOp(removed: removed)) }
        refreshState()
    }
    private let cursorImpact = UIImpactFeedbackGenerator(style: .medium)
    func gridCursorMode(active: Bool) { if active, settings.haptics { cursorImpact.impactOccurred() } }
    func gridMoveCursor(by n: Int) { if let sink { sink.sinkMoveCaret(by: n); return }; moveCursor( n); lastAutocorrect = nil; swipeAlternatives = nil; scheduleSuggestions() }

    func gridSwipe(unitPath: [CGPoint]) {
        guard let decoder else { return }
        if let sink, let w = decoder.decode(unitPath.map { SwipePoint(x: Double($0.x), y: Double($0.y)) }, limit: 1).first?.word {
            let keepCase = sink.preservesCase && shift != .off
            sink.sinkType(keepCase ? w.prefix(1).uppercased() + w.dropFirst() : w)
            if keepCase, shift == .once { shift = .off; autoShifted = false; applyShiftToKeys() }
            return
        }
        let results = decoder.decode(unitPath.map { SwipePoint(x: Double($0.x), y: Double($0.y)) }, limit: 5)
        guard let top = results.first else { return }
        func styled(_ w: String) -> String { engine?.display(w, like: shift != .off ? "Aa" : "a") ?? (shift != .off ? w.prefix(1).uppercased() + w.dropFirst() : w) }
        let word = styled(top.word)
        let before = ctxBefore()
        let lead = (before.last.map { !$0.isWhitespace && !"([{“\"'".contains($0) } ?? false) ? " " : ""
        lastAutocorrect = nil
        insert(lead + word + " ")
        observe(word, before: before + lead)
        swipeAlternatives = (word, results.dropFirst().prefix(3).map { styled($0.word) })
        if shift == .once { shift = .off; autoShifted = false; applyShiftToKeys() }
        updateAutoShift(); updateSuggestions()
    }

    func gridAlternates(for text: String) -> [String] {
        let base = text.lowercased()
        guard let alts = KeyboardData.alternates[base] else { return [] }
        return page == .letters && shift != .off ? alts.map { $0.uppercased() } : alts
    }
    func gridGlobe(view: UIView, event: UIEvent?) { if let event { handleInputModeList(from: view, with: event) } }

    // MARK: Tools

    private func tool(_ t: SuggestionBar.Tool) {
        gridTick()
        switch t {
        case .settings: showSettings()
        case .undo: undo()
        case .redo: redo()
        case .developer:
            guard ProStore.cachedPro else { showProPanel(for: "Developer symbols"); return }
            page = page == .developer ? .letters : .developer; shift = .off; rebuildKeys(animated: true)
        case .tab: typeText("\t")
        case .clipboard: showClipboardPanel()
        case .ai: showAIPanel()
        case .gif: ProStore.cachedPro ? showGifPanel() : showProPanel(for: "GIF search")
        case .emoji: showEmojiPanel()
        }
    }

    // MARK: Writing tools source

    func aiSource() -> (String, Bool) {
        if let sel = proxy.selectedText, !sel.isEmpty { return (sel, true) }
        let before = ctxBefore()
        let para = before.components(separatedBy: "\n").last ?? before
        return (para.trimmingCharacters(in: .whitespaces), false)
    }
    func replaceAISource(with result: String, selected: Bool) {
        if selected { del(invalidate: true); insert(result); refreshState(); return }
        let before = ctxBefore()
        let para = before.components(separatedBy: "\n").last ?? before
        replaceBeforeCursor(para, with: result)
        refreshState()
    }

    // MARK: Panels

    func present(_ v: UIView, belowBar: Bool = false, minHeight: CGFloat = 0) {
        dismissPanel()
        if minHeight > heightConstraint.constant { heightConstraint.constant = minHeight }
        v.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(v, belowSubview: overlay)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            v.topAnchor.constraint(equalTo: belowBar ? bar.bottomAnchor : view.topAnchor), v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        panel = v
        hideScrollEdgeEffects(in: v); DispatchQueue.main.async { hideScrollEdgeEffects(in: v) }
        if !belowBar { bar.isHidden = true }
        grid.isHidden = true
    }
    func presentTop(_ v: UIView) {
        dismissPanel(); dismissTopPanel()
        v.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(v, belowSubview: overlay)
        let bottom = v.bottomAnchor.constraint(equalTo: grid.topAnchor); topBottom = bottom; topExpanded = false
        NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                     v.topAnchor.constraint(equalTo: view.topAnchor), bottom])
        topPanel = v; bar.isHidden = true
        hideScrollEdgeEffects(in: v); DispatchQueue.main.async { hideScrollEdgeEffects(in: v) }
        shift = .off; autoShifted = false
        rebuildKeys(animated: true)
    }
    private var topBottom: NSLayoutConstraint?
    private var topExpanded = false
    /// Hides the keys so a search panel can use the whole keyboard (or brings them back).
    func setTopPanelExpanded(_ on: Bool) {
        guard let v = topPanel, on != topExpanded else { return }
        topExpanded = on
        topBottom?.isActive = false
        let c = on ? v.bottomAnchor.constraint(equalTo: view.bottomAnchor) : v.bottomAnchor.constraint(equalTo: grid.topAnchor)
        c.isActive = true; topBottom = c
        grid.isHidden = on
        // With the keys hidden the keyboard shrinks to a normal keyboard height; with them back it grows to hold both.
        heightConstraint.constant = on ? panelMinHeight : barHeight.constant + CGFloat(grid.rows.count) * rowHeight + 6
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }
    func dismissTopPanel() {
        guard topPanel != nil else { return }
        topExpanded = false; grid.isHidden = false
        topPanel?.removeFromSuperview(); topPanel = nil; sink = nil
        bar.isHidden = false; rebuildKeys(animated: true); refreshState()
    }
    func dismissPanel() {
        panel?.removeFromSuperview(); panel = nil
        if topPanel == nil { bar.isHidden = false }
        grid.isHidden = false
        rebuildKeys(animated: false); refreshState()
    }

    func showSettings() {
        let p = SettingsPanel()
        p.hasFullAccess = hasFullAccess
        p.onDone = { [weak self] in self?.dismissPanel() }
        p.onResetLearning = { [weak self] in self?.resetLearning() }
        p.onPro = { [weak self] feature in self?.showProPanel(for: feature) }
        p.onScore = { [weak self] in self?.currentScore ?? TypingScore() }
        p.onEditTheme = { [weak self] in self?.showThemeEditor() }
        Diag.measure("openSettings") { p.build(); present(p, minHeight: 300) }
    }
}
