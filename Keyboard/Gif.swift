// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

// MARK: - KLIPY client
// Klipy rules (docs.klipy.com): requests and media loads come straight from the end user's device, no proxy,
// nothing stored or re-hosted, URLs used unmodified, results in their own unmixed grid, ads off (no customer_id).

struct GifItem: Codable {
    let id: Int, title: String, aspect: CGFloat
    let thumb: URL, gif: URL
}

struct GifCategory { let name: String, query: String }

enum KlipyError: Error { case noKey, badResponse, network }

final class KlipyClient {
    private static let allowedHosts: Set<String> = ["klipy.com", "api.klipy.com", "static.klipy.com", "static1.klipy.com", "static2.klipy.com"]
    private let session: URLSession
    private let key: String

    init?(userKey: String? = nil) {
        guard let k = KlipyCredentials.resolve(userKey: userKey, builtInObscured: KlipyBuiltIn.obscured) else { return nil }
        key = k
        let cfg = URLSessionConfiguration.ephemeral          // no disk cache: nothing from Klipy is kept on the device
        cfg.urlCache = nil; cfg.timeoutIntervalForRequest = 12
        session = URLSession(configuration: cfg)
    }

    private struct Envelope: Decodable { let data: Page?; struct Page: Decodable { let data: [Item] } }
    private struct Item: Decodable {
        let id: Int, title: String?, file: [String: [String: Variant]]?
        struct Variant: Decodable { let url: String?; let width: Double?; let height: Double? }
    }

    func trending(page: Int = 1) async throws -> [GifItem] { try await fetch("gifs/trending", ["per_page": "30", "page": "\(page)"]) }
    func search(_ q: String, page: Int = 1) async throws -> [GifItem] { try await fetch("gifs/search", ["q": q, "per_page": "30", "page": "\(page)"]) }

    private struct CategoryEnvelope: Decodable {
        let data: Cats?
        struct Cats: Decodable { let categories: [Cat] }
        struct Cat: Decodable { let category: String, query: String }
    }
    func categories() async throws -> [GifCategory] {
        guard let url = URL(string: "https://api.klipy.com/api/v1/\(key)/gifs/categories") else { throw KlipyError.badResponse }
        let (data, resp) = try await session.data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw KlipyError.badResponse }
        return (try JSONDecoder().decode(CategoryEnvelope.self, from: data).data?.categories ?? []).map { GifCategory(name: $0.category, query: $0.query) }
    }

    private func fetch(_ path: String, _ query: [String: String]) async throws -> [GifItem] {
        var c = URLComponents(string: "https://api.klipy.com/api/v1/\(key)/\(path)")!
        // The strictest content safety level the provider offers, on every search and trending request.
        c.queryItems = query.merging(["content_filter": "high"]) { a, _ in a }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url else { throw KlipyError.badResponse }
        let (data, resp) = try await session.data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw KlipyError.badResponse }
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        return (env.data?.data ?? []).compactMap { it in
            guard let f = it.file, let sm = f["sm"] ?? f["xs"] ?? f["md"], let md = f["md"] ?? f["hd"] ?? f["sm"],
                  let thumb = (sm["gif"] ?? sm["jpg"])?.url.flatMap(URL.init), let gif = md["gif"]?.url.flatMap(URL.init),
                  Self.allowedHosts.contains(thumb.host ?? ""), Self.allowedHosts.contains(gif.host ?? "") else { return nil }
            let w = (sm["gif"] ?? sm["jpg"])?.width ?? 1, h = (sm["gif"] ?? sm["jpg"])?.height ?? 1
            return GifItem(id: it.id, title: it.title ?? "GIF", aspect: CGFloat(w / max(h, 1)), thumb: thumb, gif: gif)
        }
    }

    func data(_ url: URL) async throws -> Data {
        guard Self.allowedHosts.contains(url.host ?? "") else { throw KlipyError.badResponse }
        return try await session.data(from: url).0
    }
}

// MARK: - Typing into a panel instead of the host app

@MainActor
protocol TextSink: AnyObject {
    func sinkType(_ s: String)
    func sinkDelete()
    func sinkSubmit()
    /// Moves the caret by this many characters (space-bar cursor). Search fields ignore it.
    func sinkMoveCaret(by n: Int)
    /// Search fields are matched without case, so keys arrive lowercased. An editor that keeps the text keeps the case too.
    var preservesCase: Bool { get }
}

