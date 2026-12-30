// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit

/// A slider whose track shows the scale it moves along (the rainbow for hue, grey to vivid for colour, dark to light for
/// brightness), so each slider explains itself.
final class ScaleSlider: UISlider {
    private let scale = CAGradientLayer()
    override init(frame: CGRect) {
        super.init(frame: frame)
        scale.startPoint = CGPoint(x: 0, y: 0.5); scale.endPoint = CGPoint(x: 1, y: 0.5)
        scale.borderWidth = 0.5; scale.borderColor = UIColor.gray.withAlphaComponent(0.5).cgColor
        layer.insertSublayer(scale, at: 0)
        minimumTrackTintColor = .clear; maximumTrackTintColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        scale.frame = CGRect(x: 2, y: bounds.midY - 5, width: bounds.width - 4, height: 10); scale.cornerRadius = 5
        CATransaction.commit()
    }
    /// Sets all three scales for the colour the sliders currently describe.
    static func update(hue: ScaleSlider, saturation: ScaleSlider, brightness: ScaleSlider) {
        let h = CGFloat(hue.value), s = CGFloat(saturation.value), b = CGFloat(brightness.value)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        hue.scale.colors = stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { UIColor(hue: CGFloat($0), saturation: 1, brightness: 1, alpha: 1).cgColor }
        saturation.scale.colors = [UIColor(hue: h, saturation: 0, brightness: max(b, 0.35), alpha: 1).cgColor, UIColor(hue: h, saturation: 1, brightness: max(b, 0.35), alpha: 1).cgColor]
        brightness.scale.colors = [UIColor.black.cgColor, UIColor(hue: h, saturation: s, brightness: 1, alpha: 1).cgColor]
        CATransaction.commit()
        let c = UIColor(hue: h, saturation: s, brightness: b, alpha: 1)
        for x in [hue, saturation, brightness] { x.thumbTintColor = c; x.minimumTrackTintColor = .clear; x.maximumTrackTintColor = .clear }
    }
}

/// Shared building blocks so every panel (emoji, GIF, clipboard, writing tools, settings) has the same
/// margins, header and controls.
enum PanelMetrics {
    static let inset: CGFloat = 12
    static let header: CGFloat = 44
    static let field: CGFloat = 36
    static let gap: CGFloat = 10
}

/// Title on the left, actions on the right. The last action is the prominent "Done".
final class PanelHeader: UIView {
    init(title: String, actions: [UIView] = [], doneTitle: String = "Done", done: @escaping () -> Void) {
        super.init(frame: .zero)
        let t = UILabel(); t.text = title; t.font = .systemFont(ofSize: 18, weight: .semibold)
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var cfg = UIButton.Configuration.tinted(); cfg.title = doneTitle; cfg.cornerStyle = .capsule; cfg.buttonSize = .small
        cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = .systemFont(ofSize: 15, weight: .semibold); return a }
        cfg.baseForegroundColor = Theme.accent; cfg.baseBackgroundColor = Theme.accent
        let d = UIButton(configuration: cfg)
        d.addAction(UIAction { _ in done() }, for: .touchUpInside)
        d.accessibilityLabel = "panelDone"
        d.setContentHuggingPriority(.required, for: .horizontal); d.setContentCompressionResistancePriority(.required, for: .horizontal)
        let right = UIStackView(arrangedSubviews: actions + [d]); right.axis = .horizontal; right.spacing = 6; right.alignment = .center
        for v in [t, right] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            t.leadingAnchor.constraint(equalTo: leadingAnchor, constant: PanelMetrics.inset + 2), t.centerYAnchor.constraint(equalTo: centerYAnchor),
            right.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -PanelMetrics.inset), right.centerYAnchor.constraint(equalTo: centerYAnchor),
            t.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -8),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: PanelMetrics.header) }

    /// A quiet text button for secondary header actions (Clear).
    static func textButton(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system); b.setTitle(title, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 15)
        b.tintColor = Theme.secondaryIconColor; b.addAction(UIAction { _ in action() }, for: .touchUpInside); return b
    }
}

/// A fake search field. A keyboard extension cannot host a real text field, so the keyboard's own keys type into
/// this one (see `TextSink`). The caret blinks and the border is lit so it reads as focused.
final class SearchField: UIView {
    var onClear: (() -> Void)?
    private let glass = UIImageView(image: UIImage(systemName: "magnifyingglass"))
    private let textLabel = UILabel(), placeholderLabel = UILabel()
    private let caret = UIView()
    private var glassView: UIVisualEffectView!
    private let clear = UIButton(type: .system)
    var text = "" { didSet { update() } }
    var placeholder: String { didSet { placeholderLabel.text = placeholder } }

