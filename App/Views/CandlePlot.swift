import SwiftUI

func tickerPrice(_ value: Double?) -> String {
    Format.number(value, (value ?? 1) < 1 ? 4 : 2)
}

enum StudyColor {
    static let bullWick = Color(red: 1, green: 0.95, blue: 0.23)
    static let bearWick = Color(red: 0.72, green: 0.48, blue: 1)
    static let fast = Color(red: 1, green: 0.42, blue: 0.44)
    static let slow = Color(red: 0.35, green: 0.70, blue: 1)
    static let vwap = Color(red: 1, green: 0.86, blue: 0.25)
    static let up = Color(red: 0.29, green: 0.87, blue: 0.81)
    static let down = Color(red: 1, green: 0.62, blue: 0.32)
}

enum TapePosition: String {
    case below, bid, mid, ask, above, unknown
    var style: (label: String, spoken: String, color: Color) {
        switch self {
        case .below: return ("<B", "Below bid", Color(red: 242/255, green: 75/255, blue: 216/255))
        case .bid: return ("B", "At bid", Color(red: 1, green: 77/255, blue: 94/255))
        case .mid: return ("M", "Between bid and ask", Color(red: 242/255, green: 245/255, blue: 247/255))
        case .ask: return ("A", "At ask", Color(red: 34/255, green: 212/255, blue: 154/255))
        case .above: return (">A", "Above ask", Color(red: 1, green: 212/255, blue: 71/255))
        case .unknown: return ("—", "Quote unavailable", Ink.muted)
        }
    }
}

struct CandlePlot: View {
    let points: [TickerFrame.Candle]
    let wicks: [Int64: ImbalanceWick]
    let minutes: Int
    let clock: Date
    let minuteVolume: Int?

    private var latestWickDescription: String {
        let end = max(points.last?.t ?? clock, (minuteVolume ?? 0) > 0 ? clock : .distantPast)
        let first = Int64(end.timeIntervalSince1970) / 60 * 60 - Int64(minutes - 1) * 60
        for bar in points.reversed() {
            let minute = Int64(bar.t.timeIntervalSince1970)
            if minute < first { break }
            if let wick = wicks[minute] {
                let direction = wick.bullish ? "Bullish" : "Bearish"
                return ", " + direction + " imbalance wick at " + Format.time(bar.t) + ", open " + tickerPrice(wick.open)
                    + ", extreme " + tickerPrice(wick.extreme)
            }
        }
        return ""
    }

