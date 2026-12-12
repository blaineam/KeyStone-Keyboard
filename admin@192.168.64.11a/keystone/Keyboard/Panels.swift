// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Shared bits

/// A button that fires on touch-down and repeats while held (delete in panels).
final class RepeatButton: UIButton {
    var action: (() -> Void)?
    private var task: Task<Void, Never>?
    override init(frame: CGRect) {
        super.init(frame: frame)
        addTarget(self, action: #selector(down), for: .touchDown)
        for e: UIControl.Event in [.touchUpInside, .touchUpOutside, .touchCancel] { addTarget(self, action: #selector(up), for: e) }
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func down() {
        action?()
        task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            while let self, !Task.isCancelled { self.action?(); try? await Task.sleep(for: .milliseconds(70)) }
        }
    }
    @objc private func up() { task?.cancel() }
}

// MARK: - Emoji panel

final class EmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onInsert: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onClose: (() -> Void)?
    var onSearch: (() -> Void)?
    private let index: EmojiIndex
    private var sections: [(title: String, items: [EmojiEntry])] = []
    private let collection: UICollectionView
    private let toneStrip = UIStackView()
    private let tabs = UIStackView()
    private var tabButtons: [UIButton] = []
    private let icons = ["clock", "face.smiling", "person", "pawprint", "fork.knife", "figure.run", "car", "lightbulb", "number", "flag"]
    private static let order = ["Smileys & Emotion", "People & Body", "Animals & Nature", "Food & Drink", "Activities", "Travel & Places", "Objects", "Symbols", "Flags"]

    init(index: EmojiIndex, recents: [String]) {
        self.index = index
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 0; layout.minimumLineSpacing = 2
        layout.headerReferenceSize = CGSize(width: 0, height: 28)
        layout.sectionInset = UIEdgeInsets(top: 0, left: 4, bottom: 6, right: 4)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        let byEmoji = Dictionary(uniqueKeysWithValues: index.entries.map { ($0.emoji, $0) })
        let recentEntries = recents.compactMap { byEmoji[$0] }
        if !recentEntries.isEmpty { sections.append(("Frequently Used", recentEntries)) }
        for c in Self.order where index.categories.contains(c) { sections.append((c, index.entries(in: c))) }
        collection.dataSource = self; collection.delegate = self; collection.backgroundColor = .clear
        collection.register(EmojiCell.self, forCellWithReuseIdentifier: "e")
        collection.register(EmojiHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "h")
        collection.translatesAutoresizingMaskIntoConstraints = false; addSubview(collection)

        // The search "field" is a button: it opens the search view, where the keyboard's keys type into a real-looking field.
        let fieldBtn = UIButton(type: .system)
        var fc: UIButton.Configuration
        fc = .gray()
        fc.title = "Search Emoji"; fc.image = UIImage(systemName: "magnifyingglass"); fc.imagePadding = 8
        fc.baseForegroundColor = .secondaryLabel; fc.cornerStyle = .capsule
        fc.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
        fieldBtn.configuration = fc; fieldBtn.contentHorizontalAlignment = .leading
        fieldBtn.addAction(UIAction { [weak self] _ in self?.onSearch?() }, for: .touchUpInside)
        fieldBtn.accessibilityLabel = "emojiSearch"
        fieldBtn.translatesAutoresizingMaskIntoConstraints = false; addSubview(fieldBtn)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:))); lp.minimumPressDuration = 0.35
        collection.addGestureRecognizer(lp)