    init(placeholder: String) {
        self.placeholder = placeholder
        super.init(frame: .zero)
        // Pill with the system glass material (blur before iOS 26), lit with the accent while it has focus.
        let fx: UIVisualEffect
        if #available(iOS 26.0, *) { fx = UIGlassEffect() } else { fx = UIBlurEffect(style: .systemUltraThinMaterial) }
        glassView = UIVisualEffectView(effect: fx)
        glassView.isUserInteractionEnabled = false; glassView.translatesAutoresizingMaskIntoConstraints = false
        glassView.clipsToBounds = true
        addSubview(glassView)
        NSLayoutConstraint.activate([glassView.leadingAnchor.constraint(equalTo: leadingAnchor), glassView.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     glassView.topAnchor.constraint(equalTo: topAnchor), glassView.bottomAnchor.constraint(equalTo: bottomAnchor)])
        backgroundColor = UIColor.label.withAlphaComponent(0.04)
        layer.borderWidth = 1.5
        glass.tintColor = Theme.secondaryIconColor; glass.contentMode = .scaleAspectFit
        textLabel.font = .systemFont(ofSize: 17); textLabel.lineBreakMode = .byTruncatingHead
        textLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        placeholderLabel.font = .systemFont(ofSize: 17); placeholderLabel.textColor = Theme.secondaryIconColor; placeholderLabel.text = placeholder
        caret.layer.cornerRadius = 1
        clear.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal); clear.tintColor = .tertiaryLabel
        clear.addAction(UIAction { [weak self] _ in self?.onClear?() }, for: .touchUpInside)
        clear.accessibilityLabel = "clearSearch"
        for v in [glass, textLabel, caret, placeholderLabel, clear] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), glass.centerYAnchor.constraint(equalTo: centerYAnchor), glass.widthAnchor.constraint(equalToConstant: 16),
            textLabel.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 8), textLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            textLabel.trailingAnchor.constraint(lessThanOrEqualTo: clear.leadingAnchor, constant: -10),
            caret.leadingAnchor.constraint(equalTo: textLabel.trailingAnchor, constant: 1), caret.centerYAnchor.constraint(equalTo: centerYAnchor),
            caret.widthAnchor.constraint(equalToConstant: 2), caret.heightAnchor.constraint(equalToConstant: 20),
            placeholderLabel.leadingAnchor.constraint(equalTo: caret.trailingAnchor, constant: 4), placeholderLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -10),
            clear.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), clear.centerYAnchor.constraint(equalTo: centerYAnchor),
            clear.widthAnchor.constraint(equalToConstant: 28), clear.heightAnchor.constraint(equalToConstant: 28),
        ])
        update(); refreshColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: SearchField, _) in v.refreshColors() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2; glassView.layer.cornerRadius = bounds.height / 2
    }
    private func refreshColors() {
        layer.borderColor = Theme.accent.withAlphaComponent(0.8).cgColor
        caret.backgroundColor = Theme.accent
    }
    private func update() {
        textLabel.text = text; clear.isHidden = text.isEmpty; placeholderLabel.isHidden = !text.isEmpty
        textLabel.textColor = Theme.iconColor
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        caret.layer.removeAllAnimations()
        guard window != nil else { return }
        let blink = CABasicAnimation(keyPath: "opacity"); blink.fromValue = 1; blink.toValue = 0.05
        blink.duration = 0.55; blink.autoreverses = true; blink.repeatCount = .infinity
        caret.layer.add(blink, forKey: "blink")
    }
}

/// Search field on the left, Cancel on the right. Shared by emoji search and GIF search.
func searchRow(field: SearchField, cancel: @escaping () -> Void) -> UIView {
    let row = UIView()
    let b = UIButton(type: .system); b.setTitle("Cancel", for: .normal); b.titleLabel?.font = .systemFont(ofSize: 17); b.tintColor = Theme.accent
    b.addAction(UIAction { _ in cancel() }, for: .touchUpInside); b.accessibilityLabel = "searchCancel"
    b.setContentHuggingPriority(.required, for: .horizontal); b.setContentCompressionResistancePriority(.required, for: .horizontal)
    for v in [field, b] { v.translatesAutoresizingMaskIntoConstraints = false; row.addSubview(v) }
    NSLayoutConstraint.activate([
        field.leadingAnchor.constraint(equalTo: row.leadingAnchor), field.topAnchor.constraint(equalTo: row.topAnchor), field.bottomAnchor.constraint(equalTo: row.bottomAnchor),
        b.leadingAnchor.constraint(equalTo: field.trailingAnchor, constant: 10), b.trailingAnchor.constraint(equalTo: row.trailingAnchor), b.centerYAnchor.constraint(equalTo: row.centerYAnchor),
    ])
    return row
}