    var body: some View {
        Canvas { ctx, size in
            let currentMinute = Date(timeIntervalSince1970: floor(clock.timeIntervalSince1970 / 60) * 60)
            let volumeOnly = (minuteVolume ?? 0) > 0 && currentMinute > (points.last?.t ?? .distantPast)
            guard let end = volumeOnly ? currentMinute : points.last?.t else {
                ctx.draw(Text("No one-minute bars").foregroundColor(Ink.muted), at: CGPoint(x: size.width/2, y: size.height/2)); return
            }
            let count = min(120, max(2, minutes))
            let start = end.addingTimeInterval(-60 * Double(count - 1))
            let bars = points.filter { $0.t >= start }
            let width = max(1, size.width - 48), step = width / Double(count)
            let bottom = size.height - 17, top = 7.0
            let paneGap = 7.0
            let volumeHeight = max(0, (bottom * 0.27 - paneGap) / 2)
            let volumeTop = bottom - volumeHeight
            let priceBottom = volumeTop - paneGap
            var lo = Double.infinity, hi = -Double.infinity
            for b in bars {
                lo = min(lo, [b.l,b.lower,b.av,b.s9,b.s20].compactMap { $0 }.min() ?? b.l)
                hi = max(hi, [b.h,b.upper,b.av,b.s9,b.s20].compactMap { $0 }.max() ?? b.h)
                if let wick = wicks[Int64(b.t.timeIntervalSince1970)] {
                    lo = min(lo, wick.open, wick.extreme)
                    hi = max(hi, wick.open, wick.extreme)
                }
            }
            if bars.isEmpty { lo = points.last?.c ?? 0; hi = lo }
            let pad = max((hi-lo)*0.055, max(hi*0.000015, 0.0001))
            lo -= pad; hi += pad
            func x(_ t: Date) -> Double { step * (t.timeIntervalSince(start)/60 + 0.5) }
            func y(_ p: Double) -> Double { priceBottom - (p-lo)/(hi-lo)*(priceBottom-top) }
            func segment(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ weight: CGFloat) {
                var path = Path(); path.move(to: a); path.addLine(to: b)
                ctx.stroke(path, with: .color(color), lineWidth: weight)
            }
            func caption(_ value: String, _ point: CGPoint, _ anchor: UnitPoint = .leading) {
                ctx.draw(Text(value).font(.system(size: 10).monospacedDigit()).foregroundColor(Ink.muted), at: point, anchor: anchor)
            }
            if bars.isEmpty {
                ctx.draw(Text("Waiting for a price-eligible trade").foregroundColor(Ink.muted),
                         at: CGPoint(x: width/2, y: (top+priceBottom)/2))
            }
            for i in 0...3 where !bars.isEmpty {
                let value = lo + Double(i)*(hi-lo)/3
                let yy = y(value)
                segment(CGPoint(x: 0,y: yy), CGPoint(x: width,y: yy), Ink.border, 1)
                caption(Format.number(value, hi < 1 ? 4 : 2), CGPoint(x: width+3,y: yy))
            }
            let peak = max(1, bars.map(\.v).max() ?? 0, volumeOnly ? minuteVolume ?? 0 : 0)
            caption(Double(peak).formatted(.number.notation(.compactName)), CGPoint(x: width+3,y: volumeTop+7))
            caption("0", CGPoint(x: width+3,y: bottom-8))
            for b in bars {
                let xx = x(b.t), up = b.c >= b.o, tint = up ? StudyColor.up : StudyColor.down
                segment(CGPoint(x: xx,y: y(b.h)), CGPoint(x: xx,y: y(b.l)), tint, 1.7)
                let body = CGRect(x: xx-step*0.34, y: min(y(b.o),y(b.c)), width: max(1,step*0.68), height: max(2,abs(y(b.o)-y(b.c))))
                ctx.fill(Path(body), with: .color(up ? Ink.panel : tint))
                ctx.stroke(Path(body), with: .color(tint), lineWidth: 1.7)
                let vh = max(1,(bottom-volumeTop)*Double(b.v)/Double(peak))
                ctx.fill(Path(CGRect(x: xx-step*0.34,y: bottom-vh,width: max(1,step*0.68),height: vh)), with: .color(tint.opacity(0.78)))
            }
            if volumeOnly, let volume = minuteVolume {
                let vh = max(1,(bottom-volumeTop)*Double(volume)/Double(peak))
                ctx.fill(Path(CGRect(x: x(currentMinute)-step*0.34, y: bottom-vh, width: max(1,step*0.68), height: vh)), with: .color(Ink.muted))
            }
            func line(_ field: KeyPath<TickerFrame.Candle,Double?>, _ color: Color, _ dash: [CGFloat], _ weight: CGFloat, anchored: Bool = false) {
                var path = Path(); var previous: TickerFrame.Candle?
                for b in bars {
                    guard let value = b[keyPath: field] else { previous = nil; continue }
                    let point = CGPoint(x: x(b.t),y: y(value))
                    if let p = previous, b.t.timeIntervalSince(p.t) <= 65, !anchored || b.anchor == p.anchor { path.addLine(to: point) }
                    else { path.move(to: point) }
                    previous = b
                }
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: weight, lineCap: .round, dash: dash))
            }
            line(\.upper,.white.opacity(0.85),[2,3],1.1); line(\.lower,.white.opacity(0.85),[2,3],1.1)
            line(\.s9,StudyColor.fast,[],1.5); line(\.s20,StudyColor.slow,[5,3],1.5)
            line(\.av,StudyColor.vwap,[7,2,2,2],1.5,anchored: true)
            for b in bars {
                guard let wick = wicks[Int64(b.t.timeIntervalSince1970)] else { continue }
                let xx = x(b.t)
                let color = wick.bullish ? StudyColor.bullWick : StudyColor.bearWick
                var shaft = Path()
                shaft.move(to: CGPoint(x: xx, y: y(wick.open)))
                shaft.addLine(to: CGPoint(x: xx, y: y(wick.extreme)))
                ctx.stroke(shaft, with: .color(Ink.background), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                ctx.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: 3.3, lineCap: .round))

                let cy = wick.bullish ? y(min(b.l, wick.extreme)) + 15 : y(max(b.h, wick.extreme)) - 15
                let center = CGPoint(x: min(width - 9, max(9, xx)), y: min(priceBottom - 9, max(top + 9, cy)))
                let badge = CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12)
                var shape = Path()
                if wick.bullish { shape.addEllipse(in: badge) }
                else {
                    shape.move(to: CGPoint(x: center.x, y: badge.minY))
                    shape.addLine(to: CGPoint(x: badge.maxX, y: center.y))
                    shape.addLine(to: CGPoint(x: center.x, y: badge.maxY))
                    shape.addLine(to: CGPoint(x: badge.minX, y: center.y))
                    shape.closeSubpath()
                }
                ctx.fill(shape, with: .color(color))
                ctx.stroke(shape, with: .color(Ink.background), lineWidth: 1.5)
                segment(CGPoint(x: center.x - 4, y: center.y), CGPoint(x: center.x + 4, y: center.y), Ink.background, 2)
                if wick.bullish {
                    segment(CGPoint(x: center.x, y: center.y - 4), CGPoint(x: center.x, y: center.y + 4), Ink.background, 2)
                }
            }
            for i in 0...3 {
                let time = start.addingTimeInterval(60 * Double((count-1)*i/3))
                caption(Format.time(time),CGPoint(x: x(time),y: bottom+9),i==0 ? .leading : i==3 ? .trailing : .center)
            }
        }.accessibilityIdentifier("tickerCandlePlot").accessibilityLabel("One-minute price and volume chart").accessibilityValue(points.last.map {
            "Close " + tickerPrice($0.c) + ", high " + tickerPrice($0.h) + ", low " + tickerPrice($0.l) + ", volume " + Format.count($0.v) + ", SMA nine " + Format.number($0.s9) + ", SMA twenty " + Format.number($0.s20) + ", VWAP " + Format.number($0.av) + ", upper band " + Format.number($0.upper) + ", lower band " + Format.number($0.lower) + latestWickDescription
        } ?? "No bars")
    }
}
