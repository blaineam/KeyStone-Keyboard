// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

enum Page { case letters, numbers, symbols, developer }
enum ShiftState { case off, once, caps }
enum KeyKind: Equatable {
    case char(String), shift, delete, page(Page), space, returnKey, globe, emoji, tab
    /// For the event log, which never says which letter it was.
    var name: String { if case .char = self { return "char" }; return "\(self)" }
}

struct KeySpec {
    var kind: KeyKind
    var units: CGFloat
    var accent = false
    var role: KeyRole {
        if accent { return .accent }
        switch kind { case .char, .space: return .letter; default: return .function }
    }
}

// MARK: - A key

final class KeyView: UIView {
    var spec: KeySpec
    private(set) var text: String
    private let face = UIView()
    private let label = UILabel()
    private let icon = UIImageView()
    var twoTone = true { didSet { refreshColors() } }
    var shiftState: ShiftState = .off { didSet { refreshIcon() } }
    var pressed = false { didSet { refreshColors() } }

    init(spec: KeySpec, text: String) {
        self.spec = spec; self.text = text
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        face.layer.cornerRadius = 6
        face.layer.shadowColor = UIColor.black.cgColor
        face.layer.shadowOffset = CGSize(width: 0, height: 1); face.layer.shadowRadius = 0
        addSubview(face)
        label.textAlignment = .center; label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.6
        icon.contentMode = .scaleAspectFit
        addSubview(label); addSubview(icon)
        configureContent()
        refreshColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (key: KeyView, _) in key.refreshColors() }
    }
    required init?(coder: NSCoder) { fatalError() }

    private func configureContent() {
        icon.isHidden = true; label.isHidden = false
        let weight = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        switch spec.kind {
        case .char:
            label.text = text; label.font = .systemFont(ofSize: text.count > 1 ? 18 : 24)
        case .space:
            label.text = text.isEmpty ? "space" : text; label.font = .systemFont(ofSize: 16)
            label.textColor = .label
        case .page:
            label.text = text; label.font = .systemFont(ofSize: 17)
        case .returnKey:
            label.text = text; label.font = .systemFont(ofSize: 16, weight: spec.accent ? .semibold : .regular)
            if text.isEmpty { setIcon("return", weight) }
        case .shift: setIcon("shift", weight); refreshIcon()
        case .delete: setIcon("delete.left", weight)
        case .globe: setIcon("globe", weight)
        case .emoji: setIcon("face.smiling", weight)
        case .tab: setIcon("arrow.right.to.line", weight)
        }
    }
    private func setIcon(_ name: String, _ cfg: UIImage.SymbolConfiguration) {
        label.isHidden = true; icon.isHidden = false
        icon.image = UIImage(systemName: name, withConfiguration: cfg)
    }
    private func refreshIcon() {
        guard case .shift = spec.kind else { return }
        let cfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        icon.image = UIImage(systemName: shiftState == .caps ? "capslock.fill" : (shiftState == .once ? "shift.fill" : "shift"), withConfiguration: cfg)
    }
    func setText(_ t: String) { text = t; if case .char = spec.kind { label.text = t } }

    private var glass: UIVisualEffectView?
    /// Translucent keys (Pro) sit on real Liquid Glass on iOS 26 and later; only built when the setting is in use.
    private func refreshGlass() {
        let want: Bool
        if #available(iOS 26.0, *) { want = Theme.keyAlpha < 1 && spec.role != .accent } else { want = false }
        if want, glass == nil, #available(iOS 26.0, *) {
            let g = UIVisualEffectView(effect: UIGlassEffect())
            g.isUserInteractionEnabled = false; g.clipsToBounds = true; g.layer.cornerRadius = 6
            face.insertSubview(g, at: 0); glass = g; g.frame = face.bounds
        }
        glass?.isHidden = !want
    }
    func refreshAppearance() { refreshColors() }
    /// Hides the legend while the space bar is being used as a trackpad, the way the stock keyboard blanks its keys.
    /// True when the key's face is the dark-keyboard colour (darker than mid grey).
    var faceIsDark: Bool { var w: CGFloat = 0; face.backgroundColor?.getWhite(&w, alpha: nil); return w < 0.5 }
    func setBlank(_ on: Bool) { label.alpha = on ? 0 : 1; icon.alpha = on ? 0 : 1 }
    /// A key is built before it has a window, and then its traits are the defaults (light). Look again once it is on screen.
    override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { refreshColors() } }
    private func refreshColors() {
        let dark = traitCollection.userInterfaceStyle == .dark
        refreshGlass()
        face.backgroundColor = Theme.fill(spec.role, pressed: pressed, dark: dark, twoTone: twoTone)
        let fg = Theme.text(spec.role, dark: dark)
        label.textColor = fg; icon.tintColor = fg
        face.layer.shadowOpacity = dark ? 0.5 : 0.3
    }

    var faceFrame: CGRect { bounds.insetBy(dx: 3, dy: 5) }
    override func layoutSubviews() {
        super.layoutSubviews()
        face.frame = faceFrame
        label.frame = faceFrame.insetBy(dx: 2, dy: 0); icon.frame = faceFrame.insetBy(dx: 4, dy: 8)
        face.layer.shadowPath = UIBezierPath(roundedRect: face.bounds, cornerRadius: 6).cgPath
        glass?.frame = face.bounds
    }
}

