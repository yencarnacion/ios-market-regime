import SwiftUI

struct PhoneChart: View {
    let address: String
    @Binding var ticker: String
    let active: Bool
    let path: MarketPath?
    @State private var editing = false
    @State private var draft = ""
    @FocusState private var focused: Bool
    private var symbol: String { draft.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
    private var valid: Bool { symbol.range(of: #"^[A-Z0-9][A-Z0-9.\-]{0,19}$"#, options: .regularExpression) != nil }

    var body: some View {
        Group {
            if address.isEmpty {
                ContentUnavailableView("Chart needs a live connection", systemImage: "waveform.path.ecg",
                                       description: Text("Connect to Ethan in Settings to see one-minute candles and individual trades."))
            } else {
                StreamingChart(address: address, ticker: ticker, active: active, path: path)
                    .id(address + "|" + ticker)
            }
        }.navigationTitle(ticker).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { draft = ticker; editing = true } label: { Label("Change ticker", systemImage: "magnifyingglass") }
        }
        .sheet(isPresented: $editing) {
            NavigationStack {
                Form {
                    TextField("Stock or ETF symbol", text: $draft)
                        .autocorrectionDisabled().textInputAutocapitalization(.characters).focused($focused)
                        .submitLabel(.go).onSubmit(apply)
                    Button("Show chart", action: apply).disabled(!valid)
                }.navigationTitle("Change ticker").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = false } } }
                .onAppear { focused = true }
            }.presentationDetents([.medium])
        }
    }
    private func apply() { guard valid else { return }; ticker = symbol; editing = false }
}

private struct StreamingChart: View {
    let address, ticker: String
    let active: Bool
    let path: MarketPath?
    @StateObject private var model = TickerChartFeed()
    @StateObject private var tape = LiveTapeFeed()
    @AppStorage("chartMinutes") private var minutes = 60
    @AppStorage("liveVideoEnabled") private var videoEnabled = true
    @AppStorage("liveVideoMuted") private var videoMuted = true
    @Environment(\.verticalSizeClass) private var vertical

    var body: some View {
        Page {
            if path?.reachable == false { Label("Offline · waiting for network", systemImage: "wifi.slash").foregroundStyle(Ink.amber) }
            if let f = model.frame {
                HStack(alignment: .firstTextBaseline) {
                    Text(tickerPrice(f.last)).font(.largeTitle.weight(.semibold).monospacedDigit())
                    Text(Format.pct(f.change)).font(.headline.monospacedDigit()).foregroundStyle(movement(f.change))
                    Spacer()
                    Text(f.feed.uppercased()).font(.caption.bold()).foregroundStyle(Ink.muted)
                }
                HStack {
                    Text("vs previous close")
                    Spacer()
                    Text(f.lastAt.map(Format.when) ?? "Trade time unavailable")
                }.font(.caption).foregroundStyle(Ink.muted)
                if !model.status.isEmpty { Text(model.status).font(.footnote).foregroundStyle(Ink.amber) }
                Panel {
                    LevelOne(book: model.book)
                    Divider()
                    Picker("Chart window", selection: $minutes) {
                        ForEach([30, 60, 120], id: \.self) { Text("\($0) min").tag($0) }
                    }.pickerStyle(.segmented)
                    CandlePlot(points: f.points, wicks: model.wicks, minutes: minutes, clock: f.asOf, minuteVolume: f.minuteVolume)
                        .frame(height: vertical == .compact ? 230 : 280)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { studies }
                        VStack(alignment: .leading, spacing: 4) { studies }
                    }.font(.caption2.weight(.semibold))
                    Text("1m candles · VWAP from " + Format.when(f.anchor)).font(.caption).foregroundStyle(Ink.muted)
                    Text("⊕ Bull wick   ◇− Bear wick   ·   Hollow up / filled down").font(.caption2).foregroundStyle(Ink.muted)
                }
                Panel {
                    SessionRange(frame: f)
                }
                Panel {
                    TapeRows(live: tape, frame: f, sound: model.sound)
                    Divider()
                    HStack {
                        Stat(name: "Volume since 4 AM ET", value: f.volume.map(Format.count) ?? "—")
                        Stat(name: "Current minute volume", value: f.minuteVolume.map(Format.count) ?? "—")
                    }
                }
                if videoEnabled {
                    Button { videoMuted.toggle() } label: {
                        Label(videoMuted ? "Unmute live video" : "Mute live video", systemImage: videoMuted ? "speaker.slash" : "speaker.wave.2")
                    }.frame(minHeight: 44)
                }
            } else {
                if model.status.isEmpty || model.status.hasPrefix("Loading") { ProgressView().frame(maxWidth: .infinity) }
                Text(model.status.isEmpty ? "Waiting for chart" : model.status).foregroundStyle(Ink.muted)
            }
        }
        .task(id: StreamSession(active: active, path: path)) { await model.monitor(address, ticker: ticker, active: active) }
        .task(id: StreamSession(active: active && model.frame != nil, path: path)) {
            guard active, model.frame != nil else { return }
            await tape.monitor(address: address, ticker: ticker, active: true, sound: model.sound, receive: model.receive)
        }
    }
    private struct StreamSession: Equatable { let active: Bool; let path: MarketPath? }
    @ViewBuilder private var studies: some View {
        Text("SMA 9").foregroundStyle(StudyColor.fast)
        Text("SMA 20").foregroundStyle(StudyColor.slow)
        Text("BB 20, 2").foregroundStyle(.white)
        Text("VWAP").foregroundStyle(StudyColor.vwap)
    }
}

