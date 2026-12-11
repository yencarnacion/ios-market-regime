import SwiftUI

struct MarketsScreen: View {
    enum Group: String, CaseIterable { case equities = "Equities", sectors = "Sectors", breadth = "Breadth", indices = "Indices" }
    @ObservedObject var feed: MarketFeed
    let showChart: (String) -> Void
    @State private var group = Group.equities

    var body: some View {
        Page {
            SessionStrip(feed: feed)
            Picker("Market group", selection: $group) {
                ForEach(Group.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if let snap = feed.snapshot {
                switch group {
                case .equities:
                    ForEach(Array(snap.equities.prefix(4))) { q in
                        let history = snap.benchmarkHistory(q)
                        let reading = BenchmarkReading(q, history: history, snapshot: snap, held: feed.state.holdsOldValues)
                        Panel {
                            Button { showChart(q.symbol) } label: {
                                HStack {
                                    VStack(alignment: .leading) { Text(q.symbol).font(.headline); Text(q.name ?? marketName(q.symbol)).font(.caption).foregroundStyle(Ink.muted) }
                                    Spacer()
                                    VStack(alignment: .trailing) {
                                        Text(Format.number(reading.price)).font(.title3.bold().monospacedDigit())
                                        Text(reading.signedChange + "  " + Format.pct(reading.percent)).font(.caption.monospacedDigit()).foregroundStyle(reading.stale ? Ink.muted : movement(reading.percent))
                                    }
                                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Ink.muted)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            SessionLine(history: history).frame(height: 82)
                            if let history {
                                Text(Format.clockDate(history.session.start) + " · " + history.timeRange(completed: snap.showsRegularClose) + " · " + (snap.showsRegularClose ? "Regular close" : "Regular session"))
                                    .font(.caption2).foregroundStyle(Ink.muted)
                            }
                            if let note = reading.note { Text(note).font(.caption).foregroundStyle(Ink.muted) }
                        }
                    }
                    let rest = Array(snap.equities.dropFirst(4))
                    let nasdaq = snap.nasdaqETF.flatMap { q in snap.equities.contains(where: { $0.symbol == q.symbol }) ? nil : q }
                    if !rest.isEmpty || nasdaq != nil {
                        Panel {
                            ForEach((nasdaq.map { [$0] } ?? []) + rest) { q in
                                Button { showChart(q.symbol) } label: { QuoteRow(quote: q, held: feed.state.holdsOldValues) }.buttonStyle(.plain)
                            }
                        }
                    }
                case .sectors: SectorList(snap: snap, held: feed.state.holdsOldValues, showChart: showChart)
                case .breadth: Panel { BreadthPanel(feed: feed) }
                case .indices:
                    VolatilityPanel(feed: feed, snap: snap)
                    Panel { ForEach(snap.indices.filter { $0.symbol != "VIX" }) { QuoteRow(quote: $0, held: feed.state.holdsOldValues) } }
                }
            } else { Text("Waiting for market data").foregroundStyle(Ink.muted) }
        }.navigationTitle("Markets")
    }
}

struct QuoteRow: View {
    let quote: Quote
    let held: Bool
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(quote.symbol).font(.headline)
                Text(quote.name ?? marketName(quote.symbol)).font(.caption).foregroundStyle(Ink.muted)
                if let time = quote.asOf {
                    Text(Format.stale(quote.state, time, held: held) ?? Format.when(time)).font(.caption2).foregroundStyle(Ink.muted)
                }
                if let b = quote.bidAsk { Text("Bid " + Format.number(b.bid) + " · Ask " + Format.number(b.ask) + " · " + b.feed.uppercased() + " · " + Format.when(b.asOf)).font(.caption2).foregroundStyle(Ink.muted) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Format.number(quote.value)).font(.body.monospacedDigit().weight(.medium))
                Text(Format.pct(quote.changePct)).font(.caption.monospacedDigit()).foregroundStyle(held || quote.state != "current" ? Ink.muted : movement(quote.changePct))
            }
        }.frame(minHeight: 44).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct SectorList: View {
    let snap: MarketSnapshot
    let held: Bool
    let showChart: (String) -> Void
    static func ranked(_ sectors: [Quote]) -> [Quote] {
        sectors.sorted { a, b in
            let left = a.state == "current" ? a.changePct : nil
            let right = b.state == "current" ? b.changePct : nil
            if let left, let right, left != right { return left > right }
            if (left != nil) != (right != nil) { return left != nil }
            return a.symbol < b.symbol
        }
    }
    var body: some View {
        let rows = Self.ranked(snap.sectors ?? [])
        let extent = chartExtent(rows.filter { $0.state == "current" }.compactMap(\.changePct).map(abs).max() ?? 0)
        Panel {
            Text("Sector performance").font(.title3.bold())
            Text("Since previous close · SPY " + Format.pct(snap.sectorBenchmark?.changePct)).font(.caption).foregroundStyle(Ink.muted)
            ForEach(rows) { q in
                Divider()
                Button { showChart(q.symbol) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(q.name ?? q.symbol).font(.subheadline.weight(.semibold)); Spacer()
                            Text(Format.pct(q.changePct)).monospacedDigit().foregroundStyle(q.state == "current" && !held ? movement(q.changePct) : Ink.muted)
                        }
                        HStack {
                            Text(q.symbol).font(.caption).frame(width: 36, alignment: .leading)
                            GeometryReader { geo in
                                let mid = geo.size.width / 2
                                Path { p in p.move(to: CGPoint(x: mid, y: 0)); p.addLine(to: CGPoint(x: mid, y: 12)) }.stroke(Ink.muted, lineWidth: 1)
                                if !held, q.state == "current", let change = q.changePct {
                                    let width = mid * min(1, abs(change) / extent)
                                    Rectangle().fill(movement(change)).frame(width: width, height: 5).offset(x: change < 0 ? mid - width : mid, y: 3)
                                }
                            }.frame(height: 12)
                            Text(held || q.state != "current" ? "Held" : (q.vsSPY.map { ($0 >= 0 ? "+" : "") + Format.number($0) + " pp" } ?? "—"))
                                .font(.caption.monospacedDigit()).frame(minWidth: 64, alignment: .trailing)
                        }.foregroundStyle(Ink.muted)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Text(rows.isEmpty ? "Waiting for sector quotes" : "Relative performance in percentage points versus SPY.").font(.caption).foregroundStyle(Ink.muted)
        }
    }
}

struct VolatilityPanel: View {
    @ObservedObject var feed: MarketFeed
    let snap: MarketSnapshot
    var body: some View {
        let q = snap.vix, history = snap.volatilityHistory(feed.vixChart)
        let closed = snap.showsRegularClose
        Panel {
            HStack { Text("Spot volatility").font(.title3.bold()); Spacer(); Text(closed ? "VIX · close" : "VIX").font(.caption.bold()).foregroundStyle(Ink.muted) }
            HStack {
                Text(Format.number(closed ? history?.session.closingValue : q?.value)).font(.title.bold().monospacedDigit())
                Spacer()
                if !closed { Text("5m " + Format.pct(q?.change5mPct) + "   15m " + Format.pct(q?.change15mPct)).font(.caption.monospacedDigit()) }
            }
            SessionLine(history: history).frame(height: 78)
            if let history {
                Text(Format.clockDate(history.session.start) + " · Open " + Format.number(history.session.open) + " · Prior session in white").font(.caption).foregroundStyle(Ink.muted)
            }
            if let note = closed ? snap.laterQuote(q, close: history?.session.end) : Format.stale(q?.state, q?.asOf, held: feed.state.holdsOldValues) {
                Text(note).font(.caption).foregroundStyle(Ink.muted)
            }
        }
    }
}

struct BreadthPanel: View {
    @ObservedObject var feed: MarketFeed
    @State private var showPrior = false
    var body: some View {
        let snap = feed.snapshot
        let current = feed.breadthDay.flatMap { day in snap?.breadthSessionBounds?.end == day.end || (snap?.showsRegularClose == true && snap?.session?.last_close == day.end) ? day : nil }
        let prior = feed.priorBreadthDay.flatMap { day in current.map { day.end < $0.start } == true ? day : nil }
        let old = showPrior && prior != nil
        let day = old ? prior : current
        let points = day?.plotPoints ?? []
        let latest = (old ? nil : snap?.overviewBreadth.flatMap(BreadthPoint.init)) ?? points.last?.point
        let scale = BreadthScale(points: points.map(\.point))
        HStack {
            Text(old ? "Prior session" : (snap?.showsRegularClose == true ? "Last regular session" : "Session breadth")).font(.headline)
            Spacer()
            if prior != nil { Button(old ? "Latest day" : "Prior day") { showPrior.toggle() }.font(.caption.bold()).frame(minHeight: 44) }
        }
        if let latest {
            Text(Format.count(latest.comparedToClose) + " / " + Format.count(day?.universeSize ?? snap?.breadth.universeSize ?? 0) + " stocks · " + Format.when(latest.at)).font(.caption).foregroundStyle(Ink.muted)
        }
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 16) {
            ForEach(BreadthMetric.allCases, id: \.self) { metric in
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric.rawValue).font(.caption.weight(.semibold)).foregroundStyle(Ink.muted)
                    let share = latest.flatMap(metric.share)
                    Text(metric == .vwap ? Format.pct(share.map { $0 * 100 }, 1, signed: false) : (share != nil ? latest.map { Format.count(metric.count($0)) } ?? "—" : "—")).font(.headline.monospacedDigit()).foregroundStyle(metric.tint)
                    BreadthTrace(metric: metric, day: day, samples: points, range: scale.range(for: metric)).frame(height: 42)
                }
            }
        }
        if let day {
            Text(Format.time(day.start) + "–" + Format.time(day.end) + " ET · % of eligible stocks" + (points.contains(where: \.estimated) ? " · includes 5-min estimates" : "")).font(.caption2).foregroundStyle(Ink.muted)
        }
    }
}