// MARK: - Popups

/// The enlarged preview that appears above a pressed letter key.
final class KeyPopup: UIView {
    private let shape = CAShapeLayer()
    private let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false
        shape.shadowColor = UIColor.black.cgColor; shape.shadowOpacity = 0.35; shape.shadowRadius = 4; shape.shadowOffset = CGSize(width: 0, height: 1)
        layer.addSublayer(shape)
        label.textAlignment = .center; label.font = .systemFont(ofSize: 38)
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `key` is the key's face rect in this view's coordinates (this view fills the keyboard).
    func present(_ text: String, over key: CGRect, dark: Bool) {
        let bubbleW = key.width * 1.5, bubbleH = key.height * 1.35
        var bubble = CGRect(x: key.midX - bubbleW / 2, y: key.minY - bubbleH - 6, width: bubbleW, height: bubbleH)
        bubble.origin.x = min(max(bubble.origin.x, 2), bounds.width - bubbleW - 2)
        bubble.origin.y = max(bubble.origin.y, 0)
        let path = UIBezierPath(roundedRect: bubble, cornerRadius: 10)
        let neckTop = bubble.maxY - 10
        let neck = CGRect(x: max(key.minX, bubble.minX + 4), y: neckTop, width: min(key.width, bubble.width - 8), height: key.minY - neckTop + 8)
        path.append(UIBezierPath(rect: neck))
        path.append(UIBezierPath(roundedRect: key, cornerRadius: 6))
        shape.path = path.cgPath; shape.fillColor = Theme.popupFill(dark: dark).cgColor
        label.text = text; label.textColor = Theme.popupText(dark: dark)
        label.frame = bubble; isHidden = false
    }
    func dismiss() { isHidden = true }
}

/// The accent / alternate-character strip shown on long press.
final class AlternatesView: UIView {
    private var labels: [UILabel] = []
    private(set) var items: [String] = []
    private(set) var selected = 0
    private let background = UIView()
    private let cell: CGFloat = 38

    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false
        background.layer.cornerRadius = 10
        background.layer.shadowColor = UIColor.black.cgColor; background.layer.shadowOpacity = 0.35
        background.layer.shadowRadius = 4; background.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(background)
    }
    required init?(coder: NSCoder) { fatalError() }

    func present(_ items: [String], over key: CGRect, dark: Bool) {
        labels.forEach { $0.removeFromSuperview() }; labels = []
        self.items = items
        let w = cell * CGFloat(items.count) + 8, h: CGFloat = 52
        var x = key.midX - cell / 2 - 4
        x = min(max(x, 2), bounds.width - w - 2)
        let frame = CGRect(x: x, y: max(key.minY - h - 6, 0), width: w, height: h)
        background.frame = frame; background.backgroundColor = Theme.popupFill(dark: dark)
        for (i, s) in items.enumerated() {
            let l = UILabel(frame: CGRect(x: frame.minX + 4 + CGFloat(i) * cell, y: frame.minY + 4, width: cell, height: h - 8))
            l.text = s; l.textAlignment = .center; l.font = .systemFont(ofSize: 26); l.layer.cornerRadius = 7; l.clipsToBounds = true
            addSubview(l); labels.append(l)
        }
        isHidden = false
        // Start on the entry closest to the key so a straight slide up and sideways feels natural.
        select(at: min(max(Int((key.midX - frame.minX - 4) / cell), 0), items.count - 1), dark: dark)
    }
    func select(atX x: CGFloat, dark: Bool) {
        let i = min(max(Int((x - background.frame.minX - 4) / cell), 0), items.count - 1)
        select(at: i, dark: dark)
    }
    private func select(at i: Int, dark: Bool) {
        selected = i
        for (j, l) in labels.enumerated() {
            l.backgroundColor = j == i ? Theme.accent : .clear
            l.textColor = j == i ? .white : Theme.popupText(dark: dark)
        }
    }
    func dismiss() { isHidden = true }
}

