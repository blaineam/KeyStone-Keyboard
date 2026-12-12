// SPDX-License-Identifier: AGPL-3.0-or-later
import SwiftUI
import KeyStoneCore

@main
struct KeyStoneApp: App {
    @State private var store = ProStore.shared
    var body: some Scene {
        WindowGroup {
            RootView().environment(store).task { store.start() }
        }
    }
}

enum Links {
    static let privacy = URL(string: "https://wemiller.com/privacy/")!
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

struct RootView: View {
    @State private var showPro = false
    @Environment(ProStore.self) private var store
    var body: some View {
        NavigationStack {
            SetupList(showPro: $showPro)
                .navigationTitle("KeyStone")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(store.isPro ? "Pro" : "Get Pro") { showPro = true }
                    }
                }
        }
        .sheet(isPresented: $showPro) { ProSheet() }
    }
}

struct SetupList: View {
    @Binding var showPro: Bool
    @Environment(ProStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var enabled = false
    @State private var fullAccess = false
    @State private var score: TypingScore?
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

            Section("Try it") {
                TextField("Type here", text: $text, axis: .vertical)
                    .accessibilityIdentifier("tryfield")
                    .focused($focused)
            }

            if ProStore.canTestOverride {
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
                    Label("KeyStone Pro is unlocked. Thank you.", systemImage: "heart.fill")
                } else {
                    Button { showPro = true } label: {
                        HStack { Text("KeyStone Pro"); Spacer(); Text(store.priceText.isEmpty ? "Optional" : store.priceText).foregroundStyle(.secondary) }
                    }
                }
            } header: { Text("Optional extras") } footer: { Text("Themes, custom themes, accent colour and translucent keys, clipboard history, GIF search and the developer symbols page. Completely optional.") }

            Section {
                Link("Privacy Policy", destination: Links.privacy)
                Link("Terms of Use", destination: Links.terms)
            }
        }
        .onAppear { refresh() }
        .onChange(of: phase) { _, p in if p == .active { refresh() } }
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

struct ProSheet: View {
    @Environment(ProStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    feature("paintpalette", "Themes", "Eight built-in themes, design your own with live preview, and translucent keys.")
                    feature("doc.on.clipboard", "Clipboard history", "Everything you copy, searchable and pinnable, on your device.")
                    feature("photo.on.rectangle", "GIF search", "Find and share GIFs without leaving the keyboard.")
                    feature("curlybraces", "Developer symbols", "A symbols page and tab key for code.")
                } footer: {
                    Text("KeyStone Pro is an in-app purchase. It is a single payment, not a subscription.")
                }
                Section {
                    if store.isPro {
                        Label("Unlocked. Thank you.", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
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
                    Text("Everything paid is completely optional, and the free keyboard stays free either way. Buying Pro helps fund new features and the fixes every new device and OS update needs. KeyStone is one person maintaining 24+ apps in spare time, and your support is appreciated if you find it useful.")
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
