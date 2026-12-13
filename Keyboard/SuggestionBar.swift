// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

/// The strip above the keys: word suggestions while typing, tool icons when idle. Swipe it up to reveal the
/// number row and down to hide it. Buttons are built once and reused, so typing never allocates views.
final class SuggestionBar: UIView, UIGestureRecognizerDelegate {
    enum Tool: Hashable { case ai, gif, emoji, clipboard, settings, developer, tab, undo, redo }
    var onPick: ((Suggestion) -> Void)?
    var onTool: ((Tool) -> Void)?
    var onSwipe: ((_ down: Bool) -> Void)?
    var onHandleTap: (() -> Void)?
    var onLongPress: (() -> Void)?
    /// The button beside the suggestions that brings the tools back.
    var onShowTools: (() -> Void)?
    private let toolsButton = UIButton(type: .system)

    private let toolStack = UIStackView()
    private let suggestStack = UIStackView()
    private let undoStack = UIStackView()
    private let undoButton = UIButton(type: .system), redoButton = UIButton(type: .system)
    private var undoWidth: NSLayoutConstraint!
    private var lastSwipe = Date.distantPast
    private let digitStack = UIStackView()
    private(set) var digitMode = false
    private var undoVisible = true
    var onDigit: ((String) -> Void)?
    private var suggestButtons: [UIButton] = []
    private var separators: [UIView] = []
    private var toolButtons: [Tool: UIButton] = [:]
    private let badge = UIView()
    private let handle = UIView()
    private let handleTap = UIButton(type: .custom)
    private var tools: [Tool] = []
    private var shown: [Suggestion] = []
    private var panFired = false
    private(set) var showingSuggestions = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Undo and redo live in their own fixed corner so they stay put whether tools or suggestions are showing.
        for (b, name, tool) in [(undoButton, "arrow.uturn.backward", Tool.undo), (redoButton, "arrow.uturn.forward", Tool.redo)] {
            b.setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal)
            b.tintColor = Theme.iconColor; b.accessibilityLabel = "\(tool)"
            b.addAction(UIAction { [weak self] _ in self?.onTool?(tool) }, for: .touchUpInside)
            undoStack.addArrangedSubview(b)
        }
        undoStack.axis = .horizontal; undoStack.distribution = .fillEqually; undoStack.alignment = .fill
        undoStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(undoStack)
        undoWidth = undoStack.widthAnchor.constraint(equalToConstant: 88)
        NSLayoutConstraint.activate([
            undoStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4), undoWidth,
            undoStack.topAnchor.constraint(equalTo: topAnchor), undoStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        // Digits that take over the toolbar space (number row level 1). They type on touch-down for speed.
        for d in "1234567890" {
            let b = UIButton(type: .custom); b.setTitle(String(d), for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 22, weight: .regular); b.setTitleColor(.label, for: .normal)
            b.addAction(UIAction { [weak self] _ in self?.onDigit?(String(d)) }, for: .touchDown)
            digitStack.addArrangedSubview(b)
        }
        digitStack.axis = .horizontal; digitStack.distribution = .fillEqually; digitStack.alignment = .fill
        digitStack.translatesAutoresizingMaskIntoConstraints = false; digitStack.isHidden = true
        addSubview(digitStack)
        NSLayoutConstraint.activate([
            digitStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4), digitStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            digitStack.topAnchor.constraint(equalTo: topAnchor), digitStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        for s in [toolStack, suggestStack] {
            s.axis = .horizontal; s.distribution = .fillEqually; s.alignment = .fill
            s.translatesAutoresizingMaskIntoConstraints = false
            addSubview(s)
            NSLayoutConstraint.activate([
                s.leadingAnchor.constraint(equalTo: leadingAnchor, constant: s === suggestStack ? 42 : 4), s.trailingAnchor.constraint(equalTo: undoStack.leadingAnchor),
                s.topAnchor.constraint(equalTo: topAnchor), s.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            ])
        }
        for _ in 0..<3 {
            let b = UIButton(type: .system)
            b.setTitleColor(.label, for: .normal)
            b.titleLabel?.lineBreakMode = .byTruncatingTail
            b.titleLabel?.adjustsFontSizeToFitWidth = true; b.titleLabel?.minimumScaleFactor = 0.8
            b.addAction(UIAction { [weak self, weak b] _ in
                guard let self, let b, let idx = self.suggestButtons.firstIndex(of: b), idx < self.shown.count else { return }
                self.onPick?(self.shown[idx])
            }, for: .touchUpInside)
            let sep = UIView(); sep.backgroundColor = UIColor.separator; sep.isUserInteractionEnabled = false
            b.addSubview(sep); sep.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([sep.trailingAnchor.constraint(equalTo: b.trailingAnchor), sep.widthAnchor.constraint(equalToConstant: 0.5),
                                         sep.centerYAnchor.constraint(equalTo: b.centerYAnchor), sep.heightAnchor.constraint(equalToConstant: 22)])
            suggestButtons.append(b); separators.append(sep)
            suggestStack.addArrangedSubview(b)
        }
        suggestStack.isHidden = true
        // Suggestions take the tools' place, so the tools stay one tap away.
        toolsButton.setImage(UIImage(systemName: "square.grid.2x2", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular)), for: .normal)
        toolsButton.tintColor = Theme.iconColor; toolsButton.accessibilityLabel = "showTools"; toolsButton.isHidden = true
        toolsButton.addAction(UIAction { [weak self] _ in self?.onShowTools?() }, for: .touchUpInside)
        toolsButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toolsButton)
        NSLayoutConstraint.activate([
            toolsButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2), toolsButton.widthAnchor.constraint(equalToConstant: 40),
            toolsButton.topAnchor.constraint(equalTo: topAnchor), toolsButton.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])

        handle.backgroundColor = UIColor.label.withAlphaComponent(0.25); handle.layer.cornerRadius = 2
        handle.isUserInteractionEnabled = false
        addSubview(handle)
        badge.backgroundColor = Theme.accent; badge.layer.cornerRadius = 4; badge.isUserInteractionEnabled = false; badge.isHidden = true
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.delegate = self; pan.maximumNumberOfTouches = 1; pan.cancelsTouchesInView = true; addGestureRecognizer(pan)
        for dir in [UISwipeGestureRecognizer.Direction.up, .down] {
            let sw = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:))); sw.direction = dir; sw.delegate = self
            addGestureRecognizer(sw)
        }
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:))); lp.minimumPressDuration = 0.7; lp.delegate = self
        addGestureRecognizer(lp)
        handleTap.addAction(UIAction { [weak self] _ in self?.onHandleTap?() }, for: .touchUpInside)
        handleTap.accessibilityLabel = "numberRowToggle"
        addSubview(handleTap)
    }
    required init?(coder: NSCoder) { fatalError() }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

    override func layoutSubviews() {
        super.layoutSubviews()
        handle.frame = CGRect(x: bounds.midX - 22, y: bounds.maxY - 6, width: 44, height: 4)
        handleTap.frame = CGRect(x: bounds.midX - 50, y: bounds.maxY - 22, width: 100, height: 22)
        if let c = toolButtons[.clipboard], c.superview != nil {
            let f = c.convert(c.bounds, to: self)
            badge.frame = CGRect(x: f.midX + 6, y: f.midY - 14, width: 8, height: 8)
        }
    }
    func setHandleVisible(_ v: Bool) { handle.isHidden = !v; handleTap.isHidden = !v }

    /// A swipe is judged on begin, change and end: a quick flick may only deliver begin and end.
    @objc private func panned(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began, .changed, .ended:
            if g.state == .began { panFired = false }
            guard !panFired else { return }
            let t = g.translation(in: self), v = g.velocity(in: self)
            let dragged = abs(t.y) > 22 && abs(t.y) > abs(t.x) * 1.2          // a tap that wobbles must not move the number row
            let flicked = g.state == .ended && abs(t.y) > 14 && abs(v.y) > 350 && abs(v.y) > abs(v.x) * 1.2
            if dragged || flicked { panFired = true; fire(down: dragged ? t.y > 0 : v.y > 0) }
        default: break
        }
    }

    /// Two recognizers (pan and swipe) watch the same gesture so a quick flick is never missed; only the first counts.
    @objc private func swiped(_ g: UISwipeGestureRecognizer) { if g.state == .ended, g.location(in: self).y > -1 { fire(down: g.direction == .down) } }
    private func fire(down: Bool) {
        guard Date().timeIntervalSince(lastSwipe) > 0.3 else { return }
        lastSwipe = Date(); onSwipe?(down)
    }

    /// A brief note over the bar, such as a streak milestone.
    func flash(_ text: String) {
        let l = UILabel(); l.text = text; l.font = .systemFont(ofSize: 14, weight: .bold); l.textColor = Theme.onAccent
        l.backgroundColor = Theme.accent; l.textAlignment = .center; l.layer.cornerRadius = 12; l.clipsToBounds = true
        l.isUserInteractionEnabled = false; l.alpha = 0
        let w = l.intrinsicContentSize.width + 28
        l.frame = CGRect(x: bounds.midX - w / 2, y: 6, width: w, height: 28)
        addSubview(l)
        UIView.animate(withDuration: 0.18, animations: { l.alpha = 1; l.transform = CGAffineTransform(scaleX: 1.08, y: 1.08) }) { _ in
            UIView.animate(withDuration: 0.25, delay: 1.1, options: [], animations: { l.alpha = 0 }) { _ in l.removeFromSuperview() }
        }
    }

    // MARK: Tools

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) { if g.state == .began, !showingSuggestions { onLongPress?() } }

    func setTools(_ t: [Tool]) {
        guard t != tools else { return }
        tools = t
        toolStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        toolButtons = [:]
        for tool in t {
            let b = UIButton(type: .system)
            let name: String
            switch tool {
            case .ai: name = "sparkles"; case .gif: name = "photo.on.rectangle.angled"; case .emoji: name = "face.smiling"
            case .clipboard: name = "doc.on.clipboard"; case .tab: name = "arrow.right.to.line"
            case .settings: name = "gearshape"; case .developer: name = "chevron.left.forwardslash.chevron.right"
            case .undo: name = "arrow.uturn.backward"; case .redo: name = "arrow.uturn.forward"
            }
            b.setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)), for: .normal)
            b.tintColor = Theme.iconColor
            b.accessibilityLabel = "\(tool)"
            b.addAction(UIAction { [weak self] _ in self?.onTool?(tool) }, for: .touchUpInside)
            toolStack.addArrangedSubview(b); toolButtons[tool] = b
        }
        if badge.superview == nil { addSubview(badge) }
        bringSubviewToFront(badge)
        setNeedsLayout()
    }

    /// Undo and redo are always visible so the toolbar never shifts; they dim when there is nothing to do.
    func setUndoRedo(canUndo: Bool, canRedo: Bool) {
        undoButton.isEnabled = canUndo; redoButton.isEnabled = canRedo
    }
    func setUndoRedoVisible(_ v: Bool) {
        undoVisible = v
        undoStack.isHidden = !v || digitMode; undoWidth.constant = (v && !digitMode) ? 88 : 0
    }
    /// Number row level 1: the digits replace the toolbar and suggestions.
    func setDigitMode(_ on: Bool) {
        guard on != digitMode else { return }
        digitMode = on
        digitStack.isHidden = !on
        toolStack.isHidden = on || showingSuggestions
        suggestStack.isHidden = on || !showingSuggestions; toolsButton.isHidden = suggestStack.isHidden
        badge.alpha = (on || showingSuggestions) ? 0 : 1
        setUndoRedoVisible(undoVisible)
    }
    /// Re-colours the toolbar glyphs for the current theme.
    func applyTheme() {
        for b in Array(toolButtons.values) + [undoButton, redoButton, toolsButton] { b.tintColor = Theme.iconColor }
        badge.backgroundColor = Theme.accent
    }
    func setClipboardBadge(_ on: Bool) { badge.isHidden = !on; badge.backgroundColor = Theme.accent }

    func showTools() {
        guard !digitMode, showingSuggestions else { return }
        showingSuggestions = false; shown = []
        suggestStack.isHidden = true; toolStack.isHidden = false; toolsButton.isHidden = true
        badge.alpha = 1
    }

    func show(_ result: SuggestionResult) {
        guard !digitMode else { return }
        guard !result.slots.isEmpty else { showTools(); return }
        shown = Array(result.slots.prefix(3))
        showingSuggestions = true
        toolStack.isHidden = true; suggestStack.isHidden = false; toolsButton.isHidden = false; badge.alpha = 0
        for (i, b) in suggestButtons.enumerated() {
            guard i < shown.count else { b.isHidden = true; continue }
            let s = shown[i]
            b.isHidden = false
            b.setTitle(s.kind == .typed ? "“\(s.text)”" : s.text, for: .normal)
            let emoji = s.kind == .emoji || s.kind == .shortcode
            b.titleLabel?.font = emoji ? .systemFont(ofSize: 26) : .systemFont(ofSize: 17, weight: s.kind == .correction || (shown.count == 3 && i == 1) ? .semibold : .regular)
            separators[i].isHidden = i >= shown.count - 1
        }
    }
}
