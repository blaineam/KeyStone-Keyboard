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

/// Looks a clipboard string up in the keyboard's Localizable.xcstrings (English plus the eight other store languages).
/// The English text is the key, so a missing translation falls back to English.
func clipText(_ key: String.LocalizationValue) -> String {
    String(localized: key, bundle: KeyboardViewController.resourceBundle)
}

struct ClipItem: Codable, Equatable { var text: String; var pinned = false; var date = Date() }

enum ClipEditResult: Equatable { case saved, unchanged, empty, tooLong, missing }

final class ClipboardStore {
    static let maxLength = 4000
    private(set) var items: [ClipItem] = []
    /// Pinned entries. The rest are in `recentURL`, which stays out of device backups.
    private let url: URL
    private let recentURL: URL
    private var lastChangeCount = -1
    /// Pass a file URL in tests; the keyboard keeps its history in its own Application Support folder.
    init(fileURL: URL? = nil) {
        if let fileURL { url = fileURL } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            url = dir.appendingPathComponent("clipboard.json")
        }
        recentURL = url.deletingLastPathComponent().appendingPathComponent("clipboard-recent.json")
        // Files written before this version decode unchanged: the item format is the same and the pinned order is the array order.
        // They hold recent entries too, which move to their own file here.
        // A copy saved before copies had a time limit gets a full week from now, so nothing goes on the day of the update.
        let first = Self.read(url).map { $0.pinned ? $0 : ClipItem(text: $0.text) }, recent = Self.read(recentURL)
        items = first + recent.filter { r in !first.contains { $0.text == r.text } }
        groupPinnedFirst()
        if !dropExpired(), first.contains(where: { !$0.pinned }) { save() }
    }
    private static func read(_ url: URL) -> [ClipItem] { (try? JSONDecoder().decode([ClipItem].self, from: Data(contentsOf: url))) ?? [] }
    /// Removes recent entries past their time. True when something went (and the files were written).
    @discardableResult
    func dropExpired(now: Date = Date()) -> Bool {
        let kept = items.filter { !ClipRules.expired(date: $0.date, pinned: $0.pinned, now: now) }
        guard kept.count != items.count else { return false }
        items = kept
        save()
        return true
    }
    /// True when the pasteboard changed since we last read it. Reading the count never triggers the paste prompt.
    var hasUnseenChange: Bool { ProStore.cachedPro && UIPasteboard.general.changeCount != lastChangeCount }
    private func save() {
        // Recent entries first: if this stops halfway, an entry is in both files and is read once, never in neither.
        try? JSONEncoder().encode(items.filter { !$0.pinned }).write(to: recentURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var recent = recentURL, values = URLResourceValues()
        values.isExcludedFromBackup = true          // set again each time: an atomic write makes a new file
        try? recent.setResourceValues(values)
        try? JSONEncoder().encode(items.filter(\.pinned)).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Pinned entries always come first, each group keeping its relative order.
    private func groupPinnedFirst() { items = items.filter { $0.pinned } + items.filter { !$0.pinned } }
    /// Number of pinned entries; they occupy rows 0..<pinnedCount.
    var pinnedCount: Int { items.prefix { $0.pinned }.count }

    /// Reads the pasteboard when it changed. Needs Full Access. Skips items apps mark as concealed (password managers) and
    /// anything that looks like a password or a sign-in code.
    func capture() {
        guard ProStore.cachedPro else { return }
        dropExpired()
        let pb = UIPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        guard pb.hasStrings, !pb.types.contains("org.nspasteboard.ConcealedType"), let s = pb.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty, s.count <= Self.maxLength, !ClipRules.looksSecret(s) else { return }
        add(s)
    }
    func add(_ s: String) {
        items.removeAll { $0.text == s && !$0.pinned }
        if let i = items.firstIndex(where: { $0.text == s }) { items[i].date = Date() } else {
            // New copies go to the top of the unpinned entries, below the pinned ones, so the pinned order never moves.
            items.insert(ClipItem(text: s), at: pinnedCount)
        }
        let unpinned = items.filter { !$0.pinned }
        if unpinned.count > 30 { let drop = Set(unpinned.suffix(unpinned.count - 30).map { $0.text }); items.removeAll { drop.contains($0.text) && !$0.pinned } }
        save()
    }
    /// Pinning puts the entry at the top of the pinned ones; unpinning puts it at the top of the recent ones.
    /// The other pinned entries keep the order the user gave them.
    func togglePin(_ i: Int) {
        guard items.indices.contains(i) else { return }
        var item = items.remove(at: i)
        item.pinned.toggle()
        if !item.pinned { item.date = Date() }       // its week starts now, however long it was pinned
        items.insert(item, at: item.pinned ? 0 : pinnedCount)
        save()
    }
    func remove(_ i: Int) { guard items.indices.contains(i) else { return }; items.remove(at: i); save() }
    func clearUnpinned() { items.removeAll { !$0.pinned }; save() }

    /// Moves an entry to another row and saves the new order. A pinned entry stays among the pinned ones, as far down as the last
    /// of them. A recent one moves anywhere: at a row that belongs to the pinned entries it becomes pinned there.
    @discardableResult
    func move(from source: Int, to destination: Int) -> Bool {
        guard items.indices.contains(source), items.indices.contains(destination) else { return false }
        if items[source].pinned { return movePinned(from: source, to: min(destination, pinnedCount - 1)) }
        guard source != destination else { return true }
        var item = items.remove(at: source)
        item.pinned = destination < pinnedCount
        items.insert(item, at: destination)
        save()
        return true
    }

    /// Moves a pinned entry from one pinned row to another (both indexes within 0..<pinnedCount) and saves the new order.
    @discardableResult
    func movePinned(from source: Int, to destination: Int) -> Bool {
        let n = pinnedCount
        guard source >= 0, source < n, destination >= 0, destination < n else { return false }
        guard source != destination else { return true }
        let item = items.remove(at: source)
        items.insert(item, at: destination)
        save()
        return true
    }

    /// Replaces the text of an entry in place. Its pinned state, its place in the pinned order and its row stay as they are.
    /// Another entry with the same text is merged into this one; if that other entry was pinned, this one stays pinned
    /// (at the pinned duplicate's place when this one was not pinned).
    @discardableResult
    func update(_ i: Int, text: String) -> ClipEditResult {
        guard items.indices.contains(i) else { return .missing }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .empty }
        if t.count > Self.maxLength { return .tooLong }
        if t == items[i].text { return .unchanged }
        let wasPinned = items[i].pinned
        var edited = items[i]
        edited.text = t
        edited.date = Date()
        let duplicates = items.indices.filter { $0 != i && items[$0].text == t }
        let pinnedDup = duplicates.first { items[$0].pinned }
        // Where the pinned duplicate sits among the pinned entries, not counting the edited one.
        let pinnedSlot = pinnedDup.map { d in items[..<d].filter { $0.pinned }.count - (wasPinned && i < d ? 1 : 0) }
        if pinnedDup != nil { edited.pinned = true }
        var index = i
        for d in duplicates.reversed() { items.remove(at: d); if d < index { index -= 1 } }
        items.remove(at: index)
        if !wasPinned, edited.pinned, let slot = pinnedSlot {
            items.insert(edited, at: min(slot, pinnedCount))
        } else {
            items.insert(edited, at: index)
        }
        groupPinnedFirst()
        save()
        return .saved
    }
}