// MARK: - Grid + touch handling

@MainActor
protocol KeyGridDelegate: AnyObject {
    var swipeTypingEnabled: Bool { get }
    func gridTick()
    func gridTap(_ spec: KeySpec, text: String)
    func gridDelete()                       // one character (also repeats)
    func gridDeleteWord()
    func gridDeleteSentence()
    func gridMoveCursor(by: Int)
    func gridSwipe(unitPath: [CGPoint])
    func gridAlternates(for text: String) -> [String]
    func gridGlobe(view: UIView, event: UIEvent?)
    /// A tap near the edge between two letter keys: true when the neighbour fits the word being typed better.
    func gridPrefersNeighbour(touched: String, neighbour: String, nearness: Double) -> Bool
    /// A tap near the edge between the number row and the top letters. `borderDistance` is how far from the shared edge, as a
    /// share of a row's height; true when the neighbour (the letter under a digit, or the digit above a letter) is the better key.
    func gridPrefersVertical(touched: String, neighbour: String, borderDistance: Double) -> Bool
    func gridVerticalSwipe(down: Bool)       // a quick straight up or down swipe on the keys
    func gridCursorMode(active: Bool)        // the space bar became (or stopped being) a trackpad
}

/// Touch counters, kept so reliability problems can be measured on a real device instead of guessed at.
/// Touch and timing counters. They live in memory behind a lock (touch handlers must never wait on disk) and are
/// written to UserDefaults on a background queue a few seconds after they change.
enum Diag {
    private static let d = UserDefaults.standard
    private static let lock = NSLock()
    private static var counts: [String: Int] = {
        var out: [String: Int] = [:]
        for (k, v) in UserDefaults.standard.dictionaryRepresentation() where k.hasPrefix("diag.") { if let n = v as? Int { out[String(k.dropFirst(5))] = n } }
        return out
    }()
    private static var flushScheduled = false
    private static let queue = DispatchQueue(label: "keystone.diag", qos: .utility)

    private static func change(_ body: (inout [String: Int]) -> Void) {
        lock.lock(); body(&counts)
        let schedule = !flushScheduled; flushScheduled = true
        lock.unlock()
        if schedule { queue.asyncAfter(deadline: .now() + 4) { flush() } }
    }
    static func flush() {
        lock.lock(); let snapshot = counts; flushScheduled = false; lock.unlock()
        for (k, v) in snapshot { d.set(v, forKey: "diag." + k) }
    }
    static func bump(_ k: String) { change { $0[k, default: 0] += 1 } }
    static func value(_ k: String) -> Int { lock.lock(); defer { lock.unlock() }; return counts[k] ?? 0 }
    static func max(_ k: String, _ v: Int) { change { if v > ($0[k] ?? 0) { $0[k] = v } } }
    /// Running sums of where a finger lands relative to the key it hit, in thousandths of a key.
    static func offset(dx: CGFloat, dy: CGFloat) {
        change {
            $0["sumDx", default: 0] += Int(dx * 1000); $0["sumDy", default: 0] += Int(dy * 1000); $0["sumAbsDy", default: 0] += Int(abs(dy) * 1000)
            if abs(dy) > 0.38 { $0["edgeY", default: 0] += 1 }
            $0["landed", default: 0] += 1
        }
    }
    /// Records the slowest time in milliseconds for a named operation.
    static func record(_ name: String, _ ms: Double) { max("ms." + name, Int(ms)) }
    @discardableResult static func measure<T>(_ name: String, _ body: () -> T) -> T {
        let t0 = ProcessInfo.processInfo.systemUptime; defer { record(name, (ProcessInfo.processInfo.systemUptime - t0) * 1000) }
        return body()
    }
    private static var lastTick = ProcessInfo.processInfo.systemUptime
    private static var watchdog: Timer?
    /// A 50 ms timer on the main thread: when it fires late, the main thread was busy.
    static func resumeWatchdog() {
        lastTick = ProcessInfo.processInfo.systemUptime
        logging = ProStore.devTools; if !logging { lock.lock(); ring.removeAll(); lock.unlock() }
    }
    static func startWatchdog() {
        guard watchdog == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            let now = ProcessInfo.processInfo.systemUptime; let gap = now - lastTick - 0.05; lastTick = now
            if gap < 3 { record("mainStall", gap * 1000) }       // a longer gap means the keyboard was suspended, not busy
        }
    }
    // A ring of the most recent events, copyable from Settings, so a missed key can be traced to what happened to it. Kept only while
    // the developer tools are on, and never with a key's letter or any text.
    static var logging = ProStore.devTools
    private static var ring: [String] = []
    private static let origin = ProcessInfo.processInfo.systemUptime
    static func log(_ s: @autoclosure () -> String) {
        guard logging else { return }
        let t = Int((ProcessInfo.processInfo.systemUptime - origin) * 1000)
        let line = "\(t) \(s())"
        lock.lock(); ring.append(line); if ring.count > 400 { ring.removeFirst(100) }; lock.unlock()
    }
    static var logText: String { lock.lock(); defer { lock.unlock() }; return ring.joined(separator: "\n") }
    static func reset() {
        lock.lock(); ring.removeAll(); lock.unlock()
        for k in ["ms.openSettings", "ms.numberRow", "ms.mainStall", "sumDx", "sumDx", "sumDy", "sumAbsDy", "edgeY", "landed", "slid", "began", "ended", "cancelled", "typed", "swipes", "swipeTaps", "lag50", "lag150", "lagMaxMs", "tapMsMax"] { d.removeObject(forKey: "diag." + k) }
        lock.lock(); counts.removeAll(); lock.unlock() }
    static var summary: String {
        "touches \(value("began")) · taps typed \(value("typed")) · cancelled \(value("cancelled")) · swipes \(value("swipes")) (\(value("swipeTaps")) read as taps)\nlate touches: \(value("lag50")) over 50 ms, \(value("lag150")) over 150 ms, worst \(value("lagMaxMs")) ms\nslowest key handler \(value("tapMsMax")) ms\nopen settings \(value("ms.openSettings")) ms · number row \(value("ms.numberRow")) ms · worst main-thread stall \(value("ms.mainStall")) ms\nhost app disagreed with what was typed: \(value("hostMismatch")) times\n"
            + { let n = Swift.max(value("landed"), 1); return "landing: x \(String(format: "%+.2f", Double(value("sumDx")) / Double(n) / 1000)) y \(String(format: "%+.2f", Double(value("sumDy")) / Double(n) / 1000)) of a key (+ is right / low)\n\(value("edgeY") * 100 / n)% near a row edge · \(value("slid")) taps slid to another key" }()
    }
}