extension TextSink {
    func sinkMoveCaret(by n: Int) {}
    var preservesCase: Bool { false }
}

// MARK: - GIF panel

final class GifPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, TextSink {
    var onClose: (() -> Void)?
    var onInsertLink: ((URL) -> Void)?
    var onAccept: (() -> Void)?
    /// Asks the keyboard to hide (true) or show (false) its keys under the panel.
    var onLayoutRequest: ((Bool) -> Void)?
    private let client: KlipyClient?
    private let hasFullAccess: Bool
    private let field = SearchField(placeholder: "Search KLIPY")
    private let status = UILabel()
    private let collection: UICollectionView
    private let consent = UIView()
    private let chips = UIScrollView(), chipStack = UIStackView()
    private let header: UIVisualEffectView = {
        // Solid, so the GIFs scroll up and disappear behind it with a clean edge (no blur or refraction).
        let v = UIVisualEffectView(effect: nil); v.contentView.backgroundColor = Theme.panelHeader; return v
    }()
    private var chipsHeight: NSLayoutConstraint!
    private var chipsBottom: NSLayoutConstraint?
    private var items: [GifItem] = []
    private var query = ""
    private var selectedChip: String? = "trending"
    private var categories: [GifCategory] = []
    private(set) var expanded = false
    private var searchTask: Task<Void, Never>?
    private var idleTask: Task<Void, Never>?
    /// Animated previews are small and cached by size, because a keyboard has very little memory.
    private var thumbs: NSCache<NSURL, UIImage> = { let c = NSCache<NSURL, UIImage>(); c.totalCostLimit = 16_000_000; return c }()
    private var loading: [NSURL: Task<Void, Never>] = [:]

