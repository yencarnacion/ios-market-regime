import SwiftUI
import AVFAudio

@main
struct MarketRegimeApp: App {
    var body: some Scene { WindowGroup { Dashboard() } }
}

enum DeskTab: Hashable { case overview, markets, chart, settings }

struct Dashboard: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var feed = MarketFeed()
    @StateObject private var network = NetworkObserver()
    @AppStorage("mobileVideoMode") private var videoMode = VideoMode.automatic
    @StateObject private var video = LiveVideo()
    @StateObject private var speech = RegimeSpeech()
    @AppStorage("liveVideoEnabled") private var videoEnabled = true
    @AppStorage("liveVideoMuted") private var videoMuted = true
    @AppStorage("speakRegime") private var voice = true
    @AppStorage("chartTicker") private var ticker = "SPY"
    @State private var tab = DeskTab.overview

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                OverviewScreen(feed: feed, video: video, muted: $videoMuted, visible: tab == .overview && phase == .active, videoEnabled: videoEnabled, showChart: openChart)
            }.tabItem { Label("Overview", systemImage: "rectangle.grid.2x2") }.tag(DeskTab.overview)
            NavigationStack {
                MarketsScreen(feed: feed, showChart: openChart)
            }.tabItem { Label("Markets", systemImage: "chart.bar.xaxis") }.tag(DeskTab.markets)
            NavigationStack {
                PhoneChart(address: feed.address, ticker: $ticker, active: tab == .chart && phase == .active && network.path?.reachable == true, path: network.path)
            }.tabItem { Label("Chart", systemImage: "chart.xyaxis.line") }.tag(DeskTab.chart)
            NavigationStack {
                SettingsScreen(feed: feed, speech: speech, videoMuted: $videoMuted)
            }.tabItem { Label("Settings", systemImage: "gearshape") }.tag(DeskTab.settings)
        }
        .tint(Ink.mint)
        .preferredColorScheme(.dark)
        .environment(\.timeZone, SessionChart.easternCalendar.timeZone)
        .overlay { MarketAlertCue(alert: speech.playingAlert) }
        .task(id: Connection(active: phase == .active, revision: feed.revision, path: network.path)) {
            guard let path = network.path else { return }
            await feed.monitor(active: phase == .active, path: path)
        }
        .task(id: VoiceUpdate(active: phase == .active && voice && feed.state == .receiving, address: feed.address,
                              event: feed.snapshot?.announcement?.id, vix: feed.snapshot?.vix?.asOf, state: feed.snapshot?.vix?.state)) {
            await speech.observe(feed.snapshot?.announcement, vix: feed.snapshot?.vix,
                                 active: phase == .active && voice && feed.state == .receiving, address: feed.address)
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            video.refreshAudioOutput()
        }
        .onChange(of: videoMuted, initial: true) { _, value in video.setMuted(value) }
        .task(id: VideoRun(active: wantsVideo, path: network.path, low: lowVideo, sources: videoSources)) {
            if wantsVideo { await video.monitor(sources: videoSources, lowBandwidth: lowVideo) }
        }
    }

    private func openChart(_ symbol: String) { ticker = symbol; tab = .chart }
    private var wantsVideo: Bool {
        phase == .active && network.path?.reachable == true && videoEnabled && !feed.address.isEmpty && (tab == .overview || !videoMuted)
    }
    private var lowVideo: Bool { videoMode.lowBandwidth(on: network.path ?? MarketPath(), viaNetBird: feed.viaNetBird) }
    private var videoSources: [VideoSource] {
        VideoSource.candidates(server: feed.address, lowBandwidth: lowVideo,
                               relayFirst: feed.viaNetBird || network.path?.mobile == true)
    }
    private struct VideoRun: Equatable { let active: Bool; let path: MarketPath?; let low: Bool; let sources: [VideoSource] }
    private struct Connection: Equatable { let active: Bool; let revision: Int; let path: MarketPath? }
    private struct VoiceUpdate: Equatable { let active: Bool; let address: String; let event: String?; let vix: Date?; let state: String? }
}

struct Panel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading).padding(15)
            .background(Ink.panel, in: RoundedRectangle(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Ink.border, lineWidth: 0.75) }
    }
}

struct Page<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: 720).padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: .infinity)
        }.background(Ink.background.ignoresSafeArea())
    }
}

struct SessionStrip: View {
    @ObservedObject var feed: MarketFeed
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle().fill(feed.state == .receiving ? Ink.mint : Ink.amber).frame(width: 7, height: 7)
                    Text(feed.state.label).font(.caption.weight(.semibold))
                }
                Text(feed.snapshot?.session?.displayPhase ?? "Session pending").font(.caption).foregroundStyle(Ink.muted)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                Text(Format.clockTime(tick.date) + " ET").font(.callout.monospacedDigit().weight(.semibold))
                    .accessibilityLabel("New York time " + Format.clockTime(tick.date))
            }
        }.padding(.horizontal, 2)
    }
}

struct Stat: View {
    let name, value: String
    var color = Ink.paper
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(Ink.muted)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(color)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

