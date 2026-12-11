import SwiftUI

struct OverviewScreen: View {
    @ObservedObject var feed: MarketFeed
    @ObservedObject var video: LiveVideo
    @Binding var muted: Bool
    let visible, videoEnabled: Bool
    let showChart: (String) -> Void
    @AppStorage("rotateOverview") private var rotate = true
    @AppStorage("rotationSeconds") private var interval = 15
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var card = 0
    @State private var showingDetail = false
    private let titles = ["Benchmarks", "Sectors", "Breadth"]

    var body: some View {
        Page {
            SessionStrip(feed: feed)
            if let snap = feed.snapshot {
                NavigationLink {
                    RegimeDetail(feed: feed).onAppear { showingDetail = true }.onDisappear { showingDetail = false }
                } label: {
                    RegimeSummary(snap: snap, held: feed.state.holdsOldValues)
                }.buttonStyle(.plain).accessibilityIdentifier("openRegime")
                Panel {
                    HStack {
                        Text(titles[card]).font(.title3.bold())
                        Spacer()
                        Button { cycle(-1) } label: { Image(systemName: "chevron.left") }.accessibilityLabel("Previous card")
                        Button { rotate.toggle() } label: { Image(systemName: rotate ? "pause.fill" : "play.fill") }
                            .accessibilityLabel(rotate ? "Hold overview" : "Resume rotation")
                        Button { cycle(1) } label: { Image(systemName: "chevron.right") }.accessibilityLabel("Next card")
                    }.buttonStyle(CardControl())
                    // Size the rotation area to its tallest card at the current width and text size.
                    ZStack(alignment: .topLeading) {
                        cardPage(0) {
                            ForEach(snap.equities.prefix(4)) { q in
                                let h = snap.benchmarkHistory(q)
                                let r = BenchmarkReading(q, history: h, snapshot: snap, held: feed.state.holdsOldValues)
                                Button { showChart(q.symbol) } label: {
                                    HStack(spacing: 10) {
                                        Text(q.symbol).font(.headline).frame(minWidth: 42, alignment: .leading)
                                        SessionLine(history: h, compact: true).frame(height: 34)
                                        VStack(alignment: .trailing) {
                                            Text(Format.number(r.price)).monospacedDigit()
                                            Text(Format.pct(r.percent)).font(.caption.monospacedDigit()).foregroundStyle(r.stale ? Ink.muted : movement(r.percent))
                                        }.frame(minWidth: 76, alignment: .trailing)
                                    }.contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                        cardPage(1) {
                            OverviewSectors(quotes: snap.sectors ?? [], held: feed.state.holdsOldValues, showChart: showChart)
                        }
                        cardPage(2) {
                            BreadthPanel(feed: feed)
                        }
                    }
                }
                VolatilityPanel(feed: feed, snap: snap)
            } else {
                ContentUnavailableView("Waiting for Ethan", systemImage: "antenna.radiowaves.left.and.right",
                                       description: Text("Check the connection in Settings."))
            }
            if videoEnabled && !feed.address.isEmpty {
                Panel {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Live video").font(.title3.bold())
                            Text(video.sourceName.isEmpty ? "Connecting" : video.sourceName).font(.caption).foregroundStyle(Ink.muted)
                        }
                        Spacer()
                        Button { muted.toggle() } label: {
                            Label(muted ? "Unmute" : "Mute", systemImage: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        }.frame(minHeight: 44).accessibilityLabel(muted ? "Unmute video" : "Mute video")
                    }
                    Color.black.aspectRatio(16 / 9, contentMode: .fit)
                        .overlay { VideoSurface(surface: video.surface).allowsHitTesting(false) }
                        .overlay { if let status = video.status { Text(status).font(.caption).padding(6).background(.black.opacity(0.8)) } }
                        .overlay(alignment: .bottomLeading) {
                            if let failure = video.lastFailure {
                                Text(failure).font(.caption).padding(6)
                                    .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 5))
                                    .padding(6)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(video.status ?? "Live video playing")
                        .accessibilityValue([video.sourceName, video.lastFailure].compactMap { $0 }.joined(separator: ", "))
                        .accessibilityIdentifier("liveVideoSurface")
                    LipSyncControls(video: video)
                }
            }
        }.navigationTitle("Market Regime")
        .task(id: RotationRun(enabled: visible && rotate && !voiceOver && !showingDetail && feed.state == .receiving, card: card, seconds: interval)) {
            guard visible && rotate && !voiceOver && !showingDetail && feed.state == .receiving else { return }
            do { try await Task.sleep(for: .seconds(max(1, interval))); cycle(1) } catch {}
        }
    }

    private func cardPage<Content: View>(_ index: Int, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(card == index ? 1 : 0)
            .allowsHitTesting(card == index)
            .accessibilityHidden(card != index)
    }

    private func cycle(_ delta: Int) { card = (card + delta + titles.count) % titles.count }
    private struct RotationRun: Equatable { let enabled: Bool; let card, seconds: Int }
    private struct CardControl: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.subheadline.weight(.semibold)).foregroundStyle(Ink.mint)
                .frame(minWidth: 38, minHeight: 44).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.5 : 1)
        }
    }
}