final class ClipboardPanel: UIView, UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate {
    var onInsert: ((String) -> Void)?
    var onClose: (() -> Void)?
    /// Asks the keyboard to open the editor for the entry at this index.
    var onEdit: ((Int) -> Void)?
    /// Called when an entry is picked up and each time it passes another one.
    var onDragTick: (() -> Void)?
    private let store: ClipboardStore
    /// What the list shows. Follows the finger while an entry is being dragged; the store hears about it when the finger lifts.
    private(set) var rows: [ClipItem] = []
    let table = UITableView(frame: .zero, style: .plain)
    private let empty = UILabel()
    private let hint = UILabel()

    init(store: ClipboardStore, hasFullAccess: Bool) {
        self.store = store
        super.init(frame: .zero)
        let clear = PanelHeader.textButton(clipText("Clear")) { [weak self] in self?.cancelDrag(); self?.store.clearUnpinned(); self?.reload() }
        let header = PanelHeader(title: clipText("Clipboard"), actions: [clear], done: { [weak self] in self?.onClose?() })
        for v in [header, table, empty] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        table.dataSource = self; table.delegate = self; table.backgroundColor = .clear; table.separatorStyle = .none
        table.rowHeight = UITableView.automaticDimension; table.estimatedRowHeight = 52
        table.contentInset = UIEdgeInsets(top: 2, left: 0, bottom: 8, right: 0)
        table.register(ClipCell.self, forCellReuseIdentifier: "c")
        // UITableView's own drag and drop does not work inside a keyboard extension: it asks for the item, the session never begins and
        // the touch goes on to scroll the list. The same table in an app window drags fine (seen on iOS 26.5).
        // These two gestures do the moving instead. Holding an entry picks it up; its handle picks it up as soon as it moves.
        hold.minimumPressDuration = 0.35; hold.delegate = self
        hold.addTarget(self, action: #selector(dragged(_:))); table.addGestureRecognizer(hold)
        pull.maximumNumberOfTouches = 1; pull.delegate = self
        pull.addTarget(self, action: #selector(dragged(_:))); table.addGestureRecognizer(pull)
        table.panGestureRecognizer.require(toFail: pull)
        hint.numberOfLines = 0; hint.font = .systemFont(ofSize: 12); hint.textColor = .secondaryLabel; hint.textAlignment = .center
        empty.numberOfLines = 0; empty.textAlignment = .center; empty.font = .systemFont(ofSize: 15); empty.textColor = .secondaryLabel
        let kept = clipText("KeyStone keeps your last 30 copies on this device only.")
        let swipe = clipText("Swipe left on individual entries to pin, edit, or delete them.")
        empty.text = hasFullAccess ? clipText("Copy something and it shows up here.") + "\n" + kept + "\n" + swipe
                                   : "Turn on Full Access for KeyStone in Settings › General › Keyboard › Keyboards to keep a clipboard history."
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor), header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            table.topAnchor.constraint(equalTo: header.bottomAnchor), table.leadingAnchor.constraint(equalTo: leadingAnchor), table.trailingAnchor.constraint(equalTo: trailingAnchor), table.bottomAnchor.constraint(equalTo: bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: centerXAnchor), empty.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 14),
            empty.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 32), empty.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -32),
        ])
        reload()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func reload() {
        rows = store.items
        table.reloadData()
        empty.isHidden = !rows.isEmpty
        updateHint()
    }
    /// Where the entry in this row sits in the store, which may have taken in a new copy since the list was drawn.
    private func storeIndex(_ row: Int) -> Int? {
        guard rows.indices.contains(row) else { return nil }
        return store.items.firstIndex { $0.text == rows[row].text && $0.pinned == rows[row].pinned }
    }
    /// A quiet note above the entries: how long copies are kept, and how to manage them.
    private func updateHint() {
        guard !rows.isEmpty else { table.tableHeaderView = nil; return }
        var lines = [clipText("KeyStone keeps your last 30 copies on this device only."),
                     clipText("Swipe left on individual entries to pin, edit, or delete them.")]
        if rows.count > 1 { lines.append(clipText("Drag an entry by its handle to change the order.")) }
        hint.text = lines.joined(separator: "\n")
        let width = table.bounds.width > 0 ? table.bounds.width : bounds.width
        let size = hint.sizeThatFits(CGSize(width: max(width - 48, 100), height: .greatestFiniteMagnitude))
        let container = UIView(frame: CGRect(x: 0, y: 0, width: width, height: ceil(size.height) + 12))
        hint.frame = container.bounds.insetBy(dx: 24, dy: 6)
        hint.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(hint)
        table.tableHeaderView = container
    }
    private var lastHintWidth: CGFloat = 0
    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != lastHintWidth { lastHintWidth = bounds.width; cancelDrag(); updateHint() }
    }

    func tableView(_ t: UITableView, numberOfRowsInSection s: Int) -> Int { rows.count }
    func tableView(_ t: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let c = t.dequeueReusableCell(withIdentifier: "c", for: ip) as! ClipCell
        let item = rows[ip.row]
        c.card.set(text: item.text, pinned: item.pinned, movable: rows.count > 1)
        c.isLifted = lift?.row == ip.row
        c.accessibilityCustomActions = moveActions(for: item)
        return c
    }
    func tableView(_ t: UITableView, didSelectRowAt ip: IndexPath) {
        t.deselectRow(at: ip, animated: true)
        guard lift == nil, rows.indices.contains(ip.row) else { return }
        onInsert?(rows[ip.row].text)
    }
    func tableView(_ t: UITableView, trailingSwipeActionsConfigurationForRowAt ip: IndexPath) -> UISwipeActionsConfiguration? {
        guard lift == nil, rows.indices.contains(ip.row) else { return nil }
        func act(_ change: @escaping (ClipboardPanel, Int) -> Void) -> UIContextualAction.Handler {
            { [weak self] _, _, done in if let self, let i = self.storeIndex(ip.row) { change(self, i) }; self?.reload(); done(true) }
        }
        let del = UIContextualAction(style: .destructive, title: clipText("Delete"), handler: act { $0.store.remove($1) })
        let edit = UIContextualAction(style: .normal, title: clipText("Edit")) { [weak self] _, _, done in done(true); if let self, let i = self.storeIndex(ip.row) { self.onEdit?(i) } }
        edit.backgroundColor = .systemGray
        let pinned = rows[ip.row].pinned
        let pin = UIContextualAction(style: .normal, title: pinned ? clipText("Unpin") : clipText("Pin"), handler: act { $0.store.togglePin($1) })
        pin.backgroundColor = Theme.accent
        del.image = UIImage(systemName: "trash"); edit.image = UIImage(systemName: "pencil")
        pin.image = UIImage(systemName: pinned ? "pin.slash" : "pin")
        return UISwipeActionsConfiguration(actions: [del, edit, pin])
    }

    // MARK: Changing the order

    /// An entry in the air: the row it came from, the row it would land in, and the copy of it that follows the finger.
    private struct Lift {
        let item: ClipItem, source: Int
        var row: Int
        let view: LiftedClip
        /// How far below the copy's top edge the finger is, and where the finger was when it picked the entry up.
        let grab: CGFloat, start: CGFloat
        var finger: CGFloat
    }
    private var lift: Lift?
    var isDragging: Bool { lift != nil }
    private let hold = UILongPressGestureRecognizer(), pull = UIPanGestureRecognizer()
    private var landed = CGPoint.zero
    private var edgeScroll: CADisplayLink?
    /// Where the list is scrolled to during a drag. Only the edge scrolling changes it: left to itself, UITableView scrolls to keep
    /// its first visible row in place when that row moves, and the list jumps under the finger.
    private var heldOffset: CGFloat = 0
    func scrollViewDidScroll(_ s: UIScrollView) { if lift != nil, abs(table.contentOffset.y - heldOffset) > 0.5 { table.contentOffset.y = heldOffset } }
    private var offsetLimits: ClosedRange<CGFloat> {
        let inset = table.adjustedContentInset, lowest = -inset.top
        return lowest...max(lowest, table.contentSize.height + inset.bottom - table.bounds.height)
    }
    /// The width at the end of a row that belongs to its handle.
    static let handleWidth: CGFloat = 52

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard lift == nil, rows.count > 1 else { return false }
        let p = touch.location(in: table)
        guard table.indexPathForRow(at: p) != nil else { return false }
        guard g === pull else { return true }
        landed = touch.location(in: self)
        return p.x > table.bounds.width - Self.handleWidth
    }
    /// Sideways from the handle is a swipe on the row, not a move.
    override func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard g === pull else { return true }
        let v = pull.velocity(in: table)
        return abs(v.y) >= abs(v.x)
    }
    @objc private func dragged(_ g: UIGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            // The pull is recognized a few points into the movement; pick up what was under the finger when it landed.
            if beginDrag(at: g === pull ? landed : p) { moveDrag(to: p.y) } else { g.isEnabled = false; g.isEnabled = true }
        case .changed: moveDrag(to: p.y)
        case .ended: endDrag()
        case .cancelled, .failed: cancelDrag()
        default: break
        }
    }

    /// Picks up the entry under a point in this view.
    @discardableResult
    func beginDrag(at p: CGPoint) -> Bool {
        guard lift == nil, rows.count > 1 else { return false }
        // Stops the list where it is, or at its end if it was stretched past it.
        heldOffset = min(max(table.contentOffset.y, offsetLimits.lowerBound), offsetLimits.upperBound)
        table.setContentOffset(CGPoint(x: 0, y: heldOffset), animated: false)
        guard let ip = table.indexPathForRow(at: convert(p, to: table)), rows.indices.contains(ip.row),
              let cell = table.cellForRow(at: ip) as? ClipCell else { return false }
        table.setEditing(false, animated: false)            // closes a row whose swipe actions are open
        let frame = convert(table.rectForRow(at: ip), from: table), item = rows[ip.row]
        let copy = LiftedClip(frame: frame)
        copy.card.set(text: item.text, pinned: item.pinned, movable: true)
        insertSubview(copy, aboveSubview: table)
        cell.isLifted = true
        lift = Lift(item: item, source: ip.row, row: ip.row, view: copy, grab: p.y - frame.minY, start: p.y, finger: p.y)
        copy.raise()
        onDragTick?()
        let link = CADisplayLink(target: self, selector: #selector(scrollAtEdge(_:)))
        link.add(to: .main, forMode: .common); edgeScroll = link
        return true
    }
    /// The finger is at this height in this view.
    func moveDrag(to y: CGFloat) {
        guard lift != nil else { return }
        lift!.finger = y
        followFinger()
    }
    /// Drops the entry where the gap is and saves the order.
    func endDrag() {
        guard let l = lift else { return }
        stopEdgeScroll()
        // Nothing should have changed underneath; if it did, show what is there instead of moving the wrong entry.
        if store.items.indices.contains(l.source), store.items[l.source] == l.item { store.move(from: l.source, to: l.row) }
        settle(l)
    }
    /// Puts the entry back where it came from.
    func cancelDrag() {
        guard let l = lift else { return }
        stopEdgeScroll()
        l.view.removeFromSuperview(); lift = nil
        reload()
    }
    override func willMove(toWindow w: UIWindow?) { super.willMove(toWindow: w); if w == nil { cancelDrag() } }

    private func stopEdgeScroll() { edgeScroll?.invalidate(); edgeScroll = nil }
    private func settle(_ l: Lift) {
        let landing = convert(table.rectForRow(at: IndexPath(row: l.row, section: 0)), from: table)
        let asShown = rows == store.items
        lift = nil
        isUserInteractionEnabled = false
        UIView.animate(withDuration: 0.18, delay: 0, options: .curveEaseOut) { l.view.lower(); l.view.frame = landing } completion: { [weak self] _ in
            l.view.removeFromSuperview()
            guard let self else { return }
            self.isUserInteractionEnabled = true
            // Redrawn in place, so the list stays where it is scrolled to.
            if asShown { self.table.reconfigureRows(at: self.table.indexPathsForVisibleRows ?? []) } else { self.reload() }
        }
    }
    private func followFinger() {
        guard let l = lift else { return }
        let h = l.view.frame.height
        let top = min(max(l.finger - l.grab, table.frame.minY - h * 0.25), table.frame.maxY - h * 0.75)
        l.view.center = CGPoint(x: bounds.midX, y: top + h / 2)
        // The copy takes a neighbour's place once it covers more than half of it. Measured this way a tall neighbour and a short
        // copy cannot keep swapping back and forth.
        let mid = convert(l.view.center, to: table).y, half = h / 2
        let last = l.item.pinned ? rows.filter(\.pinned).count - 1 : rows.count - 1
        var row = l.row
        while row < last, mid + half > table.rectForRow(at: IndexPath(row: row + 1, section: 0)).midY { shift(from: row, to: row + 1); row += 1 }
        while row > 0, mid - half < table.rectForRow(at: IndexPath(row: row - 1, section: 0)).midY { shift(from: row, to: row - 1); row -= 1 }
        guard row != l.row else { return }
        // Shows the pin while a recent entry hovers among the pinned ones, because dropping it there pins it.
        let pins = l.item.pinned || row < rows.filter(\.pinned).count - (rows[row].pinned ? 1 : 0)
        if rows[row].pinned != pins {
            rows[row].pinned = pins
            l.view.card.set(text: l.item.text, pinned: pins, movable: true)
        }
        onDragTick?()
    }
    /// Moves the gap by one row.
    private func shift(from a: Int, to b: Int) {
        lift?.row = b
        let item = rows.remove(at: a); rows.insert(item, at: b)
        table.performBatchUpdates { table.moveRow(at: IndexPath(row: a, section: 0), to: IndexPath(row: b, section: 0)) }
        table.contentOffset.y = heldOffset
    }
    /// Scrolls the list while the finger rests near its top or bottom, faster the closer it is.
    @objc private func scrollAtEdge(_ link: CADisplayLink) {
        guard let l = lift else { return }
        // Narrow, because only a few entries show at once and a drop on the last of them must not set the list moving.
        let zone: CGFloat = 24, up = table.frame.minY + zone - l.finger, down = l.finger - (table.frame.maxY - zone)
        var speed: CGFloat = 0                              // points per second
        // Only towards where the finger went, so picking up the first or last row on screen does not scroll by itself.
        if up > 0, l.finger < l.start - 8 { speed = -min(up / zone, 1) * 420 } else if down > 0, l.finger > l.start + 8 { speed = min(down / zone, 1) * 420 }
        guard speed != 0 else { return }
        let limits = offsetLimits
        let y = min(max(heldOffset + speed * CGFloat(link.targetTimestamp - link.timestamp), limits.lowerBound), limits.upperBound)
        guard y != heldOffset else { return }
        heldOffset = y; table.contentOffset.y = y
        followFinger()
    }

    /// VoiceOver moves an entry with actions, one row at a time.
    private func moveActions(for item: ClipItem) -> [UIAccessibilityCustomAction] {
        [("Move Up", -1), ("Move Down", 1)].compactMap { name, step in
            guard let row = rows.firstIndex(of: item), rows.indices.contains(row + step) else { return nil }
            if step > 0, item.pinned, !rows[row + step].pinned { return nil }
            return UIAccessibilityCustomAction(name: clipText(String.LocalizationValue(name))) { [weak self] _ in self?.step(item, by: step) ?? false }
        }
    }
    private func step(_ item: ClipItem, by step: Int) -> Bool {
        guard lift == nil, let i = store.items.firstIndex(of: item), store.move(from: i, to: i + step) else { return false }
        reload(); table.layoutIfNeeded()
        let ip = IndexPath(row: i + step, section: 0)
        table.scrollToRow(at: ip, at: .none, animated: false)
        UIAccessibility.post(notification: .layoutChanged, argument: table.cellForRow(at: ip))
        return true
    }
}