final class KeyGrid: UIView {
    weak var delegate: KeyGridDelegate?
    var overlay: UIView?                    // full-keyboard view that hosts popups and the swipe trail
    let popup = KeyPopup(); let alternates = AlternatesView()
    private let trail = CAShapeLayer()
    private(set) var rows: [(indent: CGFloat, keys: [KeyView])] = []
    var letterRowOffset = 0                 // index of the qwerty row (1 when the number row is showing)
    /// The height each row would like. The host decides the keyboard's real height (Spotlight and Siri search hold it at the
    /// height they first gave it, whatever the keyboard asks for), so rows are laid out at `rowH`: this, or less when every
    /// row has to fit in a shorter keyboard. No row is ever placed outside the view.
    var rowHeight: CGFloat = 54 { didSet { setNeedsLayout() } }
    var rowH: CGFloat {
        guard !rows.isEmpty, bounds.height > 0 else { return rowHeight }
        return min(rowHeight, bounds.height / CGFloat(rows.count))
    }

    private enum Mode { case pressed, swipe, alternates, cursor, deleteSwipe, pageSlide, committed }
    /// Where the finger was for the tap being delivered, in the decoder's key units. Read by the delegate inside gridTap.
    private(set) var tapPoint: CGPoint?
    private final class Track {
        var key: KeyView; let start: CGPoint; var path: [CGPoint]; var mode: Mode = .pressed
        var longPress: Task<Void, Never>?; var repeater: Task<Void, Never>?
        var cursorAnchor: CGFloat; var deleteAnchor: CGFloat; var startedOnLetter = true
        var cursorCarry: CGFloat = 0; var lastMove: TimeInterval = 0
        var backSpec: KeySpec?; var hover: KeyView?; var snappedDown = false
        let t0: TimeInterval
        init(key: KeyView, at p: CGPoint, time: TimeInterval) { self.key = key; start = p; t0 = time; path = [p]; cursorAnchor = p.x; deleteAnchor = p.x }
    }
    private var tracks: [AnyHashable: Track] = [:]
    var isCursorMode: Bool { tracks.values.contains { $0.mode == .cursor } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        trail.fillColor = nil
        trail.lineWidth = 9; trail.lineCap = .round; trail.lineJoin = .round
    }
    required init?(coder: NSCoder) { fatalError() }

    var dark: Bool { traitCollection.userInterfaceStyle == .dark }
    func refreshKeyColors() { rows.forEach { $0.keys.forEach { $0.refreshAppearance() } } }