        let bottom = UIView(); bottom.translatesAutoresizingMaskIntoConstraints = false; addSubview(bottom)
        let abc = UIButton(type: .system); abc.setTitle("ABC", for: .normal); abc.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        abc.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside); abc.accessibilityLabel = "emojiABC"; abc.tintColor = Theme.accent
        let del = RepeatButton(); del.setImage(UIImage(systemName: "delete.left"), for: .normal); del.tintColor = Theme.iconColor
        del.action = { [weak self] in self?.onDelete?() }
        tabs.axis = .horizontal; tabs.distribution = .fillEqually
        for (i, sec) in sections.enumerated() {
            let b = UIButton(type: .system)
            let name = sec.title == "Frequently Used" ? "clock" : (Self.order.firstIndex(of: sec.title).map { icons[$0 + 1] } ?? "face.smiling")
            b.setImage(UIImage(systemName: name), for: .normal); b.tintColor = Theme.secondaryIconColor
            b.addAction(UIAction { [weak self] _ in self?.scroll(to: i) }, for: .touchUpInside)
            tabs.addArrangedSubview(b); tabButtons.append(b)
        }
        for v in [abc, tabs, del] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; bottom.addSubview(v) }
        toneStrip.axis = .horizontal; toneStrip.distribution = .fillEqually; toneStrip.isHidden = true
        toneStrip.backgroundColor = .secondarySystemBackground; toneStrip.layer.cornerRadius = 10; toneStrip.clipsToBounds = true
        toneStrip.translatesAutoresizingMaskIntoConstraints = true
        addSubview(toneStrip)
        let m = PanelMetrics.inset
        NSLayoutConstraint.activate([
            fieldBtn.topAnchor.constraint(equalTo: topAnchor, constant: 8), fieldBtn.leadingAnchor.constraint(equalTo: leadingAnchor, constant: m),
            fieldBtn.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -m), fieldBtn.heightAnchor.constraint(equalToConstant: PanelMetrics.field),
            collection.topAnchor.constraint(equalTo: topAnchor), collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor), collection.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            bottom.leadingAnchor.constraint(equalTo: leadingAnchor), bottom.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6), bottom.heightAnchor.constraint(equalToConstant: 42),
            abc.leadingAnchor.constraint(equalTo: bottom.leadingAnchor, constant: m), abc.centerYAnchor.constraint(equalTo: bottom.centerYAnchor), abc.widthAnchor.constraint(equalToConstant: 48),
            del.trailingAnchor.constraint(equalTo: bottom.trailingAnchor, constant: -m), del.centerYAnchor.constraint(equalTo: bottom.centerYAnchor), del.widthAnchor.constraint(equalToConstant: 48), del.heightAnchor.constraint(equalToConstant: 38),
            tabs.leadingAnchor.constraint(equalTo: abc.trailingAnchor, constant: 6), tabs.trailingAnchor.constraint(equalTo: del.leadingAnchor, constant: -6),
            tabs.topAnchor.constraint(equalTo: bottom.topAnchor), tabs.bottomAnchor.constraint(equalTo: bottom.bottomAnchor),
        ])
        highlightTab(0)
        collection.contentInsetAdjustmentBehavior = .never
        self.fieldButton = fieldBtn
        let hdr = UIView(); hdr.backgroundColor = Theme.panelHeader; hdr.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hdr); self.headerBacking = hdr
        NSLayoutConstraint.activate([hdr.topAnchor.constraint(equalTo: topAnchor), hdr.leadingAnchor.constraint(equalTo: leadingAnchor), hdr.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     hdr.bottomAnchor.constraint(equalTo: fieldBtn.bottomAnchor, constant: 6)])
        addSubview(fieldBtn)                  // sits on a solid strip; the grid scrolls cleanly underneath
    }
    required init?(coder: NSCoder) { fatalError() }
    private var fieldButton: UIButton?
    private var headerBacking: UIView?
    private var lastInset: CGFloat = -1
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let f = fieldButton else { return }
        let inset = f.frame.maxY + 6
        if abs(inset - lastInset) > 0.5 {
            let first = lastInset < 0; lastInset = inset
            collection.contentInset.top = inset; collection.verticalScrollIndicatorInsets.top = inset
            if first { collection.setContentOffset(CGPoint(x: 0, y: -inset), animated: false) }
        }
    }

    private func highlightTab(_ i: Int) {
        for (j, b) in tabButtons.enumerated() { b.tintColor = j == i ? Theme.accent : Theme.secondaryIconColor }
    }
    func scrollViewDidScroll(_ sv: UIScrollView) {
        let top = collection.indexPathsForVisibleItems.map { $0.section }.min() ?? 0
        highlightTab(top)
    }
    private func scroll(to s: Int) {
        guard sections.indices.contains(s), let attrs = collection.layoutAttributesForSupplementaryElement(ofKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: s)) else { return }
        collection.setContentOffset(CGPoint(x: 0, y: attrs.frame.minY - collection.contentInset.top), animated: true)
    }

    func numberOfSections(in cv: UICollectionView) -> Int { sections.count }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { sections[s].items.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "e", for: ip) as! EmojiCell
        c.label.text = sections[ip.section].items[ip.item].emoji; return c
    }
    func collectionView(_ cv: UICollectionView, viewForSupplementaryElementOfKind k: String, at ip: IndexPath) -> UICollectionReusableView {
        let h = cv.dequeueReusableSupplementaryView(ofKind: k, withReuseIdentifier: "h", for: ip) as! EmojiHeader
        h.label.text = sections[ip.section].title.uppercased(); return h
    }
    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let usable = cv.bounds.width - 8
        let per = max(Int(usable / 44), 6); return CGSize(width: floor(usable / CGFloat(per)), height: 42)
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        toneStrip.isHidden = true
        onInsert?(sections[ip.section].items[ip.item].emoji)
    }
    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began, let ip = collection.indexPathForItem(at: g.location(in: collection)),
              let cell = collection.cellForItem(at: ip) else { return }
        let e = sections[ip.section].items[ip.item]
        let tones = EmojiIndex.toneVariants(of: e.emoji)
        guard !tones.isEmpty else { return }
        toneStrip.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for t in [e.emoji] + tones {
            let b = UIButton(type: .system); b.setTitle(t, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 30)
            b.addAction(UIAction { [weak self] _ in self?.toneStrip.isHidden = true; self?.onInsert?(t) }, for: .touchUpInside)
            toneStrip.addArrangedSubview(b)
        }
        let w = min(CGFloat(tones.count + 1) * 44, bounds.width - 8)
        let f = cell.convert(cell.bounds, to: self)
        toneStrip.frame = CGRect(x: min(max(f.midX - w / 2, 4), bounds.width - w - 4), y: max(f.minY - 50, 0), width: w, height: 46)
        toneStrip.isHidden = false
    }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        if !toneStrip.isHidden, v?.isDescendant(of: toneStrip) != true, event?.type == .touches { toneStrip.isHidden = true }
        return v
    }
}
private final class EmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) { super.init(frame: frame); label.font = .systemFont(ofSize: 30); label.textAlignment = .center; contentView.addSubview(label) }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); label.frame = contentView.bounds }
}
private final class EmojiHeader: UICollectionReusableView {
    let label = UILabel()
    override init(frame: CGRect) { super.init(frame: frame); label.font = .systemFont(ofSize: 12, weight: .semibold); label.textColor = .secondaryLabel; addSubview(label) }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); label.frame = bounds.insetBy(dx: 12, dy: 0) }
}