/// One clip as a rounded card: its text, a pin when it is pinned, and the handle that drags it.
final class ClipCard: UIView {
    private let label = UILabel(), pin = UIImageView(image: UIImage(systemName: "pin.fill")), handle = UIImageView(image: UIImage(systemName: "line.3.horizontal"))
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.label.withAlphaComponent(0.08); layer.cornerRadius = 10
        label.font = .systemFont(ofSize: 15); label.numberOfLines = 2; label.lineBreakMode = .byTruncatingTail
        pin.tintColor = Theme.accent; pin.contentMode = .scaleAspectFit
        handle.tintColor = .secondaryLabel; handle.contentMode = .scaleAspectFit
        for v in [label, pin, handle] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 10), label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12), label.trailingAnchor.constraint(equalTo: pin.leadingAnchor, constant: -8),
            pin.trailingAnchor.constraint(equalTo: handle.leadingAnchor, constant: -10), pin.centerYAnchor.constraint(equalTo: centerYAnchor),
            pin.widthAnchor.constraint(equalToConstant: 14), pin.heightAnchor.constraint(equalToConstant: 14),
            handle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12), handle.centerYAnchor.constraint(equalTo: centerYAnchor),
            handle.widthAnchor.constraint(equalToConstant: 18), handle.heightAnchor.constraint(equalToConstant: 18),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func set(text: String, pinned: Bool, movable: Bool) { label.text = text; pin.isHidden = !pinned; pin.tintColor = Theme.accent; handle.isHidden = !movable }
}

