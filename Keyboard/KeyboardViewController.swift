// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import ObjectiveC
import KeyStoneCore

/// Diagnostic only: sees every touch that reaches the keyboard before any view does, and changes nothing.
/// Diagnostic: logs every touch the window receives, before hit-testing, to show whether iOS delivered it to this process at all.
enum WindowSpy {
    nonisolated(unsafe) private static var installed = false
    static func install() {
        guard !installed else { return }; installed = true
        guard let a = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.sendEvent(_:))),
              let b = class_getInstanceMethod(UIWindow.self, #selector(UIWindow.ks_sendEvent(_:))) else { return }
        method_exchangeImplementations(a, b)
    }
}
extension UIWindow {
    @objc func ks_sendEvent(_ e: UIEvent) {
        if e.type == .touches, let ts = e.allTouches {
            for t in ts where t.phase == .began { Diag.bump("winBegan"); let p = t.location(in: nil); Diag.log("win \(Int(p.x)),\(Int(p.y))") }
        }
        ks_sendEvent(e)      // runs the original (the methods are exchanged)
    }
}
final class TouchSpy: UIGestureRecognizer {
    private var seen = Set<ObjectIdentifier>()
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches { seen.insert(ObjectIdentifier(t)); Diag.bump("rawBegan"); let p = t.location(in: view); Diag.log("raw \(Int(p.x)),\(Int(p.y))") }
    }
    /// A touch that moves or ends here without ever having begun here lost its first event: that is a dropped key.
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for t in touches where !seen.contains(ObjectIdentifier(t)) {
            seen.insert(ObjectIdentifier(t)); Diag.bump("orphan"); let p = t.location(in: view); Diag.log("ORPHAN (began elsewhere) at \(Int(p.x)),\(Int(p.y))")
        }
    }
    private func finish(_ touches: Set<UITouch>) {
        for t in touches {
            if !seen.contains(ObjectIdentifier(t)) { Diag.bump("orphan"); let p = t.location(in: view); Diag.log("ORPHAN end at \(Int(p.x)),\(Int(p.y))") }
            seen.remove(ObjectIdentifier(t))
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish(touches) }
    override func reset() { }
}
final class BareGrid: UIView {
    var onKey: ((String) -> Void)?
    private let rows: [[String]] = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["⇧", "z", "x", "c", "v", "b", "n", "m", "⌫"],
        ["🌐", "↺", "space", "⏎"],
    ]
    private var labels: [(UILabel, Int, Int)] = []
    override init(frame: CGRect) {
        super.init(frame: frame); isMultipleTouchEnabled = true
        for (r, row) in rows.enumerated() { for (c, k) in row.enumerated() {
            let l = UILabel(); l.text = k == "space" ? " " : k; l.textAlignment = .center; l.font = .systemFont(ofSize: 22)
            l.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.32, alpha: 1) : .white }
            l.textColor = .label; l.layer.cornerRadius = 5; l.clipsToBounds = true; addSubview(l); labels.append((l, r, c))
        } }
    }
    required init?(coder: NSCoder) { fatalError() }
    private func spec(_ r: Int, _ c: Int) -> (x: CGFloat, w: CGFloat) {
        let u = bounds.width / 10
        switch r {
        case 0: return (CGFloat(c) * u, u)
        case 1: return (u / 2 + CGFloat(c) * u, u)
        case 2: return c == 0 ? (0, 1.5 * u) : (c == 8 ? (8.5 * u, 1.5 * u) : (1.5 * u + CGFloat(c - 1) * u, u))
        default:
            switch c {
            case 0: return (0, 1.5 * u)
            case 1: return (1.5 * u, 1.5 * u)
            case 2: return (3 * u, 5 * u)
            default: return (8 * u, 2 * u)
            }
        }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let rh = bounds.height / 4
        for (l, r, c) in labels { let s = spec(r, c); l.frame = CGRect(x: s.x + 2, y: CGFloat(r) * rh + 3, width: s.w - 4, height: rh - 6) }
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: self); Diag.bump("began")
            let r = min(max(Int(p.y / (bounds.height / 4)), 0), 3)
            guard let (_, rr, c) = labels.first(where: { $0.1 == r && p.x >= spec($0.1, $0.2).x && p.x < spec($0.1, $0.2).x + spec($0.1, $0.2).w }) ?? labels.last(where: { $0.1 == r }) else { continue }
            let k = rows[rr][c]; Diag.log("bare down \(k)")
            onKey?(k == "space" ? " " : (k == "⇧" ? "" : k))
        }
    }
}
final class KeyboardRootView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
    weak var gridRef: UIView?
    private var lastStolen = ""
    /// Diagnostic: a touch that lands over the key grid but is handed to some other view is a lost key. Log what took it.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        if v == nil, event?.type == .touches, bounds.contains(point) { Diag.bump("hitNil"); Diag.log("HITTEST NIL at \(Int(point.x)),\(Int(point.y))") }
        if let g = gridRef, event?.type == .touches, g.frame.contains(point), let v, v !== g {
            let name = String(describing: type(of: v))
            if name != lastStolen || true { Diag.bump("stolen"); Diag.log("STOLEN by \(name) at y=\(Int(point.y - g.frame.minY))") }
            lastStolen = name
        }
        return v
    }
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