// MARK: - Clipboard history

struct ClipItem: Codable, Equatable { var text: String; var pinned = false; var date = Date() }

final class ClipboardStore {
    private(set) var items: [ClipItem] = []
    private let url: URL
    private var lastChangeCount = -1
    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("clipboard.json")
        items = (try? JSONDecoder().decode([ClipItem].self, from: Data(contentsOf: url))) ?? []
    }
    /// True when the pasteboard changed since we last read it. Reading the count never triggers the paste prompt.
    var hasUnseenChange: Bool { ProStore.cachedPro && UIPasteboard.general.changeCount != lastChangeCount }
    private func save() { try? JSONEncoder().encode(items).write(to: url, options: .atomic) }

    /// Reads the pasteboard when it changed. Needs Full Access. Skips items apps mark as concealed (password managers).
    func capture() {
        guard ProStore.cachedPro else { return }
        let pb = UIPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        guard pb.hasStrings, !pb.types.contains("org.nspasteboard.ConcealedType"), let s = pb.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty, s.count <= 4000 else { return }
        add(s)
    }
    func add(_ s: String) {
        items.removeAll { $0.text == s && !$0.pinned }
        if let i = items.firstIndex(where: { $0.text == s }) { items[i].date = Date() } else { items.insert(ClipItem(text: s), at: 0) }
        let unpinned = items.filter { !$0.pinned }
        if unpinned.count > 30 { let drop = Set(unpinned.suffix(unpinned.count - 30).map { $0.text }); items.removeAll { drop.contains($0.text) && !$0.pinned } }
        save()
    }
    func togglePin(_ i: Int) { items[i].pinned.toggle(); items.sort { ($0.pinned ? 1 : 0, $0.date) > ($1.pinned ? 1 : 0, $1.date) }; save() }
    func remove(_ i: Int) { items.remove(at: i); save() }
    func clearUnpinned() { items.removeAll { !$0.pinned }; save() }
}

