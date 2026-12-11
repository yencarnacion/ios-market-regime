import SwiftUI
import UIKit
import AVFAudio
import KSPlayer

struct VideoSource: Equatable {
    let url: URL
    let isRelay: Bool
    var name: String { isRelay ? "Ethan relay" : "LAN encoder" }

    static func candidates(server: String, lowBandwidth: Bool, relayFirst: Bool) -> [Self] {
        let profile = lowBandwidth ? "sub" : "main"
        let direct = Self(url: URL(string: "rtsp://10.17.17.207:554/\(profile)/av")!, isRelay: false)
        guard let endpoint = try? ServerEndpoint(server),
              var parts = URLComponents(url: endpoint.http, resolvingAgainstBaseURL: false) else { return [direct] }
        parts.path = "/api/v1/video/\(profile).ts"
        guard let url = parts.url else { return [direct] }
        let relay = Self(url: url, isRelay: true)
        return relayFirst ? [relay, direct] : [direct, relay]
    }
}

@MainActor
private final class VideoAttempt: MediaPlayerDelegate {
    var ended = false
    var errorText: String?
    func readyToPlay(player: some MediaPlayerProtocol) {}
    func changeLoadState(player: some MediaPlayerProtocol) {}
    func changeBuffering(player: some MediaPlayerProtocol, progress: Int) {}
    func playBack(player: some MediaPlayerProtocol, loopCount: Int) {}
    func finish(player: some MediaPlayerProtocol, error: Error?) {
        errorText = error?.localizedDescription
        ended = true
    }
}

@MainActor
final class LiveVideo: ObservableObject {
    @Published private(set) var status: String? = "Connecting to video"
    @Published private(set) var lastFailure: String?
    @Published private(set) var sourceName = ""
    let surface = UIView()
    private var player: KSMEPlayer?
    private var muted = true

    static let lipSyncStep = 50
    static let lipSyncLimit = 500
    @Published private(set) var audioDelayMS = 0
    private let defaults: UserDefaults
    private var outputID = ""

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        refreshAudioOutput()
        surface.backgroundColor = .black
        surface.clipsToBounds = true
    }

    func refreshAudioOutput() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let id = outputs.map { $0.portType == .builtInSpeaker ? "speaker" : $0.uid }.sorted().joined(separator: "|")
        selectAudioOutput(id)
    }

    func selectAudioOutput(_ id: String) {
        outputID = id
        let saved = defaults.object(forKey: "liveVideo.audioDelayMS." + id) as? Int
        // A one-step starting correction for the reported early speech on the phone speaker.
        applyAudioDelay(saved ?? (id == "speaker" ? Self.lipSyncStep : 0))
    }

    func setAudioDelay(_ milliseconds: Int) {
        applyAudioDelay(milliseconds)
        if !outputID.isEmpty { defaults.set(audioDelayMS, forKey: "liveVideo.audioDelayMS." + outputID) }
    }

    private func applyAudioDelay(_ milliseconds: Int) {
        let value = max(-Self.lipSyncLimit, min(Self.lipSyncLimit, milliseconds))
        if audioDelayMS != value { audioDelayMS = value }
        // KSPlayer schedules pictures against its audio clock. Advancing the picture
        // has the same relative effect as delaying speech, without interrupting audio.
        player?.videoOutput?.options.videoDelay = -Double(value) / 1_000
    }

    func setMuted(_ value: Bool) {
        muted = value
        // This mixer belongs to the live feed. Kokoro has its own player.
        player?.isMuted = value
    }

    func monitor(sources: [VideoSource], lowBandwidth: Bool) async {
        guard !sources.isEmpty else { return }
        var index = 0
        var delay = 2
        while !Task.isCancelled {
            let source = sources[index]
            sourceName = source.name
            status = "Connecting to " + source.name
            let relay = source.isRelay ? RelayOptions(url: source.url) : nil
            let options: KSOptions = relay ?? KSOptions()
            if source.isRelay {
                options.formatContextOptions["seekable"] = 0
            } else {
                options.formatContextOptions["rtsp_transport"] = "tcp"
                options.formatContextOptions["timeout"] = 8_000_000
            }
            options.formatContextOptions["rw_timeout"] = 10_000_000
            options.preferredForwardBufferDuration = lowBandwidth ? 3 : 1
            options.maxBufferDuration = lowBandwidth ? 10 : 6
            options.registerRemoteControll = false
            // Let the display check the audio clock every refresh, even for the
            // 15 fps feed. This also lets a live adjustment catch up between frames.
            KSOptions.preferredFrame = false
            let current = KSMEPlayer(url: source.url, options: options)
            let attempt = VideoAttempt()
            current.delegate = attempt
            player = current
            refreshAudioOutput()
            current.isMuted = muted
            current.contentMode = .scaleAspectFit
            if let view = current.view {
                view.frame = surface.bounds
                view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                surface.addSubview(view)
            }
            current.prepareToPlay()
            current.play()

            var position = current.currentPlaybackTime
            var lastProgress = ContinuousClock.now
            var rendered = false
            var previousPixel: AnyObject?
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(1))
                    guard player === current else { break }
                    if let pixel = current.videoOutput?.pixelBuffer, current.loadState == .playable,
                       previousPixel !== pixel || current.currentPlaybackTime != position {
                        if !rendered { print("Market Regime video: first decoded frame through " + source.name) }
                        previousPixel = pixel
                        rendered = true
                        if lastFailure != nil { lastFailure = nil }
                        position = current.currentPlaybackTime
                        lastProgress = .now
                        if status != nil {
                            current.isMuted = muted
                            status = nil
                            delay = 2
                        }
                    }
                    let stalled = lastProgress.duration(to: .now)
                    if current.isReadyToPlay && stalled > .seconds(2) && !attempt.ended {
                        let buffering = "Buffering " + source.name
                        if status != buffering { status = buffering }
                    }
                    if attempt.ended || current.playbackState == .finished || current.playbackState == .stopped ||
                        stalled > .seconds(rendered ? 12 : 22) { break }
                }
            } catch { /* Scene or visibility change. */ }
            if !Task.isCancelled && player === current {
                let report = relay?.input.progress
                let detail = report?.problem ?? attempt.errorText ?? (report.map { $0.bytes > 0 ? "Received " + Format.count($0.bytes / 1024) + " KB; playback stalled" : "No video data received" } ?? "No playback progress")
                lastFailure = source.name + " · " + detail
                print("Market Regime video: " + (lastFailure ?? ""))
            }
            relay?.input.close()
            current.delegate = nil
            current.isMuted = true
            current.shutdown()
            current.view?.removeFromSuperview()
            guard player === current else { return }
            player = nil
            if Task.isCancelled { return }
            index = (index + 1) % sources.count
            if index != 0 { continue }
            status = "Video unavailable · retrying Ethan and the encoder"
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            delay = min(delay * 2, 16)
        }
    }
}

struct VideoSurface: UIViewRepresentable {
    let surface: UIView

    func makeUIView(context: Context) -> UIView { surface }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
