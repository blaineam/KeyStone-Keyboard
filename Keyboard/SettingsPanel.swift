// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

/// Settings shown inside the keyboard (so they work without opening the app or granting Full Access).
final class SettingsPanel: UIView {
    var onDone: (() -> Void)?
    var onResetLearning: (() -> Void)?
    var onRevokeKlipy: (() -> Void)?
    var onPro: ((String) -> Void)?
    var onScore: (() -> TypingScore)?
    var onEditTheme: (() -> Void)?
    var hasFullAccess = false
    private var built = false
    /// Builds the rows once, after the properties above are set.
    func build() { guard !built else { return }; built = true; rebuild() }
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let s = Settings.shared

    override init(frame: CGRect) {
        super.init(frame: frame)
        let header = PanelHeader(title: "Settings") { [weak self] in self?.onDone?() }
        header.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false; content.translatesAutoresizingMaskIntoConstraints = false
        content.axis = .vertical; content.spacing = 0
        addSubview(header); addSubview(scroll); scroll.addSubview(content)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
            content.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: PanelMetrics.inset + 2),
            content.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -(PanelMetrics.inset + 2)),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    private var accentPickerOpen = false
    private func accentSliders() -> UIView {
        var h: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
        CustomTheme.color(s.accentHex ?? 0x0A84FF).getHue(&h, saturation: &sa, brightness: &br, alpha: &al)
        let sliders = [("Hue", h), ("Vividness", sa), ("Brightness", br)].map { (name, v) -> (ScaleSlider, UIStackView) in
            let sl = ScaleSlider(); sl.value = Float(v)
            let l = UILabel(); l.text = name; l.font = .systemFont(ofSize: 13); l.widthAnchor.constraint(equalToConstant: 74).isActive = true
            let row = UIStackView(arrangedSubviews: [l, sl]); row.spacing = 8; return (sl, row)
        }
        let (hs, ss, bs) = (sliders[0].0, sliders[1].0, sliders[2].0)
        let apply = { [weak self] in
            let c = UIColor(hue: CGFloat(hs.value), saturation: CGFloat(ss.value), brightness: CGFloat(bs.value), alpha: 1)
            ScaleSlider.update(hue: hs, saturation: ss, brightness: bs)
            self?.s.accentHex = CustomTheme.hex(c)
        }
        for x in [hs, ss, bs] { x.addAction(UIAction { _ in apply() }, for: .valueChanged) }
        ScaleSlider.update(hue: hs, saturation: ss, brightness: bs)
        let stack = UIStackView(arrangedSubviews: sliders.map { $0.1 }); stack.axis = .vertical; stack.spacing = 6
        return pad(stack)
    }
    private func rebuild() {
        content.arrangedSubviews.forEach { $0.removeFromSuperview() }
        header("Theme")
        let tscroll = UIScrollView(); tscroll.showsHorizontalScrollIndicator = false; tscroll.clipsToBounds = false
        let trow = UIStackView(); trow.axis = .horizontal; trow.spacing = 12; trow.alignment = .top; trow.translatesAutoresizingMaskIntoConstraints = false
        tscroll.addSubview(trow); tscroll.heightAnchor.constraint(equalToConstant: 108).isActive = true
        NSLayoutConstraint.activate([trow.leadingAnchor.constraint(equalTo: tscroll.contentLayoutGuide.leadingAnchor), trow.trailingAnchor.constraint(equalTo: tscroll.contentLayoutGuide.trailingAnchor),
                                     trow.topAnchor.constraint(equalTo: tscroll.contentLayoutGuide.topAnchor, constant: 4), trow.bottomAnchor.constraint(equalTo: tscroll.contentLayoutGuide.bottomAnchor)])
        for t in Theme.all {
            let locked = !ProStore.cachedPro && !ProCatalog.freeThemes.contains(t.id)
            let card = ThemeCard(theme: t, picked: s.themeID == t.id) { [weak self] in
                if locked { self?.onPro?("More themes"); return }
                self?.s.themeID = t.id; self?.rebuild()
            }
            if locked {
                card.alpha = 0.6
                let lock = UIImageView(image: UIImage(systemName: "lock.fill")); lock.tintColor = .white; lock.translatesAutoresizingMaskIntoConstraints = false; lock.isUserInteractionEnabled = false
                card.addSubview(lock)
                NSLayoutConstraint.activate([lock.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -8), lock.topAnchor.constraint(equalTo: card.topAnchor, constant: 8)])
            }
            trow.addArrangedSubview(card)
        }
        let customLocked = !ProStore.cachedPro
        let custom = ThemeCard(theme: s.customTheme?.keyTheme ?? CustomTheme.starter.keyTheme, picked: s.themeID == "custom") { [weak self] in
            if customLocked { self?.onPro?("Custom themes"); return }
            self?.onEditTheme?()
        }
        if customLocked { custom.alpha = 0.6 }
        trow.addArrangedSubview(custom)
        content.addArrangedSubview(tscroll)
        header("Accent colour" + (ProStore.cachedPro ? "" : " (Pro)"))
        let sw = UIStackView(); sw.axis = .horizontal; sw.spacing = 10; sw.alignment = .center
        let choices: [(String, UInt32?)] = [("Auto", nil), ("Blue", 0x0A84FF), ("Indigo", 0x5E5CE6), ("Purple", 0xBF5AF2), ("Pink", 0xFF375F), ("Red", 0xFF453A), ("Orange", 0xFF9F0A), ("Green", 0x30D158), ("Teal", 0x40C8E0)]
        for (name, hex) in choices {
            let b = UIButton(type: .custom); b.accessibilityLabel = "accent-\(name)"
            b.widthAnchor.constraint(equalToConstant: 30).isActive = true; b.heightAnchor.constraint(equalToConstant: 30).isActive = true
            b.layer.cornerRadius = 15
            b.backgroundColor = hex.map(CustomTheme.color) ?? .systemGray3
            if hex == nil { b.setTitle("A", for: .normal); b.titleLabel?.font = .systemFont(ofSize: 13, weight: .bold); b.setTitleColor(.label, for: .normal) }
            if s.accentHex == hex { b.layer.borderWidth = 3; b.layer.borderColor = UIColor.label.cgColor }
            b.addAction(UIAction { [weak self] _ in if !ProStore.cachedPro { self?.onPro?("Accent colour"); return }; self?.s.accentHex = hex; self?.rebuild() }, for: .touchUpInside)
            sw.addArrangedSubview(b)
        }
        // A free choice: the last swatch opens hue, colour and light sliders for any accent at all.
        let presets = Set(choices.compactMap { $0.1 })
        let isCustomAccent = s.accentHex.map { !presets.contains($0) } ?? false
        let cb = UIButton(type: .custom); cb.accessibilityLabel = "accent-Custom"
        cb.widthAnchor.constraint(equalToConstant: 30).isActive = true; cb.heightAnchor.constraint(equalToConstant: 30).isActive = true
        cb.layer.cornerRadius = 15; cb.clipsToBounds = true
        if isCustomAccent, let h = s.accentHex { cb.backgroundColor = CustomTheme.color(h); cb.layer.borderWidth = 3; cb.layer.borderColor = UIColor.label.cgColor }
        else {
            let g = CAGradientLayer(); g.type = .conic; g.frame = CGRect(x: 0, y: 0, width: 30, height: 30)
            g.startPoint = CGPoint(x: 0.5, y: 0.5); g.endPoint = CGPoint(x: 0.5, y: 0)
            g.colors = stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { UIColor(hue: $0, saturation: 0.85, brightness: 1, alpha: 1).cgColor }
            cb.layer.addSublayer(g)
            let plus = UIImageView(image: UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold)))
            plus.tintColor = .white; plus.frame = CGRect(x: 8, y: 8, width: 14, height: 14); plus.isUserInteractionEnabled = false; cb.addSubview(plus)
        }
        cb.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if !ProStore.cachedPro { self.onPro?("Accent colour"); return }
            self.accentPickerOpen.toggle()
            if self.accentPickerOpen, self.s.accentHex == nil || presets.contains(self.s.accentHex!) { self.s.accentHex = 0x0A84FF }
            self.rebuild()
        }, for: .touchUpInside)
        sw.addArrangedSubview(cb)
        let swScroll = UIScrollView(); swScroll.showsHorizontalScrollIndicator = false
        sw.translatesAutoresizingMaskIntoConstraints = false; swScroll.addSubview(sw)
        swScroll.heightAnchor.constraint(equalToConstant: 40).isActive = true
        NSLayoutConstraint.activate([sw.leadingAnchor.constraint(equalTo: swScroll.contentLayoutGuide.leadingAnchor), sw.trailingAnchor.constraint(equalTo: swScroll.contentLayoutGuide.trailingAnchor),
                                     sw.topAnchor.constraint(equalTo: swScroll.contentLayoutGuide.topAnchor, constant: 4), sw.bottomAnchor.constraint(equalTo: swScroll.contentLayoutGuide.bottomAnchor)])
        content.addArrangedSubview(swScroll)
        if accentPickerOpen, ProStore.cachedPro { content.addArrangedSubview(accentSliders()) }
        let an = UILabel(); an.font = .systemFont(ofSize: 12); an.textColor = .secondaryLabel; an.numberOfLines = 0
        an.text = "Used by the emoji menu, swipe trail, return key and highlights. Auto follows your theme."
        content.addArrangedSubview(pad(an))
        header("Toolbar")
        toggle("Writing tools", \.toolAI); toggle("GIF search" + (ProStore.cachedPro ? "" : " (Pro)"), \.toolGIF); toggle("Clipboard" + (ProStore.cachedPro ? "" : " (Pro)"), \.toolClipboard)
        toggle("Undo and redo", \.toolUndoRedo); toggle("Settings button", \.toolSettings)
        let tn = UILabel(); tn.font = .systemFont(ofSize: 12); tn.textColor = .secondaryLabel; tn.numberOfLines = 0
        tn.text = "Everything here is optional. With the Settings button off, press and hold the toolbar to open Settings."
        content.addArrangedSubview(pad(tn))
        header("Typing")
        toggle("Autocorrect", \.autocorrect); toggle("Word suggestions", \.suggestions); toggle("Next-word predictions", \.nextWord); toggle("Emoji suggestions", \.emojiSwaps)
        let eg = UISegmentedControl(items: ["🧑", "👩", "👨"])
        for (i, name) in ["Neutral", "Woman", "Man"].enumerated() { eg.setImage(Self.emojiImage(eg.titleForSegment(at: i) ?? "", name), forSegmentAt: i) }
        eg.selectedSegmentIndex = s.emojiGender.rawValue
        eg.accessibilityLabel = "emojiGender"
        eg.addAction(UIAction { [weak self, weak eg] _ in self?.s.emojiGender = EmojiGender(rawValue: eg?.selectedSegmentIndex ?? 0) ?? .neutral }, for: .valueChanged)
        row(label("Suggest emoji people as"), eg)
        let en = UILabel(); en.font = .systemFont(ofSize: 12); en.textColor = .secondaryLabel; en.numberOfLines = 0
        en.text = "KeyStone learns the one you use for each emoji: pick it once from the emoji menu and it is suggested from then on. This choice is for emoji you haven't picked yet."
        content.addArrangedSubview(pad(en))
        toggle("Auto-capitalization", \.autoCap); toggle("Double-space for period", \.doubleSpacePeriod); toggle("Swipe typing", \.swipeTyping)
        header("Feel")
        toggle("Haptic feedback" + (hasFullAccess ? "" : " (needs Full Access)"), \.haptics); toggle("Key click sound", \.keyClick)
        toggle("Two-tone keys", \.twoTone)
        let clear = UISlider(); clear.minimumValue = 0; clear.maximumValue = 0.7; clear.value = Float(s.keyClear)
        clear.addAction(UIAction { [weak self, weak clear] _ in guard let self, let clear else { return }
            if !ProStore.cachedPro { clear.value = 0; self.onPro?("Translucent keys"); return }
            self.s.keyClear = Double(clear.value) }, for: .valueChanged)
        row(label("Translucent keys" + (ProStore.cachedPro ? "" : " (Pro)")), clear)
        header("Layout")
        let seg = UISegmentedControl(items: ["Swipe to show", "Always", "Off"])
        seg.selectedSegmentIndex = s.numberRowMode.rawValue
        seg.addAction(UIAction { [weak self, weak seg] _ in self?.s.numberRowMode = Settings.NumberRow(rawValue: seg?.selectedSegmentIndex ?? 0) ?? .swipe }, for: .valueChanged)
        row(label("Number row"), seg)
        toggle("Emoji key (off puts emoji in the toolbar)", \.emojiKey)
        toggle("Developer symbols page" + (ProStore.cachedPro ? "" : " (Pro)"), \.developerPage)
        header("Clipboard")
        toggle("Save copies automatically", \.clipboardAuto)
        let cn = UILabel(); cn.font = .systemFont(ofSize: 12); cn.textColor = .secondaryLabel; cn.numberOfLines = 0
        cn.text = "iOS asks to allow pasting each time. To stop the prompt, set Settings › KeyStone › Paste from Other Apps to Allow. With this off, copies are saved when you open the clipboard."
        content.addArrangedSubview(pad(cn))
        header("Typing score")
        toggle("Track accuracy and streaks", \.scoreEnabled)
        let sc = onScore?() ?? TypingScore()
        let sl = UILabel(); sl.font = .systemFont(ofSize: 14); sl.numberOfLines = 0
        sl.text = "Streak \(sc.streak) · best \(sc.bestStreak)\nToday \(Int((sc.accuracyToday * 100).rounded()))% accurate over \(sc.typedToday) keys\nAll time \(Int((sc.accuracyAll * 100).rounded()))% · \(sc.currentDayStreak()) day streak (best \(sc.bestDayStreak))"
        content.addArrangedSubview(pad(sl))
        let sn = UILabel(); sn.font = .systemFont(ofSize: 12); sn.textColor = .secondaryLabel; sn.numberOfLines = 0
        sn.text = "A streak is keys in a row without backspacing something you just typed. A day counts at 50 keys and 90% accuracy. Only counts are kept; nothing you type is stored."
        content.addArrangedSubview(pad(sn))
        if ProStore.devTools {
            header("Touch diagnostics")
            let dg = UILabel(); dg.font = .monospacedSystemFont(ofSize: 11, weight: .regular); dg.textColor = .secondaryLabel; dg.numberOfLines = 0; dg.text = Diag.summary
            content.addArrangedSubview(pad(dg))
            let dr = UIButton(type: .system); dr.setTitle("Reset counters", for: .normal)
            dr.addAction(UIAction { [weak self] _ in Diag.reset(); self?.rebuild() }, for: .touchUpInside)
            content.addArrangedSubview(pad(dr))
            let cp = UIButton(type: .system); cp.setTitle("Copy typing log (paste it to the developer)", for: .normal)
            cp.addAction(UIAction { [weak cp] _ in UIPasteboard.general.string = Diag.logText; cp?.setTitle("Copied", for: .normal) }, for: .touchUpInside)
            content.addArrangedSubview(pad(cp))
        }
        header("Services and privacy")
        let kl = UILabel(); kl.text = s.klipyAccepted ? "KLIPY GIF search: allowed" : "KLIPY GIF search: asks the first time you open GIFs"; kl.font = .systemFont(ofSize: 15)
        if s.klipyAccepted {
            let b = UIButton(type: .system); b.setTitle("Revoke", for: .normal)
            b.addAction(UIAction { [weak self] _ in self?.s.klipyAccepted = false; self?.onRevokeKlipy?(); self?.rebuild() }, for: .touchUpInside)
            row(kl, b)
        } else { content.addArrangedSubview(pad(kl)) }
        let ind = UILabel(); ind.font = .systemFont(ofSize: 13); ind.textColor = .secondaryLabel; ind.numberOfLines = 0
        ind.text = "GIFs are provided by KLIPY. KeyStone is independently developed and is not affiliated with or endorsed by KLIPY."
        content.addArrangedSubview(pad(ind))
        let fa = UILabel(); fa.font = .systemFont(ofSize: 13); fa.textColor = .secondaryLabel; fa.numberOfLines = 0
        fa.text = hasFullAccess ? "Full Access is on. It is used only for haptics, GIF search and sending GIFs. What you type never leaves your device."
                                : "Full Access is off. Typing, swipe, autocorrect and emoji work fully on device. Turn it on in Settings › General › Keyboard › Keyboards › KeyStone for haptics and GIFs."
        content.addArrangedSubview(pad(fa))
        header("Learning")
        let reset = UIButton(type: .system); reset.setTitle("Forget everything learned", for: .normal); reset.contentHorizontalAlignment = .leading
        reset.addAction(UIAction { [weak self] _ in self?.onResetLearning?() }, for: .touchUpInside)
        content.addArrangedSubview(pad(reset))
    }

    /// An emoji as a segment image, so VoiceOver reads the choice and not the picture.
    private static func emojiImage(_ e: String, _ name: String) -> UIImage {
        let t = NSAttributedString(string: e, attributes: [.font: UIFont.systemFont(ofSize: 20)]), size = t.size()
        let i = UIGraphicsImageRenderer(size: size).image { _ in t.draw(at: .zero) }.withRenderingMode(.alwaysOriginal)
        i.accessibilityLabel = name
        return i
    }
    private func header(_ t: String) {
        let l = UILabel(); l.text = t.uppercased(); l.font = .systemFont(ofSize: 12, weight: .semibold); l.textColor = .secondaryLabel
        let v = pad(l); v.layoutMargins = UIEdgeInsets(top: 14, left: 0, bottom: 4, right: 0); content.addArrangedSubview(v)
    }
    private func label(_ t: String) -> UILabel { let l = UILabel(); l.text = t; l.font = .systemFont(ofSize: 16); l.numberOfLines = 0; return l }
    private func pad(_ v: UIView) -> UIView {
        let c = UIView(); v.translatesAutoresizingMaskIntoConstraints = false; c.addSubview(v)
        c.layoutMargins = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        NSLayoutConstraint.activate([v.leadingAnchor.constraint(equalTo: c.layoutMarginsGuide.leadingAnchor), v.trailingAnchor.constraint(equalTo: c.layoutMarginsGuide.trailingAnchor),
                                     v.topAnchor.constraint(equalTo: c.layoutMarginsGuide.topAnchor), v.bottomAnchor.constraint(equalTo: c.layoutMarginsGuide.bottomAnchor)])
        return c
    }
    private func row(_ left: UIView, _ right: UIView) {
        let h = UIStackView(arrangedSubviews: [left, right]); h.axis = .horizontal; h.spacing = 12; h.alignment = .center
        left.setContentHuggingPriority(.defaultLow, for: .horizontal); right.setContentHuggingPriority(.required, for: .horizontal)
        right.setContentCompressionResistancePriority(.required, for: .horizontal)
        content.addArrangedSubview(pad(h))
    }
    private func toggle(_ title: String, _ key: ReferenceWritableKeyPath<Settings, Bool>) {
        let sw = UISwitch(); sw.isOn = s[keyPath: key]
        sw.addAction(UIAction { [weak self, weak sw] _ in self?.s[keyPath: key] = sw?.isOn ?? false }, for: .valueChanged)
        row(label(title), sw)
    }
}