final class ClipboardPanel: UIView, UITableViewDataSource, UITableViewDelegate {
    var onInsert: ((String) -> Void)?
    var onClose: (() -> Void)?
    private let store: ClipboardStore
    private let table = UITableView(frame: .zero, style: .plain)
    private let empty = UILabel()

    init(store: ClipboardStore, hasFullAccess: Bool) {
        self.store = store
        super.init(frame: .zero)
        let clear = PanelHeader.textButton("Clear") { [weak self] in self?.store.clearUnpinned(); self?.table.reloadData(); self?.updateEmpty() }
        let header = PanelHeader(title: "Clipboard", actions: [clear], done: { [weak self] in self?.onClose?() })
        for v in [header, table, empty] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        table.dataSource = self; table.delegate = self; table.backgroundColor = .clear; table.separatorStyle = .none
        table.rowHeight = UITableView.automaticDimension; table.estimatedRowHeight = 52
        table.contentInset = UIEdgeInsets(top: 2, left: 0, bottom: 8, right: 0)
        table.register(ClipCell.self, forCellReuseIdentifier: "c")
        empty.numberOfLines = 0; empty.textAlignment = .center; empty.font = .systemFont(ofSize: 15); empty.textColor = .secondaryLabel
        empty.text = hasFullAccess ? "Copy something and it shows up here.\nKeyStone keeps your last 30 copies on this device only."
                                   : "Turn on Full Access for KeyStone in Settings › General › Keyboard › Keyboards to keep a clipboard history."
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor), header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            table.topAnchor.constraint(equalTo: header.bottomAnchor), table.leadingAnchor.constraint(equalTo: leadingAnchor), table.trailingAnchor.constraint(equalTo: trailingAnchor), table.bottomAnchor.constraint(equalTo: bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: centerXAnchor), empty.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 14),
            empty.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32), empty.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -32),
        ])
        updateEmpty()
    }
    required init?(coder: NSCoder) { fatalError() }
    private func updateEmpty() { empty.isHidden = !store.items.isEmpty }

    func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { store.items.count }
    func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = t.dequeueReusableCell(withIdentifier: "c", for: ip) as! ClipCell
        let item = store.items[ip.row]
        c.set(text: item.text, pinned: item.pinned)
        return c
    }
    func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) { t.deselectRow(at: ip, animated: true); onInsert?(store.items[ip.row].text) }
    func tableView(_ t: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        let del = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in self?.store.remove(ip.row); self?.table.reloadData(); self?.updateEmpty(); done(true) }
        let pin = UIContextualAction(style: .normal, title: store.items[ip.row].pinned ? "Unpin" : "Pin") { [weak self] _, _, done in self?.store.togglePin(ip.row); self?.table.reloadData(); done(true) }
        pin.backgroundColor = Theme.accent
        return UISwipeActionsConfiguration(actions: [del, pin])
    }
}

/// One clip as a rounded card.
private final class ClipCell: UITableViewCell {
    private let card = UIView(), label = UILabel(), pin = UIImageView(image: UIImage(systemName: "pin.fill"))
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        card.backgroundColor = UIColor.label.withAlphaComponent(0.08); card.layer.cornerRadius = 10
        label.font = .systemFont(ofSize: 15); label.numberOfLines = 2; label.lineBreakMode = .byTruncatingTail
        pin.tintColor = Theme.accent; pin.contentMode = .scaleAspectFit
        for v in [card, label, pin] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        contentView.addSubview(card); card.addSubview(label); card.addSubview(pin)
        let m = PanelMetrics.inset
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 3), card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -3),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: m), card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -m),
            label.topAnchor.constraint(equalTo: card.topAnchor, constant: 10), label.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12), label.trailingAnchor.constraint(equalTo: pin.leadingAnchor, constant: -8),
            pin.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12), pin.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            pin.widthAnchor.constraint(equalToConstant: 14), pin.heightAnchor.constraint(equalToConstant: 14),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(text: String, pinned: Bool) { label.text = text; pin.isHidden = !pinned; pin.tintColor = Theme.accent }
    override func setHighlighted(_ highlighted: Bool, animated: Bool) { card.alpha = highlighted ? 0.6 : 1 }
}

// MARK: - On-device writing tools