    func setRows(_ new: [(indent: CGFloat, keys: [KeyView])]) {
        rows.forEach { $0.keys.forEach { $0.removeFromSuperview() } }
        rows = new
        rows.forEach { $0.keys.forEach { addSubview($0) } }
        setNeedsLayout()
    }

    /// Slides the digit row in or out above the letters without touching any other key.
    func setNumberRow(_ keys: [KeyView], visible: Bool, animated: Bool) {
        let unit = bounds.width / 10
        if visible {
            var x: CGFloat = 0
            for k in keys { k.frame = CGRect(x: x, y: -rowH, width: k.spec.units * unit, height: rowH); k.alpha = 0; addSubview(k); x += k.spec.units * unit }
            rows.insert((0, keys), at: 0)
            let go = { self.applyFrames(); keys.forEach { $0.alpha = 1 } }
            animated ? UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut, animations: go) : go()
        } else {
            guard let first = rows.first else { return }
            rows.removeFirst()
            let go = { self.applyFrames(); first.keys.forEach { $0.alpha = 0; $0.frame = $0.frame.offsetBy(dx: 0, dy: -self.rowH) } }
            if animated { UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut, animations: go) { _ in first.keys.forEach { $0.removeFromSuperview() } } }
            else { go(); first.keys.forEach { $0.removeFromSuperview() } }
        }
    }

    override func layoutSubviews() { super.layoutSubviews(); applyFrames() }
    private func applyFrames() {
        guard !rows.isEmpty else { return }
        let unit = bounds.width / 10
        for (r, row) in rows.enumerated() {
            var x = row.indent * unit
            for key in row.keys {
                key.frame = CGRect(x: x, y: CGFloat(r) * rowH, width: key.spec.units * unit, height: rowH)
                x += key.spec.units * unit
            }
        }
    }

    /// Hit test like the stock keyboard: pick the row by y, then the key by x. The first and last key in a
    /// row own everything out to the screen edge, and touches just above/below the grid snap to the nearest row.
    private func keyAt(_ p: CGPoint) -> KeyView? {
        guard !rows.isEmpty, rowH > 0 else { return nil }
        let r = min(max(Int(p.y / rowH), 0), rows.count - 1)
        let keys = rows[r].keys
        guard let first = keys.first, let last = keys.last else { return nil }
        if p.x <= first.frame.minX { return first }
        if p.x >= last.frame.maxX { return last }
        return keys.first { p.x >= $0.frame.minX && p.x < $0.frame.maxX } ?? last
    }

    /// The letter key next door when the touch is within the outer 22% of a letter key, and how close to the shared edge it is.
    private func ambiguousNeighbour(of key: KeyView, at p: CGPoint) -> (KeyView, Double)? {
        guard case .char = key.spec.kind, key.text.count == 1, key.text.first?.isLetter == true,
              let row = rows.first(where: { $0.keys.contains { $0 === key } }), let i = row.keys.firstIndex(where: { $0 === key }) else { return nil }
        let zone = key.frame.width * 0.22
        let dl = p.x - key.frame.minX, dr = key.frame.maxX - p.x
        let j = dl < dr ? i - 1 : i + 1, d = min(dl, dr)
        guard d < zone, d >= 0, row.keys.indices.contains(j) else { return nil }
        let nb = row.keys[j]
        guard case .char = nb.spec.kind, nb.text.count == 1, nb.text.first?.isLetter == true else { return nil }
        return (nb, Double(1 - d / zone))
    }

    /// The key across the border between the number row and the top letters, and how far from that border the touch is (share of a
    /// row's height). Only while the number row shows, and only for a digit key or a top-row letter key.
    private func verticalNeighbour(of key: KeyView, at p: CGPoint) -> (KeyView, Double)? {
        guard letterRowOffset == 1, rows.count >= 2, rowH > 0, case .char = key.spec.kind, key.text.count == 1 else { return nil }
        let isDigit = rows[0].keys.contains { $0 === key }, isTopLetter = rows[1].keys.contains { $0 === key }
        guard isDigit || isTopLetter else { return nil }
        let other = rows[isDigit ? 1 : 0].keys
        guard let nb = other.first(where: { p.x >= $0.frame.minX && p.x < $0.frame.maxX }) ?? (p.x < 0 ? other.first : other.last),
              case .char = nb.spec.kind, nb.text.count == 1 else { return nil }
        let d = isDigit ? rowH - p.y : p.y - rowH
        guard d >= 0 else { return nil }
        return (nb, Double(d / rowH))
    }

    /// Converts a grid point to the decoder's unit space (qwerty row 0 at y 0..1, x in key widths).
    func unitPoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x / (bounds.width / 10), y: p.y / rowH - CGFloat(letterRowOffset))
    }

    private func overlayRect(of key: KeyView) -> CGRect {
        let o = overlay ?? self
        return key.superview!.convert(key.faceFrame.offsetBy(dx: key.frame.minX, dy: key.frame.minY), to: o)
    }

    // MARK: Touches

    // The system's touch callbacks only unpack the touch; the decisions live in touchDown/Moved/Up/Cancelled so tests can
    // drive the same code with made-up fingers.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let late = Int((ProcessInfo.processInfo.systemUptime - t.timestamp) * 1000)
            if late > 50 { Diag.bump("lag50") }; if late > 150 { Diag.bump("lag150") }; Diag.max("lagMaxMs", late)
            touchDown(t, at: t.location(in: self), time: t.timestamp, event: event, late: late)
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { touchMoved(t, to: t.location(in: self), time: t.timestamp) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { touchUp(t, time: t.timestamp) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { for t in touches { touchCancelled(t) } }

    func touchDown(_ t: AnyHashable, at p: CGPoint, time: TimeInterval, event: UIEvent?, late: Int = 0) {
        do {
            Diag.bump("began")
            // Rollover: when the next finger comes down before the last one lifted, the earlier key is typed now, as the stock
            // keyboard does. Waiting for the lift typed fast two-thumb letters in the order the fingers left, not arrived.
            for (other, tr) in tracks where other != t && tr.mode == .pressed {
                switch tr.key.spec.kind {
                case .char, .space, .returnKey, .tab, .shift:
                    tr.longPress?.cancel(); tr.key.pressed = false; popup.dismiss()
                    Diag.bump("rollover"); commitTap(tr); tr.mode = .committed
                default: break
                }
            }
            layoutIfNeeded()        // typing the earlier key can change the page; the new key is found on the keys now showing
            guard var key = keyAt(p) else { Diag.log("began nokey"); return }
            let first = key
            if let (nb, nearness) = ambiguousNeighbour(of: key, at: p), delegate?.gridPrefersNeighbour(touched: key.text, neighbour: nb.text, nearness: nearness) == true {
                Diag.bump("ctxPick"); Diag.log("context pick"); key = nb
            }
            var snappedDown = false
            if key === first, let (nb, d) = verticalNeighbour(of: key, at: p), delegate?.gridPrefersVertical(touched: key.text, neighbour: nb.text, borderDistance: d) == true {
                Diag.bump("rowPick"); Diag.log("row pick")
                snappedDown = key.text.first?.isNumber == true; key = nb
            }
            Diag.log("down \(key.spec.kind.name) late=\(late)ms")
            if case .char = key.spec.kind { Diag.offset(dx: (p.x - key.frame.midX) / max(key.frame.width, 1), dy: (p.y - key.frame.midY) / max(rowH, 1)) }
            let track = Track(key: key, at: p, time: time); track.snappedDown = snappedDown; tracks[t] = track
            key.pressed = true
            delegate?.gridTick()
            switch key.spec.kind {
            case .char(let s):
                showPopup(for: key, text: key.text)
                let alts = delegate?.gridAlternates(for: s) ?? []
                if !alts.isEmpty {
                    track.longPress = Task { @MainActor [weak self, weak track] in
                        try? await Task.sleep(for: .milliseconds(380))
                        guard let self, let track, !Task.isCancelled, track.mode == .pressed else { return }
                        track.mode = .alternates
                        self.popup.dismiss(); self.alternates.frame = (self.overlay ?? self).bounds
                        self.alternates.present(alts, over: self.overlayRect(of: track.key), dark: self.dark)
                        self.delegate?.gridTick()
                    }
                }
            case .delete:
                delegate?.gridDelete()
                track.repeater = Task { @MainActor [weak self, weak track] in
                    try? await Task.sleep(for: .milliseconds(420))
                    // The longer it is held the bigger the bite: characters, then words, then sentences.
                    var n = 0
                    while let self, let track, !Task.isCancelled, track.mode == .pressed {
                        if n > 26 { self.delegate?.gridDeleteSentence() } else if n > 12 { self.delegate?.gridDeleteWord() } else { self.delegate?.gridDelete() }
                        n += 1
                        try? await Task.sleep(for: .milliseconds(n > 26 ? 260 : (n > 12 ? 150 : 70)))
                    }
                }
            case .space:
                track.longPress = Task { @MainActor [weak self, weak track] in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard let self, let track, !Task.isCancelled, track.mode == .pressed else { return }
                    self.beginCursor(track, at: track.path.last?.x ?? track.start.x, time: ProcessInfo.processInfo.systemUptime)
                }
            case .page:
                // The page changes as the finger lands. Sliding on to a key and lifting types it and comes straight back.
                delegate?.gridTap(key.spec, text: key.text)
                layoutIfNeeded()
                track.mode = .pageSlide
                if let back = keyAt(p), case .page = back.spec.kind { track.backSpec = back.spec }
            case .globe:
                delegate?.gridGlobe(view: key, event: event)
            default: break
            }
        }
    }

    func touchMoved(_ t: AnyHashable, to p: CGPoint, time: TimeInterval) {
        do {
            guard let track = tracks[t] else { return }
            track.path.append(p)
            switch track.mode {
            case .pressed:
                let dist = hypot(p.x - track.start.x, p.y - track.start.y)
                switch track.key.spec.kind {
                case .char(let s):
                    if dist > 52, delegate?.swipeTypingEnabled == true, s.count == 1, s.first!.isLetter, track.startedOnLetter {
                        track.longPress?.cancel(); track.mode = .swipe
                        track.key.pressed = false; popup.dismiss(); beginTrail(with: track.path)
                    } else if dist > track.key.frame.width * 1.15, let k = keyAt(p), k !== track.key, case .char = k.spec.kind {
                        // A deliberate slide (more than a key's width) to a neighbour changes the key. Small drift while lifting does not.
                        track.longPress?.cancel()
                        Diag.bump("slid")
                        track.key.pressed = false; k.pressed = true; track.key = k; showPopup(for: k, text: k.text)
                        delegate?.gridTick()
                    }
                case .space:
                    // Lazy on purpose: a quick tap that drifts sideways must still type a space. Cursor mode needs a real drag after a pause.
                    if abs(p.x - track.start.x) > 30, time - track.t0 > 0.22 { track.longPress?.cancel(); beginCursor(track, at: p.x, time: time) }
                case .delete:
                    if p.x < track.start.x - 28 { track.repeater?.cancel(); track.mode = .deleteSwipe; track.deleteAnchor = p.x }
                default: break
                }
            case .swipe: extendTrail(p)
            case .alternates: alternates.select(atX: (overlay != nil ? convert(p, to: overlay) : p).x, dark: dark)
            case .cursor:
                // Like a trackpad: slow movement is precise (one character per 9 points), a quick flick travels further.
                // A finger that rested and then moved reports the whole rest as one gap; count at most two frames of it.
                let dx = p.x - track.cursorAnchor, dt = min(max(time - track.lastMove, 0.004), 0.034)
                track.cursorAnchor = p.x; track.lastMove = time
                let speed = abs(dx) / CGFloat(dt)
                let gain = speed < 160 ? 1 : min(1 + (speed - 160) / 260, 3.2)
                track.cursorCarry += dx * gain
                let n = Int(track.cursorCarry / 9)
                if n != 0 { delegate?.gridMoveCursor(by: n); track.cursorCarry -= CGFloat(n) * 9 }
            case .pageSlide:
                let k = keyAt(p)
                let over: KeyView? = { if let k, case .char = k.spec.kind { return k }; return nil }()
                if over !== track.hover {
                    track.hover?.pressed = false; track.hover = over
                    if let over { over.pressed = true; showPopup(for: over, text: over.text); delegate?.gridTick() } else { popup.dismiss() }
                }
            case .committed: break
            case .deleteSwipe:
                if track.deleteAnchor - p.x > 38 { delegate?.gridDeleteWord(); track.deleteAnchor = p.x }
            }
        }
    }

    func touchUp(_ t: AnyHashable, time: TimeInterval) {
        do {
            guard let track = tracks.removeValue(forKey: t) else { return }
            Diag.bump("ended")
            track.longPress?.cancel(); track.repeater?.cancel()
            track.key.pressed = false
            // A quick, straight, long vertical stroke anywhere on the keys moves the number row instead of typing.
            if track.mode == .pressed || track.mode == .swipe, let last = track.path.last {
                let dx = last.x - track.start.x, dy = last.y - track.start.y
                if abs(dy) >= 56, abs(dx) <= abs(dy) * 0.4, time - track.t0 < 0.45, track.key.spec.kind != .delete {
                    popup.dismiss(); endTrail(); Diag.log("vswipe \(dy > 0 ? "down" : "up") dy=\(Int(dy))")
                    delegate?.gridVerticalSwipe(down: dy > 0); return
                }
            }
            switch track.mode {
            case .pressed:
                popup.dismiss()
                commitTap(track)
            case .swipe:
                endTrail()
                Diag.bump("swipes")
                // A short or abandoned swipe is a tap on the key where the finger lifted, never a lost key.
                var length: CGFloat = 0
                for (a, b) in zip(track.path, track.path.dropFirst()) { length += hypot(b.x - a.x, b.y - a.y) }
                if track.path.count > 3, length > 110 { delegate?.gridSwipe(unitPath: track.path.map(unitPoint)) }
                else if let end = track.path.last, let k = keyAt(end), case .char = k.spec.kind { Diag.bump("swipeTaps"); delegate?.gridTap(k.spec, text: k.text) }
            case .alternates:
                let alt = alternates.items[safe: alternates.selected] ?? track.key.text
                alternates.dismiss()
                delegate?.gridTap(KeySpec(kind: .char(alt), units: 1), text: alt)
            case .cursor: endCursor()
            case .pageSlide:
                popup.dismiss()
                if let k = track.hover {
                    k.pressed = false
                    tapPoint = nil; delegate?.gridTap(k.spec, text: k.text)
                    if let back = track.backSpec { delegate?.gridTap(back, text: "") }
                }
            case .deleteSwipe, .committed: break
            }
        }
    }

    private func beginCursor(_ track: Track, at x: CGFloat, time: TimeInterval) {
        track.mode = .cursor; track.cursorAnchor = x; track.cursorCarry = 0; track.lastMove = time
        track.key.pressed = false
        UIView.animate(withDuration: 0.12) { self.rows.forEach { $0.keys.forEach { $0.setBlank(true) } } }
        delegate?.gridCursorMode(active: true)
    }
    private func endCursor() {
        UIView.animate(withDuration: 0.12) { self.rows.forEach { $0.keys.forEach { $0.setBlank(false) } } }
        delegate?.gridCursorMode(active: false)
    }

    func touchCancelled(_ t: AnyHashable) {
        do {
            guard let track = tracks.removeValue(forKey: t) else { return }
            Diag.bump("cancelled")
            Diag.log("CANCELLED \(track.key.spec.kind.name)")
            track.longPress?.cancel(); track.repeater?.cancel(); track.key.pressed = false; track.hover?.pressed = false
            if track.mode == .cursor { endCursor() }
            // iOS cancelled the touch (a system gesture or a stall). The finger meant to type, so still type.
            if track.mode == .pressed { commitTap(track) }
        }
        popup.dismiss(); alternates.dismiss(); endTrail()
    }

    private func commitTap(_ track: Track) {
        let k = track.key
        switch k.spec.kind {
        case .delete, .globe: break                       // handled on touch down
        default:
            let t0 = ProcessInfo.processInfo.systemUptime
            Diag.bump("typed")
            Diag.log("tap \(k.spec.kind.name)")
            tapPoint = (track.path.count > 1 && hypot(track.path.last!.x - track.start.x, track.path.last!.y - track.start.y) > k.frame.width ? track.path.last : track.start).map(unitPoint)
            // A tap on the lower edge of a digit that was given to the letter under it counts as a tap at the top edge of that letter.
            if track.snappedDown, var tp = tapPoint { tp.y = max(tp.y, 0.1); tapPoint = tp }
            delegate?.gridTap(k.spec, text: k.text)
            tapPoint = nil
            Diag.max("tapMsMax", Int((ProcessInfo.processInfo.systemUptime - t0) * 1000))
        }
    }

    // MARK: Popup + trail

    private func showPopup(for key: KeyView, text: String) {
        guard case .char = key.spec.kind else { return }
        let o = overlay ?? self
        popup.frame = o.bounds
        popup.present(text, over: overlayRect(of: key), dark: dark)
    }
    private func beginTrail(with pts: [CGPoint]) {
        guard let o = overlay else { return }
        trail.strokeColor = Theme.accent.withAlphaComponent(0.6).cgColor
        trail.removeAllAnimations(); trail.opacity = 1
        if trail.superlayer == nil { o.layer.addSublayer(trail) }
        trail.frame = o.bounds
        trailPath = UIBezierPath(); trailPath.move(to: convert(pts[0], to: o))
        for p in pts.dropFirst() { trailPath.addLine(to: convert(p, to: o)) }
        trail.path = trailPath.cgPath
    }
    private var trailPath = UIBezierPath()
    private func extendTrail(_ p: CGPoint) {
        guard let o = overlay else { return }
        trailPath.addLine(to: convert(p, to: o)); trail.path = trailPath.cgPath
    }
    private func endTrail() {
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0; fade.duration = 0.3
        trail.opacity = 0; trail.add(fade, forKey: "fade")
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }
