// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import UIKit
import ImageIO
import KeyStoneCore
#if canImport(MillerSuite)
import MillerSuite
#endif

@main
struct KeyStoneApp: App {
    @State private var store = ProStore.shared
    var body: some Scene {
        WindowGroup {
            RootView().environment(store).task {
                // Screenshot runs choose the tier to show. Ignored by App Store and TestFlight builds.
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-ksProTest"), i + 1 < args.count {
                    if args[i + 1] == "real" { store.setRealMode(true) } else { store.setRealMode(false); store.setTestOverride(args[i + 1] == "pro") }
                }
                // Dev installs only: stands in for the Miller Suite layer's answer, to prove the keyboard follows it.
                if ProStore.canTestOverride, let i = args.firstIndex(of: "-ksSuiteTest"), i + 1 < args.count { store.applySuite(covered: args[i + 1] == "on") }
                store.start()
                #if canImport(MillerSuite)
                KeyStoneSuite.shared.start()
                #endif
            }
        }
    }
}

enum Links {
    static let privacy = URL(string: "https://wemiller.com/privacy/")!
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

struct RootView: View {
    /// Dev installs only: `-KeyStoneShowPaywall` opens the Pro sheet at launch (used by the UI tests).
    @State private var showPro = ProStore.canTestOverride && ProcessInfo.processInfo.arguments.contains("-KeyStoneShowPaywall")
    @Environment(ProStore.self) private var store
    var body: some View {
        NavigationStack {
            SetupList(showPro: $showPro)
                .navigationTitle("KeyStone")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        #if canImport(MillerSuite)
                        SuitePlansButton(owned: store.isPro,
                                         title: store.isPro ? String(localized: "Pro") : String(localized: "Get Pro")) { showPro = true }
                        #else
                        Button(store.isPro ? "Pro" : "Get Pro") { showPro = true }
                        #endif
                    }
                }
        }
        .plansOffer()
        .onChange(of: showPro) { _, open in if open { PlansOffer.plansOpened() } }
        .sheet(isPresented: $showPro) {
            #if canImport(MillerSuite)
            KeyStoneSuitePaywall()          // Suite build: Pro, Miller Suite and Ultimate
            #else
            ProSheet()
            #endif
        }
    }
}

struct SetupList: View {
    @Binding var showPro: Bool
    @Environment(ProStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var pastedGif: UIImage?
    @State private var enabled = false
    @State private var fullAccess = false
    @State private var score: TypingScore?
    @State private var devTools = ProStore.devTools
    @State private var versionTaps = 0
    @FocusState private var focused: Bool

    private func refresh() {
        fullAccess = SharedFlags.get(SharedFlags.fullAccessKey)
        score = SharedFlags.loadScore()
        enabled = UITextInputMode.activeInputModes.contains { ($0.value(forKey: "identifier") as? String)?.hasPrefix("com.wemiller.keystone.keyboard") == true }
    }

    var body: some View {
        List {
            Section {
                step(1, "Add the keyboard", detail: "Settings › General › Keyboard › Keyboards › Add New Keyboard…, then choose KeyStone.", done: enabled)
                step(2, "Allow Full Access", detail: fullAccess ? "On. GIF search, haptics and clipboard history are available." : "Needed for GIF search, haptics and saving what you copy. Typing works without it, and nothing you type leaves your device. This ticks once you have used the keyboard with it on.", done: fullAccess ? true : nil)
                step(3, "Switch with the globe key", detail: "Press and hold the globe key on any keyboard to switch to KeyStone.", done: nil)
                Button { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } label: {
                    Label("Open KeyStone in Settings", systemImage: "gearshape")
                }
            } header: { Text("Set up") }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    if let g = pastedGif {
                        PastedImageView(image: g)
                            .aspectRatio(g.size.width / max(g.size.height, 1), contentMode: .fit)
                            .frame(maxHeight: 160, alignment: .leading)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(alignment: .topTrailing) {
                                Button { pastedGif = nil } label: { Image(systemName: "xmark.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.55)) }
                                    .buttonStyle(.borderless).padding(6)
                            }
                    }
                    TryField(text: $text, pasted: $pastedGif, focused: $focused)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("tryfield")
                }
            } header: { Text("Try it") } footer: { Text("Type here, or open the keyboard's GIF search, tap a GIF, then tap here and choose Paste. A pasted GIF shows below.") }

            if devTools {
                Section {
                    Toggle("Pro unlocked", isOn: Binding(get: { store.isPro }, set: { store.setTestOverride($0) }))
                } header: { Text("Developer") } footer: { Text("Only in builds installed from Xcode. Turn this off to test the free tier. The keyboard follows it the next time it opens. App Store and TestFlight builds never show this.") }
            }

            if let sc = score {
                Section {
                    LabeledContent("Streak", value: "\(sc.streak) keys")
                    LabeledContent("Best streak", value: "\(sc.bestStreak) keys")
                    LabeledContent("Today", value: "\(Int((sc.accuracyToday * 100).rounded()))% accurate")
                    LabeledContent("Day streak", value: "\(sc.currentDayStreak()) days")
                } header: { Text("Typing score") } footer: { Text("Keys in a row without backspacing what you just typed. A day counts at 50 keys and 90% accuracy. Only counts are kept; nothing you type is stored.") }
            }

            Section("Free, always") {
                ForEach(["Swipe typing and autocorrect", "Suggestions and emoji", "Number row", "Undo, redo and delete by word", "Light and dark mode, matches your system"], id: \.self) { Label($0, systemImage: "checkmark") }
            }

            Section {
                if store.isPro {
                    Label(store.proFromSuiteOnly ? "KeyStone Pro is unlocked with Miller Suite." : "KeyStone Pro is unlocked. Thank you.", systemImage: "heart.fill")
                } else {
                    Button { showPro = true } label: {
                        HStack { Text("KeyStone Pro"); Spacer(); Text(store.priceText.isEmpty ? "Optional" : store.priceText).foregroundStyle(.secondary) }
                    }
                }
            } header: { Text("Optional extras") } footer: { Text("Themes, custom themes, accent colour and translucent keys, clipboard history, GIF search and the developer symbols page. Completely optional.") }

            Section {
                Link("Privacy Policy", destination: Links.privacy)
                Link("Terms of Use", destination: Links.terms)
            } footer: {
                Text("KeyStone \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                    .frame(maxWidth: .infinity).padding(.top, 8)
                    .onTapGesture {
                        versionTaps += 1
                        if versionTaps >= 7, ProStore.canTestOverride { versionTaps = 0; ProStore.setDevTools(!devTools); devTools = ProStore.devTools }
                    }
            }
        }
        .onAppear { refresh() }
        .onChange(of: phase) { _, p in
            guard p == .active else { return }
            refresh()
            #if canImport(MillerSuite)
            // A plan bought in another app meanwhile, or one that ended: the keyboard gets the answer from here.
            Task { await KeyStoneSuite.shared.refresh() }
            #endif
            // The keyboard was used today: that is the use the plans offer waits for. Never while someone is trying a key here.
            if enabled, !focused, let score, score.typedToday > 0, score.day == TypingScore.dayString(Date()) {
                PlansOffer.finishedSomething()
                PlansOffer.calmMoment()
            }
        }
        .onChange(of: focused) { _, typing in if typing { PlansOffer.startedSomething() } }
    }

    @ViewBuilder private func step(_ n: Int, _ title: String, detail: String, done: Bool?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: done == true ? "checkmark.circle.fill" : "\(n).circle")
                .foregroundStyle(done == true ? Color.green : Color.accentColor).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 2)
    }
}

#if !canImport(MillerSuite)
/// The purchase screen of the open-source build, which has one thing to sell. The Suite build shows App/Suite/KeyStonePaywall.swift.
struct ProSheet: View {
    @Environment(ProStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    feature("paintpalette", "Themes", "Eight built-in themes, design your own with live preview, and translucent keys.")
                    feature("doc.on.clipboard", "Clipboard history", "Your last 30 copies, to pin, edit and reorder. They stay on your device.")
                    feature("photo.on.rectangle", "GIF search", "Find and share GIFs without leaving the keyboard.")
                    feature("curlybraces", "Developer symbols", "A symbols page and tab key for code.")
                } footer: {
                    Text("KeyStone Pro is an optional in-app purchase. It is a single payment, not a subscription. Miller Suite and Ultimate subscribers get KeyStone Pro free.")
                }
                Section {
                    if store.isPro {
                        Label(store.proFromSuiteOnly ? "Unlocked with your Miller Suite subscription." : "Unlocked. Thank you.", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    } else {
                        Button {
                            Task { await store.buy() }
                        } label: {
                            HStack { Text("Unlock KeyStone Pro"); Spacer(); if store.busy { ProgressView() } else { Text(store.priceText) } }
                        }.disabled(store.busy || store.product == nil)
                    }
                    Button("Restore Purchase") { Task { await store.restore() } }.disabled(store.busy)
                    if let m = store.message { Text(m).font(.footnote).foregroundStyle(.secondary) }
                }
                Section {
                    Text(SupportNote.text)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Link("Privacy Policy", destination: Links.privacy)
                    Link("Terms of Use", destination: Links.terms)
                }
            }
            .navigationTitle("KeyStone Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }
    private func feature(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).frame(width: 28).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.headline); Text(detail).font(.footnote).foregroundStyle(.secondary) }
        }
    }
}
#endif

/// The "Try it" field: a plain text view that also accepts a pasted GIF or image, so the keyboard's GIF copy can be tried here.
final class GifTextView: UITextView {
    var onImage: ((UIImage) -> Void)?
    private static let gifType = "com.compuserve.gif"
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), UIPasteboard.general.contains(pasteboardTypes: [Self.gifType]) || UIPasteboard.general.hasImages { return true }
        return super.canPerformAction(action, withSender: sender)
    }
    override func paste(_ sender: Any?) {
        let pb = UIPasteboard.general
        if let d = pb.data(forPasteboardType: Self.gifType), let img = GifTextView.animated(d) { onImage?(img); return }
        if let img = pb.image { onImage?(img); return }
        super.paste(sender)
    }
    static func animated(_ data: Data) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let n = CGImageSourceGetCount(src)
        guard n > 1 else { return UIImage(data: data) }
        var frames: [UIImage] = []; var total = 0.0
        for i in 0..<min(n, 60) {
            guard let cg = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            frames.append(UIImage(cgImage: cg))
            let gif = (CGImageSourceCopyPropertiesAtIndex(src, i, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            total += max((gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? 0.1, 0.02)
        }
        return UIImage.animatedImage(with: frames, duration: max(total, 0.2))
    }
}

struct TryField: UIViewRepresentable {
    @Binding var text: String
    @Binding var pasted: UIImage?
    var focused: FocusState<Bool>.Binding
    func makeUIView(context: Context) -> GifTextView {
        let v = GifTextView()
        v.font = .preferredFont(forTextStyle: .body); v.backgroundColor = .clear; v.isScrollEnabled = false
        v.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0); v.textContainer.lineFragmentPadding = 0
        v.delegate = context.coordinator
        v.onImage = { img in DispatchQueue.main.async { pasted = img } }
        v.accessibilityIdentifier = "tryfield"
        let ph = UILabel(); ph.text = "Type here"; ph.font = v.font; ph.textColor = .placeholderText; ph.tag = 77
        ph.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(ph)
        NSLayoutConstraint.activate([ph.leadingAnchor.constraint(equalTo: v.leadingAnchor), ph.topAnchor.constraint(equalTo: v.topAnchor, constant: 8)])
        return v
    }
    func updateUIView(_ v: GifTextView, context: Context) {
        if v.text != text { v.text = text }
        v.viewWithTag(77)?.isHidden = !text.isEmpty
        // Never resign here: the binding lags the first responder by a render, and resigning on every keystroke dismissed the keyboard.
        if focused.wrappedValue, !v.isFirstResponder, v.window != nil, context.transaction.animation == nil || true { if !context.coordinator.resigned { v.becomeFirstResponder() } }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: GifTextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 300
        return CGSize(width: w, height: max(44, uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height))
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UITextViewDelegate {
        let parent: TryField
        init(_ p: TryField) { parent = p }
        func textViewDidChange(_ tv: UITextView) { parent.text = tv.text; tv.viewWithTag(77)?.isHidden = !tv.text.isEmpty }
        func textViewDidBeginEditing(_ tv: UITextView) { parent.focused.wrappedValue = true }
        var resigned = false
        func textViewDidEndEditing(_ tv: UITextView) { resigned = true; parent.focused.wrappedValue = false; DispatchQueue.main.async { self.resigned = false } }
    }
}

struct PastedImageView: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> UIImageView { let v = UIImageView(); v.contentMode = .scaleAspectFill; v.clipsToBounds = true; v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); v.setContentCompressionResistancePriority(.defaultLow, for: .vertical); return v }
    func updateUIView(_ v: UIImageView, context: Context) { v.image = image }
}