private struct LipSyncControls: View {
    @ObservedObject var video: LiveVideo
    @State private var expanded = false

    private var timing: String {
        let ms = video.audioDelayMS
        if ms == 0 { return "No adjustment" }
        return "Audio " + String(abs(ms)) + (ms > 0 ? " ms later" : " ms earlier")
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 6) {
                Text("While watching someone speak, tap what you notice. Each tap adjusts timing by 50 ms for this audio output.")
                    .font(.footnote).foregroundStyle(Ink.muted)
                ViewThatFits(in: .horizontal) {
                    HStack { adjustments }
                    VStack(alignment: .leading) { adjustments }
                }
                .buttonStyle(.bordered).controlSize(.large)
                Button("Reset to zero") { video.setAudioDelay(0) }
                    .font(.footnote).frame(minHeight: 44).disabled(video.audioDelayMS == 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Lip sync").font(.subheadline.weight(.semibold))
                Text(timing).font(.caption.monospacedDigit()).foregroundStyle(Ink.muted)
            }.frame(minHeight: 44)
        }
    }

    @ViewBuilder private var adjustments: some View {
        Button("Sound is early") { video.setAudioDelay(video.audioDelayMS + LiveVideo.lipSyncStep) }
            .disabled(video.audioDelayMS >= LiveVideo.lipSyncLimit)
            .accessibilityHint("Moves speech later relative to the picture")
        Button("Sound is late") { video.setAudioDelay(video.audioDelayMS - LiveVideo.lipSyncStep) }
            .disabled(video.audioDelayMS <= -LiveVideo.lipSyncLimit)
            .accessibilityHint("Moves speech earlier relative to the picture")
    }
}

private struct OverviewSectors: View {
    let quotes: [Quote]
    let held: Bool
    let showChart: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let rows = SectorList.ranked(quotes)
        if rows.isEmpty {
            Text("Waiting for sector prices").foregroundStyle(Ink.muted)
        } else {
            HStack {
                Text("Change since previous close")
                Spacer()
                if rows.contains(where: isHeld) { Label("Held", systemImage: "clock") }
            }.font(.caption).foregroundStyle(Ink.muted)
            let column = typeSize >= .xxLarge ? GridItem(.flexible()) : GridItem(.adaptive(minimum: 138), spacing: 8)
            LazyVGrid(columns: [column], alignment: .leading, spacing: 6) {
                ForEach(rows) { quote in
                    let name = quote.name ?? quote.symbol
                    let change = Format.pct(quote.changePct)
                    let heldQuote = isHeld(quote)
                    Button { showChart(quote.symbol) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 3) {
                                Text(quote.symbol).fontWeight(.semibold)
                                Spacer(minLength: 2)
                                if heldQuote { Image(systemName: "clock").font(.caption2) }
                                Text(change).monospacedDigit()
                                    .foregroundStyle(heldQuote || quote.changePct == nil ? Ink.muted : movement(quote.changePct))
                            }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.8)
                            Text(name).font(.caption).foregroundStyle(Ink.muted)
                                .lineLimit(2, reservesSpace: true)
                        }
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .background(Ink.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(name), \(quote.symbol)")
                    .accessibilityValue(quote.changePct == nil ? "Unavailable" : (heldQuote ? "Held, " : "") + change)
                }
            }
        }
    }

    private func isHeld(_ quote: Quote) -> Bool {
        quote.changePct != nil && (held || quote.state != "current")
    }
}