final class AIPanel: UIView {
    var onClose: (() -> Void)?
    var onApply: ((_ result: String) -> Void)?
    private let source: String
    private let sourceLabel = UILabel()
    private let result = UITextView()
    private let status = UILabel()
    private let apply = UIButton(type: .system)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var generated = ""
    private var task: Task<Void, Never>?

    private static let actions: [(String, String)] = [
        ("Proofread", "Fix spelling, grammar and punctuation. Keep the wording and tone. Return only the corrected text."),
        ("Friendly", "Rewrite in a warm, friendly tone. Keep the meaning. Return only the rewritten text."),
        ("Professional", "Rewrite in a clear, professional tone. Keep the meaning. Return only the rewritten text."),
        ("Concise", "Rewrite to be shorter and tighter without losing meaning. Return only the rewritten text."),
    ]

    init(source: String, selected: Bool) {
        self.source = source
        super.init(frame: .zero)
        let header = PanelHeader(title: "Writing Tools", done: { [weak self] in self?.task?.cancel(); self?.onClose?() })
        let chips = UIStackView(); chips.axis = .horizontal; chips.distribution = .fillEqually; chips.spacing = 8
        for (name, prompt) in Self.actions {
            var cfg = UIButton.Configuration.tinted(); cfg.title = name; cfg.cornerStyle = .capsule
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 2, bottom: 8, trailing: 2)
            cfg.baseForegroundColor = Theme.accent; cfg.baseBackgroundColor = Theme.accent
            cfg.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = .systemFont(ofSize: 13, weight: .semibold); return a }
            cfg.titleLineBreakMode = .byTruncatingTail
            let b = UIButton(configuration: cfg)
            b.addAction(UIAction { [weak self] _ in self?.run(prompt) }, for: .touchUpInside)
            chips.addArrangedSubview(b)
        }
        sourceLabel.font = .systemFont(ofSize: 13); sourceLabel.textColor = .secondaryLabel; sourceLabel.numberOfLines = 2
        sourceLabel.text = source.isEmpty ? "Type some text first, or select text, then open Writing Tools."
                                          : (selected ? "Selected: " : "Current paragraph: ") + "“\(source.prefix(140))”"
        result.isEditable = false; result.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        result.layer.cornerRadius = 10; result.font = .systemFont(ofSize: 15); result.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        status.font = .systemFont(ofSize: 12); status.textColor = .secondaryLabel; status.numberOfLines = 2
        var ac = UIButton.Configuration.filled(); ac.title = "Replace"; ac.cornerStyle = .capsule; ac.baseBackgroundColor = Theme.accent; ac.baseForegroundColor = Theme.onAccent
        ac.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 18, bottom: 8, trailing: 18)
        apply.configuration = ac; apply.isEnabled = false
        apply.setContentCompressionResistancePriority(.required, for: .horizontal); apply.setContentHuggingPriority(.required, for: .horizontal)
        apply.addAction(UIAction { [weak self] _ in guard let self, !self.generated.isEmpty else { return }; self.onApply?(self.generated) }, for: .touchUpInside)
        for v in [header, chips, sourceLabel, result, status, apply, spinner] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        let m = PanelMetrics.inset
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor), header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            chips.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 2), chips.leadingAnchor.constraint(equalTo: leadingAnchor, constant: m), chips.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -m),
            sourceLabel.topAnchor.constraint(equalTo: chips.bottomAnchor, constant: 10), sourceLabel.leadingAnchor.constraint(equalTo: chips.leadingAnchor), sourceLabel.trailingAnchor.constraint(equalTo: chips.trailingAnchor),
            result.topAnchor.constraint(equalTo: sourceLabel.bottomAnchor, constant: 8), result.leadingAnchor.constraint(equalTo: chips.leadingAnchor), result.trailingAnchor.constraint(equalTo: chips.trailingAnchor),
            result.bottomAnchor.constraint(equalTo: apply.topAnchor, constant: -10),
            apply.trailingAnchor.constraint(equalTo: chips.trailingAnchor), apply.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            status.leadingAnchor.constraint(equalTo: chips.leadingAnchor), status.centerYAnchor.constraint(equalTo: apply.centerYAnchor), status.trailingAnchor.constraint(equalTo: apply.leadingAnchor, constant: -10),
            spinner.centerXAnchor.constraint(equalTo: result.centerXAnchor), spinner.centerYAnchor.constraint(equalTo: result.centerYAnchor),
        ])
        status.text = Self.availabilityNote()
    }
    required init?(coder: NSCoder) { fatalError() }

    static func availabilityNote() -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return "On-device. Nothing leaves your phone."
            case .unavailable(let reason): return "Apple Intelligence isn’t available (\(reason))."
            }
        }
        #endif
        return "Needs iOS 26 or later with Apple Intelligence."
    }

    private func run(_ instructions: String) {
        guard !source.isEmpty else { return }
        task?.cancel(); generated = ""; result.text = ""; apply.isEnabled = false; spinner.startAnimating(); status.text = "Working…"
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let text = try await Self.generate(instructions: instructions, text: self.source)
                guard !Task.isCancelled else { return }
                self.generated = text; self.result.text = text; self.apply.isEnabled = !text.isEmpty
                self.status.text = "On-device. Nothing leaves your phone."
            } catch {
                self.status.text = "Couldn’t generate: \(error.localizedDescription)"
            }
            self.spinner.stopAnimating()
        }
    }

    private static func generate(instructions: String, text: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: instructions)
            let r = try await session.respond(to: text)
            return r.content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #endif
        throw NSError(domain: "KeyStone", code: 1, userInfo: [NSLocalizedDescriptionKey: "Apple Intelligence isn’t available on this device."])
    }
}

// MARK: - Controller glue

extension KeyboardViewController {
    func showEmojiPanel() {
        guard let emojiIndex else { return }
        let p = EmojiPanel(index: emojiIndex, recents: Settings.shared.recentEmoji)
        p.onClose = { [weak self] in self?.dismissPanel() }
        p.onSearch = { [weak self] in self?.dismissPanel(); self?.showEmojiSearch() }
        p.onDelete = { [weak self] in self?.gridDelete() }
        p.onInsert = { [weak self] e in self?.gridTick(); self?.insertFromPanel(e); self?.remember(emoji: e) }
        present(p, minHeight: panelMinHeight)
    }
    func showEmojiSearch() {
        guard let emojiIndex else { return }
        let p = EmojiSearchPanel(index: emojiIndex, recents: Settings.shared.recentEmoji)
        p.onClose = { [weak self] in self?.dismissTopPanel(); self?.showEmojiPanel() }
        p.onInsert = { [weak self] e in self?.gridTick(); self?.insertFromPanel(e); self?.remember(emoji: e) }
        p.onLayoutRequest = { [weak self, weak p] expanded in self?.setTopPanelExpanded(expanded); p?.setExpanded(expanded) }
        sink = p
        presentTop(p)
    }
    func showClipboardPanel() {
        guard ProStore.cachedPro else { showProPanel(for: "Clipboard history"); return }
        if hasFullAccess { clipboard.capture() }
        bar.setClipboardBadge(false)
        let p = ClipboardPanel(store: clipboard, hasFullAccess: hasFullAccess)
        p.onClose = { [weak self] in self?.dismissPanel() }
        p.onInsert = { [weak self] t in self?.gridTick(); self?.insertFromPanel(t) }
        present(p, minHeight: panelMinHeight)
    }
    func showAIPanel() {
        let (text, selected) = aiSource()
        let p = AIPanel(source: text, selected: selected)
        p.onClose = { [weak self] in self?.dismissPanel() }
        p.onApply = { [weak self] result in self?.replaceAISource(with: result, selected: selected); self?.dismissPanel() }
        present(p, minHeight: panelMinHeight)
    }
    func showGifPanel() {
        let p = GifPanel(client: KlipyClient(), hasFullAccess: hasFullAccess, accepted: Settings.shared.klipyAccepted)
        p.onClose = { [weak self] in self?.dismissTopPanel() }
        p.onAccept = { Settings.shared.klipyAccepted = true }
        p.onInsertLink = { [weak self] url in self?.insertFromPanel(url.absoluteString) }
        p.onLayoutRequest = { [weak self, weak p] expanded in self?.setTopPanelExpanded(expanded); p?.setExpanded(expanded) }
        sink = p
        presentTop(p)
        setTopPanelExpanded(true); p.setExpanded(true)       // opens as a browsable grid; tap the search field to bring the keys back
    }
}

// MARK: - Emoji search (typed with the keyboard below)

