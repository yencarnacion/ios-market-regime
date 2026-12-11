import SwiftUI
extension BreadthMetric {
    var tint: Color {
        switch self {
        case .vwap: return Color(red: 0.52, green: 0.79, blue: 1.0)
        case .advancing: return Ink.mint
        case .declining: return Ink.coral
        case .unchanged: return Ink.paper
        }
    }
}

struct BreadthTrace: View {
    let metric: BreadthMetric
    let day: BreadthDay?
    let samples: [BreadthDay.PlotPoint]
    let range: ClosedRange<Double>

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(label(range.upperBound))
                Spacer(minLength: 0)
                Text(label(range.lowerBound))
            }.font(valueFont(10)).foregroundStyle(Ink.muted).fixedSize(horizontal: true, vertical: false)
            Canvas { ctx, size in
                let pad: CGFloat = 3
                let height = max(1, size.height - 2 * pad)
                let width = max(1, size.width - 2 * pad)
                func y(_ v: Double) -> CGFloat {
                    pad + height * CGFloat((range.upperBound - v) / (range.upperBound - range.lowerBound))
                }
                for level in [range.lowerBound, range.upperBound, 0.5] where range.contains(level) {
                    var rule = Path()
                    rule.move(to: CGPoint(x: pad, y: y(level)))
                    rule.addLine(to: CGPoint(x: width + pad, y: y(level)))
                    ctx.stroke(rule, with: .color(level == 0.5 ? Ink.muted : Ink.border),
                               style: StrokeStyle(lineWidth: 1.4, dash: level == 0.5 ? [5, 5] : []))
                }
                guard let day, day.end > day.start else { return }
                var path = Path()
                var last: BreadthDay.PlotPoint?
                var tip: CGPoint?
                for sample in samples {
                    let point = sample.point
                    guard let value = metric.share(point) else { last = nil; continue }
                    let x = point.at.timeIntervalSince(day.start) / day.end.timeIntervalSince(day.start)
                    let position = CGPoint(x: pad + width * CGFloat(x), y: y(value))
                    if let last, last.estimated == sample.estimated,
                       sample.estimated ? point.at.timeIntervalSince(last.point.at) == 300 : day.connects(last.point.at, point.at) {
                        path.addLine(to: position)
                    }
                    else {
                        path.move(to: position)
                        ctx.fill(Path(ellipseIn: CGRect(x: position.x - 2, y: position.y - 2, width: 4, height: 4)),
                                 with: .color(metric.tint))
                    }
                    last = sample
                    tip = position
                }
                ctx.stroke(path, with: .color(metric.tint), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                if let tip {
                    ctx.fill(Path(ellipseIn: CGRect(x: tip.x - 3, y: tip.y - 3, width: 6, height: 6)), with: .color(metric.tint))
                }
            }
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel(metric.rawValue + " session chart")
            .accessibilityValue(accessibleTrend)
    }

    private func label(_ value: Double) -> String { String(Int((value * 100).rounded())) + "%" }
    private var accessibleTrend: String {
        let values = samples.compactMap { metric.share($0.point) }
        guard let first = values.first, let last = values.last else { return "No observations" }
        return "First " + label(first) + ", latest " + label(last)
    }
}

func marketName(_ symbol: String) -> String {
    ["SPY":"S&P 500 ETF", "QQQ":"Nasdaq-100 ETF", "IWM":"Russell 2000 ETF", "DIA":"Dow Jones ETF",
     "VIX":"30-day S&P volatility", "SPX":"S&P 500 Index", "RUT":"Russell 2000 Index", "VIX1D":"1-day S&P volatility",
     "VIX9D":"9-day S&P volatility", "VIX3M":"3-month S&P volatility", "VVIX":"Volatility of VIX",
     "VXN":"Nasdaq-100 volatility", "RVX":"Russell 2000 volatility", "SKEW":"Cboe SKEW Index"][symbol] ?? symbol
}