// MARK: - Theme preview

/// A miniature keyboard drawn in a theme's own colours.
final class ThemePreview: UIView {
    var theme: KeyTheme { didSet { setNeedsDisplay() } }
    var isPicked = false { didSet { setNeedsDisplay() } }
    init(theme: KeyTheme) {
        self.theme = theme; super.init(frame: .zero)
        backgroundColor = .clear; isOpaque = false
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (v: ThemePreview, _) in v.setNeedsDisplay() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let t = theme, dark = (t.style ?? traitCollection.userInterfaceStyle) == .dark
        let sys = t.id == "system"
        let bg = t.background ?? (dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.82, green: 0.84, blue: 0.86, alpha: 1))
        let letter = sys ? (dark ? UIColor(white: 0.42, alpha: 1) : .white) : t.letter
        let fn = sys ? (dark ? UIColor(white: 0.27, alpha: 1) : UIColor(red: 0.68, green: 0.70, blue: 0.73, alpha: 1)) : t.function
        let ink: UIColor = sys ? (dark ? .white : .black) : t.text
        let card = UIBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), cornerRadius: 14)
        bg.setFill(); card.fill()
        card.addClip()
        let pad: CGFloat = 8, gap: CGFloat = 3
        let inner = bounds.insetBy(dx: pad + 2, dy: pad)
        // toolbar glyph dots
        ink.withAlphaComponent(0.55).setFill()
        for i in 0..<5 { UIBezierPath(ovalIn: CGRect(x: inner.minX + 4 + CGFloat(i) * (inner.width - 8) / 4.6, y: inner.minY, width: 5, height: 5)).fill() }
        let rowsTop = inner.minY + 12
        let rowH = (inner.maxY - rowsTop - gap * 3) / 4
        func row(_ r: Int, _ cells: [(CGFloat, UIColor)], inset: CGFloat = 0) {
            let y = rowsTop + CGFloat(r) * (rowH + gap)
            let totalUnits = cells.reduce(0) { $0 + $1.0 }
            let avail = inner.width - inset * 2 - gap * CGFloat(cells.count - 1)
            var x = inner.minX + inset
            for (u, c) in cells {
                let w = avail * u / totalUnits
                c.setFill(); UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: rowH), cornerRadius: 2.5).fill(); x += w + gap
            }
        }
        row(0, Array(repeating: (1, letter), count: 8))
        row(1, Array(repeating: (1, letter), count: 7), inset: 5)
        row(2, [(1.5, fn)] + Array(repeating: (1, letter), count: 5) + [(1.5, fn)])
        row(3, [(1.4, fn), (1, fn), (5, letter), (2, sys ? UIColor.systemBlue : t.accent)])
        if isPicked {
            Theme.accent.setStroke()
            let b = UIBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), cornerRadius: 14); b.lineWidth = 6; b.stroke()
        }
    }
}

/// Preview plus name, one tappable unit.
final class ThemeCard: UIControl {
    let preview: ThemePreview
    init(theme: KeyTheme, picked: Bool, tap: @escaping () -> Void) {
        preview = ThemePreview(theme: theme); preview.isPicked = picked
        super.init(frame: .zero)
        preview.isUserInteractionEnabled = false
        let name = UILabel(); name.text = theme.name; name.font = .systemFont(ofSize: 12, weight: picked ? .semibold : .regular)
        name.textColor = picked ? .label : .secondaryLabel; name.textAlignment = .center
        for v in [preview, name] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: topAnchor), preview.leadingAnchor.constraint(equalTo: leadingAnchor), preview.trailingAnchor.constraint(equalTo: trailingAnchor),
            preview.widthAnchor.constraint(equalToConstant: 112), preview.heightAnchor.constraint(equalToConstant: 78),
            name.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 4), name.leadingAnchor.constraint(equalTo: leadingAnchor), name.trailingAnchor.constraint(equalTo: trailingAnchor), name.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        addAction(UIAction { _ in tap() }, for: .touchUpInside)
        isAccessibilityElement = true; accessibilityTraits = .button
        accessibilityLabel = theme.name; accessibilityIdentifier = "theme-\(theme.id)"
    }
    required init?(coder: NSCoder) { fatalError() }
}