final class EmojiSearchPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, TextSink {
    var onClose: (() -> Void)?
    var onInsert: ((String) -> Void)?
    /// Asks the keyboard to hide (true) or show (false) its keys under the panel.
    var onLayoutRequest: ((Bool) -> Void)?
    private(set) var expanded = false
    private var idleTask: Task<Void, Never>?
    private let index: EmojiIndex
    private let recents: [String]
    private let field = SearchField(placeholder: "Search emoji")
    private let collection: UICollectionView
    private let emptyLabel = UILabel()
    private var results: [EmojiEntry] = []
    private var query = ""

    init(index: EmojiIndex, recents: [String]) {
        self.index = index; self.recents = recents
        let layout = UICollectionViewFlowLayout(); layout.scrollDirection = .horizontal; layout.minimumLineSpacing = 2
        layout.sectionInset = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        let row = searchRow(field: field) { [weak self] in self?.onClose?() }
        field.onClear = { [weak self] in self?.query = ""; self?.refresh() }
        let tap = UITapGestureRecognizer(target: self, action: #selector(fieldTapped)); tap.cancelsTouchesInView = false
        field.addGestureRecognizer(tap)
        for v in [row, collection, emptyLabel] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        collection.dataSource = self; collection.delegate = self; collection.backgroundColor = .clear; collection.showsHorizontalScrollIndicator = false
        collection.register(SearchEmojiCell.self, forCellWithReuseIdentifier: "s")
        emptyLabel.text = "No emoji found"; emptyLabel.font = .systemFont(ofSize: 15); emptyLabel.textColor = .secondaryLabel; emptyLabel.textAlignment = .center
        let m = PanelMetrics.inset
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: 10), row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: m),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -m), row.heightAnchor.constraint(equalToConstant: PanelMetrics.field),
            collection.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 10), collection.leadingAnchor.constraint(equalTo: leadingAnchor),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor), collection.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            emptyLabel.centerXAnchor.constraint(equalTo: collection.centerXAnchor), emptyLabel.centerYAnchor.constraint(equalTo: collection.centerYAnchor),
        ])
        refresh()
    }
    required init?(coder: NSCoder) { fatalError() }

    func sinkType(_ s: String) { query += s; refresh(); scheduleExpand() }
    func sinkDelete() { if !query.isEmpty { query.removeLast(); refresh(); scheduleExpand() } }
    func sinkSubmit() { onLayoutRequest?(true) }
    @objc private func fieldTapped() { if expanded { onLayoutRequest?(false) } }
    /// When typing stops, the keys step aside and the results get the room.
    private func scheduleExpand() {
        idleTask?.cancel()
        idleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard let self, !Task.isCancelled, !self.query.isEmpty else { return }
            self.onLayoutRequest?(true)
        }
    }
    func setExpanded(_ on: Bool) {
        guard on != expanded else { return }
        expanded = on
        let l = UICollectionViewFlowLayout(); l.scrollDirection = on ? .vertical : .horizontal
        l.minimumLineSpacing = on ? 6 : 2; l.minimumInteritemSpacing = 2
        l.sectionInset = UIEdgeInsets(top: 0, left: 8, bottom: on ? 8 : 0, right: 8)
        collection.setCollectionViewLayout(l, animated: false); collection.reloadData(); collection.setContentOffset(.zero, animated: false)
    }

    private func refresh() {
        let q = query.trimmingCharacters(in: .whitespaces)
        field.text = query
        if q.isEmpty {
            let byEmoji = Dictionary(uniqueKeysWithValues: index.entries.map { ($0.emoji, $0) })
            let r = recents.compactMap { byEmoji[$0] }
            results = r.isEmpty ? Array(index.entries(in: "Smileys & Emotion").prefix(40)) : r
        } else { results = index.search(prefix: q, limit: 60) }
        emptyLabel.isHidden = !results.isEmpty
        collection.reloadData(); collection.setContentOffset(.zero, animated: false)
    }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { results.count }
    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        expanded ? CGSize(width: floor((cv.bounds.width - 16) / 7), height: 48) : CGSize(width: 52, height: min(max(cv.bounds.height, 44), 56))
    }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "s", for: ip) as! SearchEmojiCell
        c.label.text = results[ip.item].emoji; return c
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { onInsert?(results[ip.item].emoji) }
}
private final class SearchEmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) { super.init(frame: frame); label.font = .systemFont(ofSize: 38); label.textAlignment = .center; contentView.addSubview(label) }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() { super.layoutSubviews(); label.frame = contentView.bounds }
}