    init(client: KlipyClient?, hasFullAccess: Bool, accepted: Bool) {
        self.client = client; self.hasFullAccess = hasFullAccess
        collection = UICollectionView(frame: .zero, collectionViewLayout: Self.layout(expanded: false))
        super.init(frame: .zero)

        let row = searchRow(field: field) { [weak self] in self?.searchTask?.cancel(); self?.onClose?() }
        field.onClear = { [weak self] in self?.query = ""; self?.selectChip("trending") }
        let tap = UITapGestureRecognizer(target: self, action: #selector(fieldTapped)); tap.cancelsTouchesInView = false
        field.addGestureRecognizer(tap)
        for v in [collection, status, consent, header] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        for v in [row, chips] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; header.contentView.addSubview(v) }
        collection.contentInsetAdjustmentBehavior = .never
        chips.showsHorizontalScrollIndicator = false; chips.clipsToBounds = true
        chipStack.axis = .horizontal; chipStack.spacing = 8; chipStack.translatesAutoresizingMaskIntoConstraints = false; chips.addSubview(chipStack)
        NSLayoutConstraint.activate([chipStack.leadingAnchor.constraint(equalTo: chips.contentLayoutGuide.leadingAnchor, constant: PanelMetrics.inset),
                                     chipStack.trailingAnchor.constraint(equalTo: chips.contentLayoutGuide.trailingAnchor, constant: -PanelMetrics.inset),
                                     chipStack.topAnchor.constraint(equalTo: chips.contentLayoutGuide.topAnchor), chipStack.bottomAnchor.constraint(equalTo: chips.contentLayoutGuide.bottomAnchor),
                                     chipStack.heightAnchor.constraint(equalTo: chips.frameLayoutGuide.heightAnchor)])
        collection.dataSource = self; collection.delegate = self; collection.backgroundColor = .clear
        collection.register(GifCell.self, forCellWithReuseIdentifier: "g")
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabel; status.textAlignment = .center
        status.text = Self.hint
        let m = PanelMetrics.inset
        chipsHeight = chips.heightAnchor.constraint(equalToConstant: 0)
        // The search field and chips float on a glass pill; the GIFs scroll underneath it.
        let chipsBottom = chips.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: 0)
        self.chipsBottom = chipsBottom
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor), header.leadingAnchor.constraint(equalTo: leadingAnchor), header.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: header.topAnchor, constant: 10), row.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: m),
            row.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -m), row.heightAnchor.constraint(equalToConstant: PanelMetrics.field),
            chips.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 6), chips.leadingAnchor.constraint(equalTo: header.leadingAnchor), chips.trailingAnchor.constraint(equalTo: header.trailingAnchor), chipsHeight, chipsBottom,
            collection.topAnchor.constraint(equalTo: topAnchor), collection.leadingAnchor.constraint(equalTo: leadingAnchor), collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -4),
            status.leadingAnchor.constraint(equalTo: leadingAnchor), status.trailingAnchor.constraint(equalTo: trailingAnchor), status.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6), status.heightAnchor.constraint(equalToConstant: 14),
            consent.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 6), consent.leadingAnchor.constraint(equalTo: leadingAnchor), consent.trailingAnchor.constraint(equalTo: trailingAnchor), consent.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        refreshSearchLabel()
        buildConsent()
        if !hasFullAccess { showConsentMessage("GIF search needs Full Access.\nTurn it on in Settings › General › Keyboard › Keyboards › KeyStone.", allow: false) }
        else if client == nil { showConsentMessage("GIF search isn’t configured in this build.", allow: false) }
        else if accepted { consent.isHidden = true; start() }
        else { consent.isHidden = false; status.isHidden = true }
    }
    required init?(coder: NSCoder) { fatalError() }

    private var lastInset: CGFloat = -1
    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = header.frame.maxY + 4
        if abs(inset - lastInset) > 0.5 {
            let atTop = lastInset < 0 || collection.contentOffset.y <= -lastInset + 1 || collection.contentOffset.x <= 0
            lastInset = inset
            collection.contentInset.top = inset; collection.verticalScrollIndicatorInsets.top = inset
            if atTop { collection.setContentOffset(CGPoint(x: expanded ? 0 : collection.contentOffset.x, y: expanded ? -inset : 0), animated: false) }
        }
    }

    private static let hint = "Tap a GIF to copy it, then paste · Powered by KLIPY"

    private static func layout(expanded: Bool) -> UICollectionViewFlowLayout {
        let l = UICollectionViewFlowLayout()
        l.scrollDirection = expanded ? .vertical : .horizontal
        l.minimumLineSpacing = 6; l.minimumInteritemSpacing = 6
        l.sectionInset = UIEdgeInsets(top: 0, left: 12, bottom: expanded ? 8 : 0, right: 12)
        return l
    }

    /// Compact: a short strip of small previews while the keys are showing. Expanded: keys hidden, a grid of bigger ones.
    func setExpanded(_ on: Bool) {
        guard on != expanded else { return }
        expanded = on
        chipsHeight.constant = on ? 30 : 0; chipsBottom?.constant = on ? -8 : -6
        collection.setCollectionViewLayout(Self.layout(expanded: on), animated: false)
        collection.reloadData(); chips.isHidden = !on
        setNeedsLayout(); layoutIfNeeded()
        collection.setContentOffset(CGPoint(x: 0, y: on ? -collection.contentInset.top : 0), animated: false)
    }
    @objc private func fieldTapped() { if expanded { onLayoutRequest?(false) } }

    // Consent: shown the first time, remembered on accept, shown again after "Not now".
    private let consentText = UILabel()
    private let allowButton = UIButton(type: .system), laterButton = UIButton(type: .system)
    private func buildConsent() {
        consent.backgroundColor = .clear
        consentText.numberOfLines = 0; consentText.textAlignment = .center; consentText.font = .systemFont(ofSize: 13)
        consentText.text = "GIF search is provided by KLIPY, a third party. When you search, your search words and your IP address go to KLIPY, under KLIPY’s Terms of Service and Privacy Policy (klipy.com). Nothing else you type is sent. KeyStone is independently developed and is not affiliated with or endorsed by KLIPY."
        var a = UIButton.Configuration.filled(); a.title = "Allow"; a.baseBackgroundColor = Theme.accent; a.baseForegroundColor = Theme.onAccent; allowButton.configuration = a
        var l = UIButton.Configuration.gray(); l.title = "Not now"; laterButton.configuration = l
        allowButton.addAction(UIAction { [weak self] _ in self?.accept() }, for: .touchUpInside)
        laterButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        let row = UIStackView(arrangedSubviews: [laterButton, allowButton]); row.spacing = 10; row.distribution = .fillEqually
        for v in [consentText, row] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; consent.addSubview(v) }
        NSLayoutConstraint.activate([
            consentText.topAnchor.constraint(equalTo: consent.topAnchor, constant: 2), consentText.leadingAnchor.constraint(equalTo: consent.leadingAnchor, constant: 16), consentText.trailingAnchor.constraint(equalTo: consent.trailingAnchor, constant: -16),
            row.topAnchor.constraint(equalTo: consentText.bottomAnchor, constant: 8), row.centerXAnchor.constraint(equalTo: consent.centerXAnchor), row.widthAnchor.constraint(equalToConstant: 230),
        ])
    }
    private func showConsentMessage(_ m: String, allow: Bool) {
        consent.isHidden = false; status.isHidden = true; consentText.text = m; allowButton.isHidden = !allow
        laterButton.configuration?.title = "Close"
    }
    private func accept() { consent.isHidden = true; status.isHidden = false; onAccept?(); start() }
    private func start() {
        selectedChip = Settings.shared.recentGifs.isEmpty ? "trending" : "recent"
        loadCategories(); load()
    }

    // MARK: Chips: Recent, Trending and KLIPY's categories

    private func loadCategories() {
        guard let client, categories.isEmpty else { rebuildChips(); return }
        Task { @MainActor [weak self] in
            self?.categories = (try? await client.categories()) ?? []
            self?.rebuildChips()
        }
    }
    private func rebuildChips() {
        chipStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var entries: [(id: String, title: String)] = []
        if !Settings.shared.recentGifs.isEmpty { entries.append(("recent", "Recent")) }
        entries.append(("trending", "Trending"))
        entries += categories.map { ("cat:" + $0.query, $0.name.capitalized) }
        for e in entries {
            var cfg = selectedChip == e.id ? UIButton.Configuration.filled() : UIButton.Configuration.gray()
            cfg.title = e.title; cfg.buttonSize = .small; cfg.cornerStyle = .capsule
            if selectedChip == e.id { cfg.baseBackgroundColor = Theme.accent; cfg.baseForegroundColor = Theme.onAccent }
            let b = UIButton(configuration: cfg)
            b.addAction(UIAction { [weak self] _ in self?.selectChip(e.id) }, for: .touchUpInside)
            chipStack.addArrangedSubview(b)
        }
    }
    private func selectChip(_ id: String) {
        selectedChip = id
        if id.hasPrefix("cat:") { query = String(id.dropFirst(4)) } else { query = "" }
        refreshSearchLabel(); rebuildChips(); load()
    }

    // MARK: Search

    private func refreshSearchLabel() { field.text = query }
    func sinkType(_ s: String) { typed { query += s } }
    func sinkDelete() { if !query.isEmpty { typed { query.removeLast() } } }
    func sinkSubmit() { scheduleSearch(delay: 0); onLayoutRequest?(true) }
    private func typed(_ edit: () -> Void) {
        edit(); selectedChip = nil; refreshSearchLabel(); scheduleSearch(delay: 450)
        // When typing stops, the keys step aside and the results get the room.
        idleTask?.cancel()
        idleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(1500))
            guard let self, !Task.isCancelled, !self.query.isEmpty else { return }
            self.onLayoutRequest?(true)
        }
    }

    private func resetScroll() { collection.setContentOffset(CGPoint(x: 0, y: expanded ? -collection.contentInset.top : 0), animated: false) }

    private func scheduleSearch(delay: Int) {
        searchTask?.cancel()
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard let self, !Task.isCancelled, self.consent.isHidden else { return }
            self.load()
        }
    }
    private func load() {
        guard hasFullAccess else { return }
        if selectedChip == "recent" {
            searchTask?.cancel()
            items = Settings.shared.recentGifs; collection.reloadData(); resetScroll()
            status.text = Self.hint; return
        }
        guard let client else { return }
        let q = query.trimmingCharacters(in: .whitespaces)
        searchTask?.cancel()
        searchTask = Task { @MainActor [weak self] in
            do {
                let r = q.isEmpty ? try await client.trending() : try await client.search(q)
                guard let self, !Task.isCancelled else { return }
                self.items = r; self.collection.reloadData(); self.resetScroll()
                self.status.text = r.isEmpty ? "No GIFs found" : Self.hint
            } catch { if !Task.isCancelled { self?.status.text = "Couldn’t reach KLIPY" } }
        }
    }

    // MARK: Collection

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }
    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let aspect = max(items[ip.item].aspect, 0.4)
        if expanded {
            let w = floor((cv.bounds.width - 24 - 6) / 2)
            return CGSize(width: w, height: min(max(w / aspect, 80), 170))
        }
        let h = min(max(cv.bounds.height - cv.contentInset.top - 4, 50), 74)        // small, so more of them fit while typing
        return CGSize(width: min(max(h * aspect, 50), 150), height: h)
    }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let c = cv.dequeueReusableCell(withReuseIdentifier: "g", for: ip) as! GifCell
        let item = items[ip.item]
        c.imageView.image = thumbs.object(forKey: item.thumb as NSURL)
        c.representedURL = item.thumb
        if c.imageView.image == nil, let client { fetchThumb(item.thumb, client: client, into: c) }
        c.onLongPress = { [weak self] in self?.copyGif(item) }
        return c
    }
    private func fetchThumb(_ url: URL, client: KlipyClient, into cell: GifCell) {
        let key = url as NSURL
        guard loading[key] == nil else { return }
        loading[key] = Task { @MainActor [weak self, weak cell] in
            defer { self?.loading[key] = nil }
            guard let data = try? await client.data(url), let img = await Self.decode(data) else { return }
            let frames = max(img.images?.count ?? 1, 1)
            self?.thumbs.setObject(img, forKey: key, cost: frames * Int(img.size.width * img.size.height) * 4)
            if cell?.representedURL == url { cell?.imageView.image = img }
            // The cell that asked may be gone (the grid re-laid out); fill whichever visible cells want this image now.
            for c in self?.collection.visibleCells ?? [] { if let g = c as? GifCell, g.representedURL == url, g.imageView.image == nil { g.imageView.image = img } }
        }
    }
    /// A keyboard can only insert text, so a tap puts the real GIF on the pasteboard, ready to paste into the message.
    /// Only if that fails does it fall back to inserting the GIF's link.
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { copyGif(items[ip.item]) }
    private func copyGif(_ item: GifItem) {
        remember(item)
        guard let client else { onInsertLink?(item.gif); status.text = "Inserted link"; return }
        status.text = "Copying GIF…"
        Task { @MainActor [weak self] in
            do {
                let data = try await client.data(item.gif)
                UIPasteboard.general.setData(data, forPasteboardType: "com.compuserve.gif")
                guard UIPasteboard.general.contains(pasteboardTypes: ["com.compuserve.gif"]) else { throw KlipyError.badResponse }
                self?.status.text = "GIF copied. Tap the message field, then Paste."
            } catch {
                self?.onInsertLink?(item.gif)
                self?.status.text = "Couldn’t attach it, inserted the link instead"
            }
        }
    }
    /// Recently used GIFs are remembered on this device only (their addresses, never the images).
    private func remember(_ item: GifItem) {
        var r = Settings.shared.recentGifs.filter { $0.id != item.id }
        r.insert(item, at: 0); Settings.shared.recentGifs = Array(r.prefix(30))
        if selectedChip != "recent" { rebuildChips() }
    }

    /// Decodes a GIF into a small animated image (at most 10 frames, 200 px) so previews play without much memory.
    nonisolated static func decode(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let n = CGImageSourceGetCount(src)
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 200]
            guard n > 1 else { return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary).map { UIImage(cgImage: $0) } }
            let step = max(1, Int((Double(n) / 10).rounded(.up)))
            var frames: [UIImage] = []; var total = 0.0
            for i in stride(from: 0, to: n, by: step) {
                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, i, opts as CFDictionary) else { continue }
                frames.append(UIImage(cgImage: cg))
                let props = CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any]
                let gif = props?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
                let d = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1
                total += max(d, 0.02) * Double(step)
            }
            return frames.count > 1 ? UIImage.animatedImage(with: frames, duration: max(total, 0.2)) : frames.first
        }.value
    }
}

private final class GifCell: UICollectionViewCell {
    let imageView = UIImageView()
    var representedURL: URL?
    var onLongPress: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        imageView.contentMode = .scaleAspectFill; imageView.clipsToBounds = true; imageView.layer.cornerRadius = 8
        imageView.backgroundColor = UIColor.label.withAlphaComponent(0.08)
        contentView.addSubview(imageView)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(lp(_:))); lp.minimumPressDuration = 0.4
        addGestureRecognizer(lp)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func lp(_ g: UILongPressGestureRecognizer) { if g.state == .began { onLongPress?() } }
    override func layoutSubviews() { super.layoutSubviews(); imageView.frame = contentView.bounds }
    override func prepareForReuse() { super.prepareForReuse(); imageView.image = nil; representedURL = nil }
}