struct RegimeSummary: View {
    let snap: MarketSnapshot
    let held: Bool
    var body: some View {
        let closed = snap.session?.phase == "closed"
        let reading = closed ? snap.lastSession?.regime : snap.regime
        let usable = (closed || !held) && ["limited", "supported"].contains(reading?.quality ?? "")
        let bias = usable ? reading?.bias : nil
        let color = bias == "bullish" ? Ink.mint : bias == "bearish" ? Ink.coral : Ink.amber
        Panel {
            HStack {
                Text(closed ? "Last regular bias" : "Equity bias").font(.subheadline.weight(.semibold)).foregroundStyle(Ink.muted)
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Ink.muted).accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(bias?.capitalized ?? "Unrated").font(.system(.largeTitle, design: .rounded, weight: .bold)).foregroundStyle(color)
                Spacer()
                if let r = reading { Text((held && !closed ? "Held" : r.quality.capitalized)).font(.caption).foregroundStyle(Ink.muted) }
            }
            Divider()
            HStack {
                Stat(name: "Breakouts", value: usable ? reading?.breakouts.capitalized ?? "Unrated" : "Unrated")
                Stat(name: "Revert to VWAP", value: usable ? reading?.reversion.capitalized ?? "Unrated" : "Unrated")
            }
        }
    }
}

struct RegimeDetail: View {
    @ObservedObject var feed: MarketFeed
    var body: some View {
        Page {
            SessionStrip(feed: feed)
            if let snap = feed.snapshot {
                let closed = snap.session?.phase == "closed"
                let read = closed ? snap.lastSession?.regime : snap.regime
                RegimeSummary(snap: snap, held: feed.state.holdsOldValues)
                if let read {
                    Panel {
                        Text("Evidence").font(.headline)
                        ForEach(Array(read.reasons.enumerated()), id: \.offset) { _, reason in Text(reason).font(.subheadline) }
                        if let at = read.as_of { Text(Format.when(at)).font(.caption).foregroundStyle(Ink.muted) }
                    }
                }
                if !closed, let chart = snap.phaseChart {
                    Panel {
                        Text("SPY · current phase").font(.headline)
                        TapeLine(samples: chart.closes).frame(height: 78)
                        HStack { Text(Format.time(chart.start)); Spacer(); Text(Format.time(chart.through) + " ET") }.font(.caption).foregroundStyle(Ink.muted)
                        if let t = read?.tape { HStack { Stat(name: "Price", value: Format.number(t.price)); Stat(name: "VWAP", value: Format.number(t.vwap)); Stat(name: "Phase low", value: Format.number(t.phase_low > 0 ? t.phase_low : nil)) } }
                    }
                }
                if snap.session?.phase == "regular", let p = snap.pressure, let last = p.last {
                    Panel {
                        Text("Sampled tick pressure").font(.headline)
                        TapeLine(samples: p.map { Double($0.net) }, signed: true).frame(height: 68)
                        Text("\(last.net) net · \(last.compared) compared · " + Format.time(last.at) + " ET").font(.caption).foregroundStyle(Ink.muted)
                    }
                }
                if let review = snap.lastSession, closed {
                    Panel {
                        Text("Last regular close").font(.headline)
                        Text(Format.when(review.close))
                        HStack { Stat(name: "SPY", value: Format.pct(review.spy_pct)); Stat(name: "QQQ", value: Format.pct(review.qqq_pct)) }
                    }
                }
                if let rows = snap.macro, !rows.isEmpty {
                    Panel {
                        Text("Macro indicators").font(.headline)
                        ForEach(rows) { q in QuoteRow(quote: q, held: feed.state.holdsOldValues) }
                    }
                }
                if let o = read?.outcomes {
                    Panel {
                        Text("SPY targets reached within 15 min").font(.headline)
                        HStack { Stat(name: "Breakouts", value: "\(o.breakouts.hits) / \(o.breakouts.trials)"); Stat(name: "Low to VWAP", value: "\(o.reversions.hits) / \(o.reversions.trials)") }
                    }
                }
                if let next = snap.session?.next_open { Text("Next regular open · " + Format.when(next)).font(.footnote).foregroundStyle(Ink.muted) }
            }
        }.navigationTitle("Regime").navigationBarTitleDisplayMode(.inline)
    }
}