struct LevelOne: View {
    @ObservedObject var book: ChartBook
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TimelineView(.periodic(from: .now, by: 5)) { clock in
            let quote = book.quote
            let held = quote.map { clock.date.timeIntervalSince($0.t) > 30 } ?? false
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                side("Bid", quote?.bp, quote?.bs)
                side("Ask", quote?.ap, quote?.as)
                cell("Spread", value: quote?.spread.map { "$" + price($0) } ?? "—",
                     detail: held ? "Held" : "Bid–ask")
            }
        }
    }

    private func price(_ p: Double) -> String {
        Format.number(p, abs(p * 100 - (p * 100).rounded()) > 0.000001 ? 4 : 2)
    }

    private func side(_ name: String, _ priceValue: Double?, _ shares: Int?) -> some View {
        let value = priceValue.flatMap { $0 > 0 ? price($0) : nil } ?? "—"
        let size = shares.flatMap { value == "—" ? nil : Format.count($0) } ?? "—"
        return cell(name, value: value, detail: size + " sh")
    }

    private func cell(_ title: String, value: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(Ink.muted)
            Text(value).font(.subheadline.weight(.semibold).monospacedDigit())
            Text(detail).font(.caption.monospacedDigit()).foregroundStyle(Ink.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct SessionRange: View {
    let frame: TickerFrame
    var body: some View {
        let upward = (frame.rangeLast ?? 0) >= (frame.previousClose ?? 0)
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("Session range").font(.headline); Spacer(); Text(frame.day).font(.caption).foregroundStyle(Ink.muted) }
            HStack { Text("Low " + tickerPrice(frame.low)); Spacer(); Text("High " + tickerPrice(frame.high)) }.font(.caption.monospacedDigit())
            GeometryReader { g in
                let mid = g.size.height / 2, w = max(0, g.size.width - 12)
                if let low = frame.low, let high = frame.high, high >= low {
                    let x = { (v: Double) in 6 + w * (high > low ? min(1, max(0, (v - low) / (high - low))) : 0.5) }
                    Capsule().fill(Ink.border).frame(height: 4).position(x: g.size.width / 2, y: mid)
                    if let last = frame.rangeLast, let prior = frame.previousClose {
                        Capsule().fill(upward ? Ink.mint : Ink.coral).frame(width: abs(x(last) - x(prior)), height: 4).position(x: (x(last) + x(prior)) / 2, y: mid)
                    }
                    if let prior = frame.previousClose { Rectangle().fill(Ink.paper).frame(width: 2, height: 16).position(x: x(prior), y: mid) }
                    if let last = frame.rangeLast { Circle().fill(upward ? Ink.mint : Ink.coral).frame(width: 9).position(x: x(last), y: mid) }
                }
            }.frame(height: 18)
            HStack { Text("│ Prior close " + tickerPrice(frame.previousClose)); Spacer(); Text((frame.regularClose == nil ? "● Latest " : "● Close ") + tickerPrice(frame.rangeLast)) }.font(.caption.monospacedDigit())
        }
    }
}

private struct TapeRows: View {
    @ObservedObject var live: LiveTapeFeed
    let frame: TickerFrame
    @ObservedObject var sound: PrintSound
    private static let time: DateFormatter = {
        let f = DateFormatter(); f.locale = Format.locale; f.timeZone = SessionChart.easternCalendar.timeZone; f.dateFormat = "HH:mm:ss.SSS"; return f
    }()
    var body: some View {
        HStack {
            VStack(alignment: .leading) { Text("Time & Sales").font(.headline); Text(live.status).font(.caption).foregroundStyle(Ink.muted) }
            Spacer()
            Button(action: sound.toggle) {
                Label(sound.isEnabled ? "On" : "Muted", systemImage: sound.isEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
            }.font(.subheadline.bold()).frame(minHeight: 44).accessibilityLabel(sound.isEnabled ? "Mute tape" : "Enable tape sound")
        }
        let older = live.prints.last.map { cutoff in frame.prints.filter { $0.t < cutoff.t } } ?? frame.prints
        let rows = (live.prints + older).prefix(10)
        HStack { Text("Time ET"); Spacer(); Text("Price"); Text("Shares").frame(width: 60, alignment: .trailing) }.font(.caption).foregroundStyle(Ink.muted)
        ForEach(Array(rows.enumerated()), id: \.offset) { _, p in
            let style = (TapePosition(rawValue: p.quoteClass ?? "") ?? .unknown).style
            HStack {
                Text(Self.time.string(from: p.t)); Spacer()
                Text(style.label).accessibilityLabel(style.spoken)
                Text(tickerPrice(p.p)); Text(Format.count(p.s)).frame(width: 60, alignment: .trailing)
            }.font(.caption.monospacedDigit()).foregroundStyle(style.color)
        }
        if rows.isEmpty { Text("Waiting for trades").font(.caption).foregroundStyle(Ink.muted) }
    }
}

