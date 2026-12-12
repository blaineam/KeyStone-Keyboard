// SPDX-License-Identifier: AGPL-3.0-or-later
import UIKit
import KeyStoneCore

// MARK: - KLIPY client
// Klipy rules (docs.klipy.com): requests and media loads come straight from the end user's device, no proxy,
// nothing stored or re-hosted, URLs used unmodified, results in their own unmixed grid, ads off (no customer_id).

struct GifItem {
    let id: Int, title: String, aspect: CGFloat
    let thumb: URL, gif: URL
}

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

    private func fetch(_ path: String, _ query: [String: String]) async throws -> [GifItem] {
        var c = URLComponents(string: "https://api.klipy.com/api/v1/\(key)/\(path)")!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = c.url else { throw KlipyError.badResponse }
        let (data, resp) = try await session.data(from: url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw KlipyError.badResponse }
        let env = try JSONDecoder().decode(Envelope.self, from: data)
        return (env.data?.data ?? []).compactMap { it in
            guard let f = it.file, let sm = f["sm"] ?? f["xs"] ?? f["md"], let md = f["md"] ?? f["hd"] ?? f["sm"],
                  let thumb = (sm["jpg"] ?? sm["gif"])?.url.flatMap(URL.init), let gif = md["gif"]?.url.flatMap(URL.init),
                  Self.allowedHosts.contains(thumb.host ?? ""), Self.allowedHosts.contains(gif.host ?? "") else { return nil }
            let w = (sm["jpg"] ?? sm["gif"])?.width ?? 1, h = (sm["jpg"] ?? sm["gif"])?.height ?? 1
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
}

// MARK: - GIF panel

final class GifPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout, TextSink {
    var onClose: (() -> Void)?
    var onInsertLink: ((URL) -> Void)?
    var onAccept: (() -> Void)?
    private let client: KlipyClient?
    private let hasFullAccess: Bool
    private let field = SearchField(placeholder: "Search KLIPY")
    private let status = UILabel()
    private let collection: UICollectionView
    private let consent = UIView()
    private var items: [GifItem] = []
    private var query = ""
    private var searchTask: Task<Void, Never>?
    private var thumbs = NSCache<NSURL, UIImage>()
    private var loading: [NSURL: Task<Void, Never>] = [:]

    init(client: KlipyClient?, hasFullAccess: Bool, accepted: Bool) {
        self.client = client; self.hasFullAccess = hasFullAccess
        let layout = UICollectionViewFlowLayout(); layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 6; layout.sectionInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        super.init(frame: .zero)
        thumbs.countLimit = 60

        let row = searchRow(field: field) { [weak self] in self?.searchTask?.cancel(); self?.onClose?() }
        field.onClear = { [weak self] in self?.query = ""; self?.refreshSearchLabel(); self?.scheduleSearch(delay: 0) }
        for v in [row, collection, status, consent] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        collection.dataSource = self; collection.delegate = self; collection.backgroundColor = .clear; collection.showsHorizontalScrollIndicator = false
        collection.register(GifCell.self, forCellWithReuseIdentifier: "g")
        status.font = .systemFont(ofSize: 11); status.textColor = .secondaryLabel; status.textAlignment = .center
        status.text = "Tap to copy the GIF, then paste · Powered by KLIPY"
        let m = PanelMetrics.inset
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor, constant: 10), row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: m),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -m), row.heightAnchor.constraint(equalToConstant: PanelMetrics.field),
            collection.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 10), collection.leadingAnchor.constraint(equalTo: leadingAnchor), collection.trailingAnchor.constraint(equalTo: trailingAnchor),
            collection.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -4),
            status.leadingAnchor.constraint(equalTo: leadingAnchor), status.trailingAnchor.constraint(equalTo: trailingAnchor), status.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6), status.heightAnchor.constraint(equalToConstant: 14),
            consent.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 6), consent.leadingAnchor.constraint(equalTo: leadingAnchor), consent.trailingAnchor.constraint(equalTo: trailingAnchor), consent.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        refreshSearchLabel()
        buildConsent()
        if !hasFullAccess { showConsentMessage("GIF search needs Full Access.\nTurn it on in Settings › General › Keyboard › Keyboards › KeyStone.", allow: false) }
        else if client == nil { showConsentMessage("GIF search isn’t configured in this build.", allow: false) }
        else if accepted { consent.isHidden = true; load() }
        else { consent.isHidden = false; status.isHidden = true }
    }
    required init?(coder: NSCoder) { fatalError() }

    // Consent: shown the first time, remembered on accept, shown again after "Not now".
    private let consentText = UILabel()
    private let allowButton = UIButton(type: .system), laterButton = UIButton(type: .system)
    private func buildConsent() {
        consent.backgroundColor = .clear
        consentText.numberOfLines = 0; consentText.textAlignment = .center; consentText.font = .systemFont(ofSize: 13)
        consentText.text = "GIF search is provided by KLIPY, a third party. When you search, your search words and your IP address go to KLIPY, under KLIPY’s Terms of Service and Privacy Policy (klipy.com). Nothing else you type is sent."
        var a = UIButton.Configuration.filled(); a.title = "Allow"; allowButton.configuration = a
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
    private func accept() { consent.isHidden = true; status.isHidden = false; onAccept?(); load() }

    // MARK: Search

    private func refreshSearchLabel() { field.text = query }
    func sinkType(_ s: String) { query += s; refreshSearchLabel(); scheduleSearch(delay: 450) }
    func sinkDelete() { if !query.isEmpty { query.removeLast(); refreshSearchLabel(); scheduleSearch(delay: 450) } }
    func sinkSubmit() { scheduleSearch(delay: 0) }

    private func scheduleSearch(delay: Int) {
        searchTask?.cancel()
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delay))
            guard let self, !Task.isCancelled, self.consent.isHidden else { return }
            self.load()
        }
    }
    private func load() {
        guard let client, hasFullAccess else { return }
        let q = query.trimmingCharacters(in: .whitespaces)
        searchTask?.cancel()
        searchTask = Task { @MainActor [weak self] in
            do {
                let r = q.isEmpty ? try await client.trending() : try await client.search(q)
                guard let self, !Task.isCancelled else { return }
                self.items = r; self.collection.reloadData(); self.collection.setContentOffset(.zero, animated: false)
                self.status.text = r.isEmpty ? "No GIFs found" : "Tap to copy the GIF, then paste · Powered by KLIPY"
            } catch { if !Task.isCancelled { self?.status.text = "Couldn’t reach KLIPY" } }
        }
    }

    // MARK: Collection

    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { items.count }
    func collectionView(_ cv: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt ip: IndexPath) -> CGSize {
        let h = max(cv.bounds.height - 4, 60); return CGSize(width: min(max(h * items[ip.item].aspect, 60), 220), height: h)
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
            guard let data = try? await client.data(url) else { return }
            var img = await Self.decode(data)
            // A static thumbnail: use the animated GIF itself so the preview plays.
            if (img?.images?.count ?? 0) < 2, let full = self?.items.first(where: { $0.thumb == url })?.gif, full != url,
               let fdata = try? await client.data(full), let anim = await Self.decode(fdata) { img = anim }
            guard let img else { return }
            self?.thumbs.setObject(img, forKey: key)
            if cell?.representedURL == url { cell?.imageView.image = img }
        }
    }
    /// A keyboard can only insert text, so a tap puts the real GIF on the pasteboard, ready to paste into the message.
    /// Only if that fails does it fall back to inserting the GIF's link.
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { copyGif(items[ip.item]) }
    private func copyGif(_ item: GifItem) {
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

    /// Decodes a GIF into a small animated image (at most 36 frames, 260 px) so previews play without much memory.
    nonisolated static func decode(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let n = CGImageSourceGetCount(src)
            guard n > 1 else { return UIImage(data: data) }
            let step = max(1, Int((Double(n) / 36).rounded(.up)))
            var frames: [UIImage] = []; var total = 0.0
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 260]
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
