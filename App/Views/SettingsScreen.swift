import SwiftUI

enum Rotation {
    static func seconds(from input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.allSatisfy({ $0 >= "0" && $0 <= "9" }), let value = UInt32(text), value > 0 else { return nil }
        return Int(value)
    }
}

struct SettingsScreen: View {
    @ObservedObject var feed: MarketFeed
    @ObservedObject var speech: RegimeSpeech
    @AppStorage("liveVideoEnabled") private var videoEnabled = true
    @Binding var videoMuted: Bool
    @AppStorage("speakRegime") private var voice = true
    @AppStorage("kokoroVoice") private var voiceName = RegimeSpeech.defaultVoice
    @AppStorage("kokoroSpeechURL") private var endpoint = RegimeSpeech.defaultURL
    @AppStorage("rotateOverview") private var rotate = true
    @AppStorage("rotationSeconds") private var interval = 15
    @AppStorage("mobileVideoMode") private var videoMode = VideoMode.automatic
    @State private var address = ""
    @State private var remote = ""
    @State private var seconds = ""
    @State private var error = ""
    @FocusState private var editing: Bool

    var body: some View {
        Form {
            Section("Market server") {
                LabeledContent("Connection", value: feed.state.label)
                TextField("Ethan address", text: $address).keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($editing).onSubmit(connect)
                TextField("NetBird server (optional)", text: $remote).keyboardType(.URL).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($editing).onSubmit(connect)
                if feed.state == .receiving {
                    LabeledContent("Active server", value: feed.viaNetBird ? "NetBird peer" : "LAN address")
                }
                Button("Connect to server", action: connect)
                Button("View demo") { editing = false; error = ""; feed.demo() }
                if case .retrying(let reason) = feed.state { Text(reason).foregroundStyle(Ink.amber) }
                if !error.isEmpty { Text(error).foregroundStyle(Ink.amber) }
            }
            Section("Overview") {
                Toggle("Rotate overview cards", isOn: $rotate)
                HStack {
                    TextField("Seconds per card", text: $seconds).keyboardType(.numberPad).focused($editing)
                    Text("seconds").foregroundStyle(.secondary)
                    Button("Set") {
                        if let value = Rotation.seconds(from: seconds) { interval = value; editing = false }
                    }.disabled(Rotation.seconds(from: seconds) == nil)
                }
            }
            Section("Live video") {
                Toggle("Enable live video", isOn: $videoEnabled)
                    .accessibilityIdentifier("videoEnabled")
                if videoEnabled {
                    Toggle("Live video audio", isOn: Binding(get: { !videoMuted }, set: { videoMuted = !$0 }))
                    Picker("Quality", selection: $videoMode) { ForEach(VideoMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    Text("Automatic uses the 720p stream on cellular, NetBird or Low Data Mode.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section("Market alerts") {
                Toggle("English market alerts", isOn: $voice)
                TextField("Kokoro speech URL", text: $endpoint).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("English Kokoro voice", text: $voiceName).textInputAutocapitalization(.never).autocorrectionDisabled()
                LabeledContent { Text(speech.status).foregroundStyle(.secondary) } label: {
                    Button("Test voice") { speech.speak("Voice test. Market Regime alerts are in English.") }.disabled(!voice)
                }
            }
            if let snap = feed.snapshot {
                Section("Data sources") {
                    ForEach(snap.sources.keys.sorted(), id: \.self) { key in
                        if let source = snap.sources[key] {
                            VStack(alignment: .leading, spacing: 4) {
                                LabeledContent(key.replacingOccurrences(of: "_", with: " ").capitalized, value: source.status.uppercased())
                                if let detail = source.detail, !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    Text(snap.equityFeed.uppercased() + " · " + snap.indexDataset).font(.caption)
                }
            }
        }.scrollDismissesKeyboard(.interactively).navigationTitle("Settings")
            .onAppear { address = feed.suggestedAddress; remote = feed.netBirdAddress; seconds = String(interval) }
    }

    private func connect() {
        do { try feed.connect(address, netBird: remote); error = ""; editing = false }
        catch { self.error = error.localizedDescription }
    }
}