final class KeyboardViewController: UIInputViewController, KeyGridDelegate {
    private let settings = Settings.shared
    let bar = SuggestionBar()
    private let grid = KeyGrid()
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
    private var swipeAlternatives: (word: String, alts: [String])?
    private var pendingResult = SuggestionResult()
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private var userLexiconURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("user-lexicon.json")
    }()
    private var learnedSinceSave = 0
    let clipboard = ClipboardStore()
    private var tokenEdited = false
    var proxy: UITextDocumentProxy { textDocumentProxy }

    // MARK: Bare test keyboard
    /// A deliberately tiny keyboard: letters, space, delete, and a key to leave. No toolbar, popups, overlay, spies, haptics,
    /// sound, suggestions or Settings. If this still loses touches the cause is outside our views.
    private var isBare = false
    private func buildBare() {
        isBare = true
        view.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.16, alpha: 1) : UIColor(white: 0.82, alpha: 1) }
        let bare = BareGrid(); bare.translatesAutoresizingMaskIntoConstraints = false
        bare.onKey = { [weak self] s in
            switch s {
            case "⌫": self?.proxy.deleteBackward()
            case "⏎": self?.proxy.insertText("\n")
            case "🌐": self?.advanceToNextInputMode()
            case "↺": Settings.shared.bareMode = false; self?.proxy.insertText("[bare mode off: reopen the keyboard]")
            default: self?.proxy.insertText(s)
            }
        }
        view.addSubview(bare)
        let h = view.heightAnchor.constraint(equalToConstant: 232); h.priority = .defaultHigh
        NSLayoutConstraint.activate([h, bare.topAnchor.constraint(equalTo: view.topAnchor), bare.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                                     bare.leadingAnchor.constraint(equalTo: view.leadingAnchor), bare.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
        Diag.log("BARE KEYBOARD")
    }

    // MARK: Lifecycle

    override func loadView() {
        if Settings.shared.plainView { super.loadView(); return }
        let v = KeyboardRootView(frame: .zero, inputViewStyle: .keyboard)
        v.allowsSelfSizing = true
        inputView = v
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if settings.bareMode { buildBare(); return }
        grid.delegate = self; grid.overlay = overlay
        (inputView as? KeyboardRootView)?.gridRef = grid
        if !settings.minimalMode { WindowSpy.install()
        let spy = TouchSpy(); spy.cancelsTouchesInView = false; spy.delaysTouchesBegan = false; spy.delaysTouchesEnded = false; view.addGestureRecognizer(spy) }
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
        bar.onSwipe = { [weak self] down in self?.stepNumberRow(down: down) }
        bar.onDigit = { [weak self] d in self?.gridTick(); self?.typeText(d) }
        bar.onLongPress = { [weak self] in self?.gridTick(); self?.showSettings() }
        bar.onHandleTap = { [weak self] in guard let self else { return }; self.setNumberRowLevel((self.settings.numberRowLevel + 1) % 3) }
        settings.onChange = { [weak self] in self?.settingsChanged() }
        ProStore.shared.onChange = { [weak self] in self?.settingsChanged() }
        Diag.startWatchdog()
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (self: KeyboardViewController, _) in self.rebuildKeys(animated: false) }   // landscape uses shorter rows
        ProStore.shared.start()
        let minimal = settings.minimalMode
        for (dir, _) in minimal ? [] : [(UISwipeGestureRecognizer.Direction.left, 0), (.right, 1)] {
            let g = UISwipeGestureRecognizer(target: self, action: #selector(threeFingerSwipe(_:)))
            g.direction = dir; g.numberOfTouchesRequired = 3; g.cancelsTouchesInView = false; view.addGestureRecognizer(g)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitVerticalSizeClass.self, UITraitHorizontalSizeClass.self]) { (vc: KeyboardViewController, _) in vc.rebuildKeys(animated: false) }
        impact.prepare()
        view.layer.cornerRadius = 0; view.layer.masksToBounds = false     // square, solid: rounded corners only let the host app's background show
        for (v, top) in minimal ? [] : [(extTop, true), (extBottom, false)] {
            v.isUserInteractionEnabled = false; v.translatesAutoresizingMaskIntoConstraints = false
            view.insertSubview(v, at: 0)
            NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                                         v.heightAnchor.constraint(equalToConstant: top ? 60 : 200),
                                         top ? v.bottomAnchor.constraint(equalTo: view.topAnchor) : v.topAnchor.constraint(equalTo: view.bottomAnchor)])
        }
        topEdge.isUserInteractionEnabled = false; topEdge.translatesAutoresizingMaskIntoConstraints = false
        if !minimal { view.addSubview(topEdge)
        NSLayoutConstraint.activate([topEdge.topAnchor.constraint(equalTo: view.topAnchor), topEdge.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                                     topEdge.trailingAnchor.constraint(equalTo: view.trailingAnchor), topEdge.heightAnchor.constraint(equalToConstant: 16)]) }
        NotificationCenter.default.addObserver(forName: UIPasteboard.changedNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pasteboardChanged() }
        }
        loadData()
        rebuildKeys(animated: false)
    }
    private let topEdge = TopEdgeView()
    private let extTop = UIView(), extBottom = UIView()
    /// Another app (or this field) copied something. With auto-save on we read it now; otherwise just flag it.
    private func pasteboardChanged() {
        if hasFullAccess, settings.clipboardAuto, panel == nil { clipboard.capture() }
        bar.setClipboardBadge(!settings.clipboardAuto && clipboard.hasUnseenChange)
    }
    private var barHeight: NSLayoutConstraint!

    private var rateLink: CADisplayLink?
    private final class LinkTarget { @objc func tick(_ l: CADisplayLink) {} }
    private let linkTarget = LinkTarget()
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if isBare { return }
        rateLink?.invalidate(); rateLink = nil
        if settings.fullRate {
            let l = CADisplayLink(target: linkTarget, selector: #selector(LinkTarget.tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            l.add(to: .main, forMode: .common); rateLink = l
        }
        SharedFlags.setAsync(SharedFlags.fullAccessKey, hasFullAccess)
        Diag.resumeWatchdog()
        Diag.log("settings: DIRECT \(settings.directInsert ? "ON" : "off") · PLAINVIEW \(settings.plainView ? "ON" : "off") · RATE \(settings.fullRate ? "FULL" : "auto") · MINIMAL \(settings.minimalMode ? "ON" : "off") · haptics \(settings.haptics ? "ON" : "off") · key click \(settings.keyClick ? "ON" : "off") · full access \(hasFullAccess)")
        DispatchQueue.main.async { [weak self] in self?.refreshAppearance() }     // the container exists by now
        let before = ProStore.cachedPro; ProStore.reloadTestOverride(); if before != ProStore.cachedPro { settingsChanged() }
        tailValid = false; refreshAppearance(); refreshReturnKey(); refreshState()
        if hasFullAccess, settings.clipboardAuto { clipboard.capture() }
        bar.setClipboardBadge(!settings.clipboardAuto && clipboard.hasUnseenChange)
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated); if isBare { return }; saveLearning(); saveScore(); rateLink?.invalidate(); rateLink = nil
    }
    // The host reports every edit we make back to us. Ignore those echoes; only react when something else changed the text.
    private var idleOfLocalEdits: Bool { Date().timeIntervalSince(lastLocalEdit) > 0.6 }
    override func textDidChange(_ textInput: UITextInput?) {
        if isBare { return }
        externalChange(); guard idleOfLocalEdits else { return }
        refreshAppearance(); refreshReturnKey(); refreshState()
    }
    override func selectionDidChange(_ textInput: UITextInput?) { if isBare { return }; externalChange(); guard idleOfLocalEdits else { return }; refreshState() }
    private func externalChange() { if Date().timeIntervalSince(lastLocalEdit) > 0.6 { tailValid = false } }

    private nonisolated static func loadResources(userURL: URL) -> (SuggestionEngine, SwipeDecoder, EmojiIndex)? {
        guard let lexURL = Bundle.main.url(forResource: "en.lex", withExtension: "txt"),
              let emojiURL = Bundle.main.url(forResource: "emoji.en", withExtension: "tsv"),
              let lexText = try? String(contentsOf: lexURL, encoding: .utf8),
              let emojiText = try? String(contentsOf: emojiURL, encoding: .utf8) else { return nil }
        let lex = Lexicon(tsv: lexText), emoji = EmojiIndex(tsv: emojiText)
        return (SuggestionEngine(lexicon: lex, user: UserLexicon.load(from: userURL), emoji: emoji), SwipeDecoder(lexicon: lex), emoji)
    }
    private func loadData() {
        let url = userLexiconURL
        Task { @MainActor [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { Self.loadResources(userURL: url) }.value
            guard let self, let (engine, decoder, emoji) = loaded else { return }
            self.engine = engine; self.decoder = decoder; self.emojiIndex = emoji
            self.refreshState()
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
    /// Fields where words are not prose: no autocorrect, suggestions, learning or swipe typing.
    private var isPlainField: Bool { isNumericPad || fieldType == .URL || fieldType == .emailAddress || proxy.isSecureTextEntry == true }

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
        barHeight.constant = topPanel != nil ? (topPanel is GifPanel ? (compact ? 96 : 134) : (compact ? 76 : 100)) : (isPad ? 52 : (compact ? 32 : 44))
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
    /// Colours every view around the keyboard that draws the grey frame (strip above, band below), and logs what is there.
    private var loggedFrame = false
    private func paintFrame(_ theme: KeyTheme) {
        guard let window = view.window else { return }
        var ours = Set<ObjectIdentifier>(); var v: UIView? = view
        while let x = v { ours.insert(ObjectIdentifier(x)); v = x.superview }          // ancestors
        func inside(_ x: UIView) -> Bool { var u: UIView? = x; while let y = u { if y === view { return true }; u = y.superview }; return false }
        var n = 0
        func walk(_ x: UIView, _ d: Int) {
            if x === view { return }
            let isAncestor = ours.contains(ObjectIdentifier(x))
            if !loggedFrame, n < 40 { n += 1; Diag.log("frame \(String(repeating: " ", count: d))\(type(of: x)) \(Int(x.frame.minY))+\(Int(x.frame.height)) a=\(String(format: "%.1f", x.alpha))") }
            if !inside(x) {
                if let fx = x as? UIVisualEffectView { if !isAncestor { fx.alpha = theme.background == nil ? 1 : 0 } }
                else if theme.background != nil || x.backgroundColor != nil { x.backgroundColor = theme.background }
            }
            for c in x.subviews { walk(c, d + 1) }
        }
        walk(window, 0)
        loggedFrame = true
    }
    private func refreshAppearance() {
        let theme = Theme.current
        // The theme tints the system's own keyboard material instead of replacing it, so the keyboard shares one backdrop with
        // iOS's globe/mic band and the strip above; there is no hard edge to see.
        // iOS does not deliver touches that land on fully transparent parts of a keyboard extension, so a tap in the gap between
        // keys was lost on the System theme. A background that is almost, but not quite, clear makes every point touchable.
        let touchable = UIColor(white: 0.5, alpha: 0.02)
        view.backgroundColor = theme.background ?? touchable; grid.backgroundColor = theme.background == nil ? touchable : nil
        extTop.backgroundColor = nil; extBottom.backgroundColor = nil
        // The system container behind the keyboard (top corners, bottom strip) is coloured too, so the theme reaches the frame.
        var host = view.superview; var depth = 0
        while let h = host, depth < 8, !settings.minimalMode { h.backgroundColor = nil; host = h.superview; depth += 1 }
        topEdge.isHidden = true            // no edge blur: panels use glass headers instead
        bar.applyTheme()
        topEdge.tint(theme.text)
        if let forced = theme.style { view.overrideUserInterfaceStyle = forced; return }
        switch proxy.keyboardAppearance ?? .default {
        case .dark: view.overrideUserInterfaceStyle = .dark
        case .light: view.overrideUserInterfaceStyle = .light
        default: view.overrideUserInterfaceStyle = .unspecified
        }
    }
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

    private func updateSuggestions() {
        suggestGen += 1          // anything still being looked up is now stale
        if settings.digitsInBar { return }
        bar.setUndoRedo(canUndo: history.canUndo, canRedo: history.canRedo)
        guard settings.suggestions, panel == nil, !isPlainField else { bar.showTools(); return }
        let token = currentToken()
        if token.isEmpty {
            if let s = swipeAlternatives { bar.show(SuggestionResult(slots: s.alts.map { Suggestion($0, .word) })); return }
            pendingResult = SuggestionResult(); pendingToken = ""; bar.showTools(); return
        }
        guard let engine else { bar.showTools(); return }
        // The lookup runs off the main thread so a tap is never kept waiting; only the newest result is shown.
        let gen = suggestGen, swaps = settings.emojiSwaps
        let noCorrect = proxy.autocorrectionType == .no || !settings.autocorrect
        suggestQueue.async { [weak self] in
            guard let self else { return }
            self.engineLock.lock(); var r = engine.suggest(for: token, emojiSwaps: swaps); self.engineLock.unlock()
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
                Diag.bump("hostMismatch"); Diag.log("HOST DIFFERS local=\"\(self.tail.suffix(n))\" host=\"\(host.suffix(n))\"")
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

    func insert(_ s: String, coalesce: Bool = false) {
        ins(s)
        history.record(EditOp(inserted: s), coalesce: coalesce)
    }
    func replaceBeforeCursor(_ old: String, with new: String) {
        // Only the part that differs is edited: fewer round trips to the host, so fast typing stays in step.
        let o = Array(old), n = Array(new)
        var p = 0
        while p < o.count, p < n.count, o[p] == n[p] { p += 1 }
        for _ in 0..<(o.count - p) { del() }
        if p < n.count { ins(String(n[p...])) }
        history.record(EditOp(removed: old, inserted: new))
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
        guard settings.autocorrect, typingAllowed, !tokenEdited, let engine else { return false }
        let token = currentToken()
        guard !token.isEmpty, !token.hasPrefix(":") else { return false }
        let corrected = pendingToken == token ? pendingResult.autocorrect : { engineLock.lock(); defer { engineLock.unlock() }; return engine.suggest(for: token, emojiSwaps: false).autocorrect }()
        guard let corrected else { return false }
        Diag.log("autocorrect \(token.count)ch -> \(corrected.count)ch")
        replaceBeforeCursor(token, with: corrected + terminator)
        lastAutocorrect = (token, corrected, terminator)
        return true
    }
    private func learnCurrentToken() {
        let token = currentToken()
        guard let engine, !isPlainField, token.count >= 2, !token.hasPrefix(":"), !engine.isKnown(token) else { return }
        engineLock.lock(); engine.user.learn(token); engineLock.unlock(); learnedSinceSave += 1
        if learnedSinceSave >= 20 { saveLearning() }
    }

    // MARK: Typing

    private func typeText(_ s: String) {
        if let sink { sink.sinkType(s.lowercased()); return }
        swipeAlternatives = nil
        if !(s.count == 1 && (s.first!.isLetter || s == "'" || s == "’")) { tokenEdited = false }
        let isLetter = s.count == 1 && (s.first!.isLetter || s == "'" || s == "’")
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
        refreshState()
    }

    private func handleSpace() {
        if let sink { sink.sinkType(" "); return }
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
            learnCurrentToken(); lastAutocorrect = nil
            pendingResult.autocorrect = nil
            insert(" ")
        case .word, .correction:
            replaceBeforeCursor(token, with: s.text + " "); lastAutocorrect = nil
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
            engine?.user.reject(typed: la.typed, replacement: la.corrected)
            tokenEdited = true; lastAutocorrect = nil; return
        }
        lastAutocorrect = nil
        if let sel = selected, !sel.isEmpty { del(invalidate: true); history.record(EditOp(removed: sel)); return }
        guard let last = before.last else { del(); return }
        if settings.developerPage, page == .developer, PairedInsertion.backspace(before: before, after: proxy.documentContextAfterInput ?? "") != nil {
            moveCursor( 1); del(); del()
            history.record(EditOp(removed: String(last) + (proxy.documentContextAfterInput?.first.map(String.init) ?? "")))
            return
        }
        del()
        history.record(EditOp(removed: String(last)), coalesce: true)
    }

    // MARK: KeyGridDelegate

    var swipeTypingEnabled: Bool { settings.swipeTyping && !isPlainField && page == .letters && decoder != nil && panel == nil }

    func gridTick() {
        if settings.haptics { impact.impactOccurred(intensity: 0.7); impact.prepare() }
        if settings.keyClick { UIDevice.current.playInputClick() }
    }

    func gridTap(_ spec: KeySpec, text: String) {
        if settings.directInsert, sink == nil {
            switch spec.kind {
            case .char: lastLocalEdit = Date(); proxy.insertText(text); return
            case .space: lastLocalEdit = Date(); proxy.insertText(" "); return
            default: break
            }
        }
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

    func gridDelete() { if let sink { sink.sinkDelete(); return }; if settings.directInsert { lastLocalEdit = Date(); proxy.deleteBackward(); return }; swipeAlternatives = nil; scoreDeleted(); deleteBackwardOnce(); refreshState() }
    func gridDeleteWord() {
        if let sink { sink.sinkDelete(); return }
        swipeAlternatives = nil; lastAutocorrect = nil
        let before = ctxBefore()
        var chars = Array(before); var n = 0
        while let c = chars.last, c.isWhitespace { chars.removeLast(); n += 1 }
        while let c = chars.last, !c.isWhitespace { chars.removeLast(); n += 1 }
        let removed = String(before.suffix(n))
        for _ in 0..<max(n, 1) { del() }
        if !removed.isEmpty { history.record(EditOp(removed: removed)) }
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
        if !removed.isEmpty { history.record(EditOp(removed: removed)) }
        refreshState()
    }
    func gridMoveCursor(by n: Int) { moveCursor( n); lastAutocorrect = nil; swipeAlternatives = nil; scheduleSuggestions() }

    func gridSwipe(unitPath: [CGPoint]) {
        guard let decoder else { return }
        if let sink, let w = decoder.decode(unitPath.map { SwipePoint(x: Double($0.x), y: Double($0.y)) }, limit: 1).first?.word { sink.sinkType(w); return }
        let results = decoder.decode(unitPath.map { SwipePoint(x: Double($0.x), y: Double($0.y)) }, limit: 5)
        guard let top = results.first else { return }
        func styled(_ w: String) -> String { shift != .off ? w.prefix(1).uppercased() + w.dropFirst() : w }
        let word = styled(top.word)
        let before = ctxBefore()
        let lead = (before.last.map { !$0.isWhitespace && !"([{“\"'".contains($0) } ?? false) ? " " : ""
        lastAutocorrect = nil
        insert(lead + word + " ")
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
