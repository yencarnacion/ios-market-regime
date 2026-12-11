import CoreMedia
import UIKit
import KSPlayer
import XCTest
@testable import MarketRegime

final class MobileConnectionTests: XCTestCase {
    func testRouteOrderAndVideoQuality() throws {
        let lan = "10.17.17.98:8080", remote = "100.78.175.109:8080"
        let local = try ServerEndpoint(lan), peer = try ServerEndpoint(remote)
        var path = MarketPath()
        XCTAssertEqual(path.endpoints(lan: lan, netBird: remote), [local, peer])
        XCTAssertFalse(VideoMode.automatic.lowBandwidth(on: path, viaNetBird: false))
        XCTAssertTrue(VideoMode.automatic.lowBandwidth(on: path, viaNetBird: true))
        path.constrained = true
        XCTAssertTrue(VideoMode.automatic.lowBandwidth(on: path, viaNetBird: false))
        path.mobile = true
        XCTAssertEqual(path.endpoints(lan: lan, netBird: remote), [peer, local])
        XCTAssertEqual(path.endpoints(lan: lan, netBird: ""), [local])
        XCTAssertEqual(path.endpoints(lan: lan, netBird: local.http.absoluteString), [local])
        XCTAssertFalse(VideoMode.main.lowBandwidth(on: path, viaNetBird: true))
    }

    @MainActor func testLipSyncCalibrationIsBoundedAndSavedPerOutput() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let video = LiveVideo(defaults: defaults)
        video.selectAudioOutput("speaker")
        XCTAssertEqual(video.audioDelayMS, 50)
        video.setAudioDelay(5_000)
        XCTAssertEqual(video.audioDelayMS, 500)
        video.selectAudioOutput("headphones")
        XCTAssertEqual(video.audioDelayMS, 0)
        video.setAudioDelay(-5_000)
        XCTAssertEqual(video.audioDelayMS, -500)
        video.selectAudioOutput("speaker")
        XCTAssertEqual(video.audioDelayMS, 500)
        video.setAudioDelay(0)
        let restored = LiveVideo(defaults: defaults)
        restored.selectAudioOutput("speaker")
        XCTAssertEqual(restored.audioDelayMS, 0)
        restored.selectAudioOutput("headphones")
        XCTAssertEqual(restored.audioDelayMS, -500)
    }

    @MainActor func testPhysicalRelayPlayback() async throws {
        guard let peer = ProcessInfo.processInfo.environment["MARKET_IPHONE_NETBIRD_URL"] else { throw XCTSkip("Requires the live Ethan relay.") }
        let source = VideoSource.candidates(server: peer, lowBandwidth: true, relayFirst: true)[0]
        try await checkLiveLipSync(source: source, lowBandwidth: true)
    }

    @MainActor func testLiveLipSyncOnLAN() async throws {
        guard let server = ProcessInfo.processInfo.environment["MARKET_IPHONE_LIVE_URL"] else { throw XCTSkip("Requires the LAN encoder.") }
        let source = VideoSource.candidates(server: server, lowBandwidth: false, relayFirst: false)[0]
        try await checkLiveLipSync(source: source, lowBandwidth: false)
    }

    @MainActor private func checkLiveLipSync(source: VideoSource, lowBandwidth: Bool) async throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let video = LiveVideo(defaults: defaults)
        video.surface.frame = CGRect(x: 0, y: 80, width: 240, height: 135)
        window.addSubview(video.surface)
        let run = Task { await video.monitor(sources: [source], lowBandwidth: lowBandwidth) }
        defer { run.cancel(); video.surface.removeFromSuperview() }
        let start = ContinuousClock.now
        while video.status != nil, start.duration(to: .now) < .seconds(35), video.lastFailure == nil {
            try await Task.sleep(for: .milliseconds(200))
        }
        guard video.status == nil else { XCTFail(video.lastFailure ?? video.status ?? "No video"); return }
        let output = try XCTUnwrap(video.surface.subviews.compactMap { $0 as? MetalPlayView }.first)
        let item = try XCTUnwrap(output.renderSource as? MEPlayerItem)
        let probe = PictureTimingProbe(item: item)
        output.renderSource = probe
        defer { output.renderSource = item }

        func sample(_ delay: Int) async throws -> Double {
            video.setAudioDelay(delay)
            XCTAssertEqual(output.options.videoDelay, -Double(delay) / 1_000, accuracy: 0.0001)
            try await Task.sleep(for: .seconds(2))
            probe.differences.removeAll(keepingCapacity: true)
            try await Task.sleep(for: .seconds(2))
            XCTAssertNil(video.status, video.lastFailure ?? "Stopped during a timing change")
            let sorted = probe.differences.sorted()
            XCTAssertGreaterThan(sorted.count, 10)
            return try XCTUnwrap(sorted.dropFirst(sorted.count / 2).first)
        }

        let baseline = try await sample(0)
        let laterSpeech = try await sample(150)
        let earlierSpeech = try await sample(-150)
        let restored = try await sample(0)
        // Stream origins can differ. Compare changes in picture PTS versus the
        // playing media clock at presentation, with a frame of sampling tolerance.
        let tolerance = lowBandwidth ? 0.080 : 0.045
        print("Lip sync through " + source.name + ", measured picture shifts (ms): " +
              [laterSpeech, earlierSpeech, restored].map { String(Int((($0 - baseline) * 1_000).rounded())) }.joined(separator: ", "))
        XCTAssertEqual(laterSpeech - baseline, 0.150, accuracy: tolerance)
        XCTAssertEqual(earlierSpeech - baseline, -0.150, accuracy: tolerance)
        XCTAssertEqual(restored - baseline, 0, accuracy: tolerance)
        XCTAssertEqual(video.sourceName, source.name)
    }

    @MainActor func testLiveFallbackReceivesSuccessiveNetBirdHeartbeats() async throws {
        guard let peer = ProcessInfo.processInfo.environment["MARKET_IPHONE_NETBIRD_URL"] else { throw XCTSkip("Set TEST_RUNNER_MARKET_IPHONE_NETBIRD_URL for the live failover check.") }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let feed = MarketFeed(defaults: defaults)
        try feed.connect("127.0.0.1:1", netBird: peer)
        let run = Task { await feed.monitor(active: true) }
        defer { run.cancel() }
        var first: Date?
        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline {
            if feed.state == .receiving, feed.viaNetBird, let now = feed.snapshot?.generatedAt {
                if let first, now > first { XCTAssertLessThan(abs(now.timeIntervalSinceNow), 12); return }
                first = now
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        XCTFail("Expected two fresh frames through the alternate NetBird endpoint, state was \(feed.state.label).")
    }
}


// Installed only on the test player's picture output. Audio continues to use the
// original source, so its clock provides an independent reference for each frame.
private final class PictureTimingProbe: OutputRenderSourceDelegate {
    let item: MEPlayerItem
    var differences: [Double] = []

    init(item: MEPlayerItem) { self.item = item }

    func getVideoOutputRender(force: Bool) -> VideoVTBFrame? { item.getVideoOutputRender(force: force) }
    func getAudioOutputRender() -> AudioFrame? { item.getAudioOutputRender() }
    func setAudio(time: CMTime, position: Int64) { item.setAudio(time: time, position: position) }
    func setVideo(time: CMTime, position: Int64) {
        differences.append(time.seconds - item.currentPlaybackTime)
        item.setVideo(time: time, position: position)
    }
}