private final class ClipCell: UITableViewCell {
    let card = ClipCard()
    /// The row stays as a gap while a copy of it follows the finger.
    var isLifted = false { didSet { contentView.alpha = isLifted ? 0 : 1 } }
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear; selectionStyle = .none
        card.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(card)
        NSLayoutConstraint.activate(card.edges(in: contentView))
    }
    required init?(coder: NSCoder) { fatalError() }
    override func setHighlighted(_ highlighted: Bool, animated: Bool) { card.alpha = highlighted ? 0.6 : 1 }
}

private extension ClipCard {
    /// The card's place inside a row.
    func edges(in v: UIView) -> [NSLayoutConstraint] {
        let m = PanelMetrics.inset
        return [topAnchor.constraint(equalTo: v.topAnchor, constant: 3), bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -3),
                leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: m), trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -m)]
    }
}

/// The copy of an entry that follows the finger: the same card on an opaque backing with a shadow.
private final class LiftedClip: UIView {
    let card = ClipCard()
    private let backing = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false; accessibilityElementsHidden = true
        backing.clipsToBounds = true; backing.layer.cornerRadius = 10
        for v in [backing, card] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        NSLayoutConstraint.activate(card.edges(in: self) + [
            backing.topAnchor.constraint(equalTo: card.topAnchor), backing.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            backing.leadingAnchor.constraint(equalTo: card.leadingAnchor), backing.trailingAnchor.constraint(equalTo: card.trailingAnchor),
        ])
        layer.shadowColor = UIColor.black.cgColor; layer.shadowRadius = 8; layer.shadowOffset = CGSize(width: 0, height: 3)
    }
    required init?(coder: NSCoder) { fatalError() }
    func raise() {
        UIView.animate(withDuration: 0.15) {
            self.layer.shadowOpacity = 0.3
            if !UIAccessibility.isReduceMotionEnabled { self.card.transform = CGAffineTransform(scaleX: 1.02, y: 1.02); self.backing.transform = self.card.transform }
        }
    }
    func lower() { layer.shadowOpacity = 0; card.transform = .identity; backing.transform = .identity }
}

