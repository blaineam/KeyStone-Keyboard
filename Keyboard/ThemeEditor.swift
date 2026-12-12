// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit

/// Design-your-own theme (KeyStone Pro): pick a role, drag hue / saturation / brightness, watch the preview change.
final class ThemeEditor: UIView {
    var onSave: ((CustomTheme) -> Void)?
    var onCancel: (() -> Void)?
    private var draft: CustomTheme
    private let preview: ThemePreview
    private let roles = UISegmentedControl(items: ["Background", "Keys", "Text", "Accent"])
    private let mode = UISegmentedControl(items: ["Light", "Dark"])
    private let hue = UISlider(), sat = UISlider(), bri = UISlider()

    init(start: CustomTheme) {
        draft = start
        preview = ThemePreview(theme: start.keyTheme)
        super.init(frame: .zero)
        let header = PanelHeader(title: "Custom theme", actions: [PanelHeader.textButton("Cancel") { [weak self] in self?.onCancel?() }]) { [weak self] in
            guard let self else { return }; self.onSave?(self.draft)
        }
        roles.selectedSegmentIndex = 0; mode.selectedSegmentIndex = start.dark ? 1 : 0
        roles.addAction(UIAction { [weak self] _ in self?.loadSliders() }, for: .valueChanged)
        mode.addAction(UIAction { [weak self] _ in guard let self else { return }; self.draft.dark = self.mode.selectedSegmentIndex == 1; self.refresh() }, for: .valueChanged)
        let sliders = [(hue, "Hue"), (sat, "Colour"), (bri, "Light")].map { (s, name) -> UIStackView in
            s.minimumValue = 0; s.maximumValue = 1
            s.addAction(UIAction { [weak self] _ in self?.sliderMoved() }, for: .valueChanged)
            let l = UILabel(); l.text = name; l.font = .systemFont(ofSize: 13); l.textColor = .secondaryLabel
            l.widthAnchor.constraint(equalToConstant: 46).isActive = true
            let r = UIStackView(arrangedSubviews: [l, s]); r.axis = .horizontal; r.spacing = 8; return r
        }
        preview.heightAnchor.constraint(equalToConstant: 84).isActive = true
        let stack = UIStackView(arrangedSubviews: [preview, roles] + sliders + [mode]); stack.axis = .vertical; stack.spacing = 12
        let scroll = UIScrollView(); scroll.alwaysBounceVertical = true
        for v in [header, scroll] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        stack.translatesAutoresizingMaskIntoConstraints = false; scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 4), stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: PanelMetrics.inset + 2),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -(PanelMetrics.inset + 2)),
        ])
        loadSliders()
    }
    required init?(coder: NSCoder) { fatalError() }

    private var role: WritableKeyPath<CustomTheme, UInt32> {
        [\CustomTheme.background, \CustomTheme.letter, \CustomTheme.text, \CustomTheme.accent][max(roles.selectedSegmentIndex, 0)]
    }
    private func loadSliders() {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        CustomTheme.color(draft[keyPath: role]).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        hue.value = Float(h); sat.value = Float(s); bri.value = Float(b); tint()
    }
    private func sliderMoved() {
        draft[keyPath: role] = CustomTheme.hex(UIColor(hue: CGFloat(hue.value), saturation: CGFloat(sat.value), brightness: CGFloat(bri.value), alpha: 1))
        refresh(); tint()
    }
    private func tint() {
        let c = CustomTheme.color(draft[keyPath: role])
        for s in [hue, sat, bri] { s.minimumTrackTintColor = c; s.thumbTintColor = c }
    }
    private func refresh() { preview.theme = draft.keyTheme }
}

extension KeyboardViewController {
    func showThemeEditor() {
        let t = Theme.current
        let start = Settings.shared.customTheme ?? CustomTheme(
            background: CustomTheme.hex(t.background ?? .systemGray5), letter: CustomTheme.hex(t.letter), text: CustomTheme.hex(t.text),
            accent: CustomTheme.hex(t.accent), dark: t.style == .dark)
        let e = ThemeEditor(start: start)
        e.onCancel = { [weak self] in self?.showSettings() }
        e.onSave = { [weak self] custom in
            Settings.shared.customTheme = custom; Settings.shared.themeID = "custom"
            self?.showSettings()
        }
        present(e, minHeight: 300)
    }
}