/// Edits one clipboard entry. A keyboard extension cannot host a real text view, so the keyboard's own keys type
/// into this panel (see TextSink). The caret sits at the end to begin with; tap the text to move it, or slide
/// along the space bar. Sits above the keys like emoji search.
final class ClipEditorPanel: UIView, TextSink {
    var onCancel: (() -> Void)?
    /// Called with the new text. Anything but saved or unchanged keeps the editor open (the panel shows why).
    var onSave: ((String) -> ClipEditResult)?
    var preservesCase: Bool { true }
    private var chars: [Character]
    private var caret: Int
    private let textView = UITextView()
    private let message = UILabel()
    private let caretView = UIView()

    init(text: String) {
        chars = Array(text); caret = chars.count
        super.init(frame: .zero)
        let cancel = PanelHeader.textButton(clipText("Cancel")) { [weak self] in self?.onCancel?() }
        let header = PanelHeader(title: clipText("Edit Clip"), actions: [cancel], doneTitle: clipText("Save"), done: { [weak self] in self?.save() })
        textView.isEditable = false; textView.isSelectable = false; textView.isUserInteractionEnabled = false
        textView.backgroundColor = UIColor.label.withAlphaComponent(0.08); textView.layer.cornerRadius = 10
        textView.font = .systemFont(ofSize: 15)
        textView.textContainerInset = UIEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        message.font = .systemFont(ofSize: 12); message.textColor = .systemRed; message.textAlignment = .center; message.numberOfLines = 0
        caretView.backgroundColor = Theme.accent; caretView.layer.cornerRadius = 1
        textView.addSubview(caretView)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
        for v in [header, textView, message] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        let m = PanelMetrics.inset
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: PanelMetrics.header),
            textView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 4), textView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: m),
            textView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -m),
            message.topAnchor.constraint(equalTo: textView.bottomAnchor, constant: 2), message.leadingAnchor.constraint(equalTo: leadingAnchor, constant: m),
            message.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -m), message.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
        render()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func save() {
        let result = onSave?(String(chars)) ?? .saved
        switch result {
        case .saved, .unchanged: break
        case .empty: message.text = clipText("A clip can't be empty.")
        case .tooLong: message.text = clipText("A clip can be at most 4,000 characters.")
        case .missing: onCancel?()
        }
    }

    var text: String { String(chars) }
    var caretOffset: Int { caret }

    func sinkType(_ s: String) {
        guard chars.count + s.count <= ClipboardStore.maxLength else { message.text = clipText("A clip can be at most 4,000 characters."); return }
        chars.insert(contentsOf: Array(s), at: caret); caret += s.count
        message.text = nil; render()
    }
    func sinkDelete() {
        guard caret > 0 else { return }
        chars.remove(at: caret - 1); caret -= 1
        message.text = nil; render()
    }
    func sinkSubmit() { sinkType("\n") }
    func sinkMoveCaret(by n: Int) {
        caret = min(max(caret + n, 0), chars.count)
        render()
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: textView)
        guard textView.bounds.contains(p) else { return }
        let local = CGPoint(x: p.x - textView.textContainerInset.left, y: p.y - textView.textContainerInset.top)
        let lm = textView.layoutManager
        var fraction: CGFloat = 0
        let glyph = lm.glyphIndex(for: local, in: textView.textContainer, fractionOfDistanceThroughGlyph: &fraction)
        var index = lm.characterIndexForGlyph(at: glyph)
        if fraction > 0.5 { index += 1 }
        // Map the UTF-16 offset to a Character offset.
        let units = Array(String(chars).utf16)
        let clamped = min(index, units.count)
        caret = String(utf16CodeUnits: Array(units.prefix(clamped)), count: clamped).count
        render()
    }

    private func render() {
        textView.text = String(chars)
        textView.layoutIfNeeded()
        let prefix = String(chars.prefix(caret))
        let offset = prefix.utf16.count
        let pos = textView.position(from: textView.beginningOfDocument, offset: offset) ?? textView.endOfDocument
        let rect = textView.caretRect(for: pos)
        caretView.frame = CGRect(x: rect.minX, y: rect.minY, width: 2, height: max(rect.height, 18))
        textView.scrollRectToVisible(rect.insetBy(dx: -4, dy: -4), animated: false)
        caretView.layer.removeAllAnimations()
        let blink = CABasicAnimation(keyPath: "opacity"); blink.fromValue = 1; blink.toValue = 0.05
        blink.duration = 0.55; blink.autoreverses = true; blink.repeatCount = .infinity
        caretView.layer.add(blink, forKey: "blink")
    }
    override func layoutSubviews() { super.layoutSubviews(); render() }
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
        p.onEdit = { [weak self] i in self?.showClipEditor(i) }
        p.onDragTick = { [weak self] in self?.hapticTick() }
        present(p, minHeight: panelMinHeight)
    }
    /// Opens the clip editor above the keys; saving or cancelling goes back to the clipboard.
    func showClipEditor(_ index: Int) {
        guard clipboard.items.indices.contains(index) else { return }
        let p = ClipEditorPanel(text: clipboard.items[index].text)
        let back: () -> Void = { [weak self] in self?.dismissTopPanel(); self?.showClipboardPanel() }
        p.onCancel = back
        p.onSave = { [weak self] text in
            guard let self else { return .missing }
            let result = self.clipboard.update(index, text: text)
            if result == .saved || result == .unchanged { back() }
            return result
        }
        presentTop(p)
        sink = p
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
