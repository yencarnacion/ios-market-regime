import SwiftUI

struct TradingSession: Decodable {
    var phase, venue, feed: String
    var trade_date: String?
    var start, end, next_open, last_close: Date?
    var feedLabel: String {
        switch feed {
        case "boats": return "Blue Ocean"
        case "overnight": return "Indicative"
        default: return feed.uppercased()
        }
    }
    var displayPhase: String {
        ["unknown":"Calendar unavailable","closed":"Market closed","regular":"Regular session","premarket":"Premarket",
         "afterhours":"After hours","overnight":"Overnight"][phase] ?? phase
    }
}
struct PhasePrices: Decodable { let start, through: Date; let closes: [Double?] }
struct PressurePoint: Decodable { let at:Date; let net, compared:Int }
struct TapeReading: Decodable { let vwap, price, phase_low: Double; let minutes:Int }
struct SetupCount: Decodable { let hits,trials:Int }
struct SampleOutcomes: Decodable { let breakouts,reversions:SetupCount }
struct RegimeReading: Decodable {
    var outcomes: SampleOutcomes? = nil
    let bias, breakouts, reversion, quality, phase: String
    let as_of: Date?
    let reasons:[String]
    let tape:TapeReading?
}
struct SessionReview: Decodable { let date:String; let close:Date; let spy_pct, qqq_pct:Double?; var prices:[String:Double]? = nil; let regime:RegimeReading?; let breadth:Breadth? }
struct SpokenEvent: Decodable {
    let id: String
    let at: Date
    let text: String
    var language: String? = nil

    var englishText: String? {
        if language == "en" { return text }
        // Earlier servers publish the confirmed ratings only in this Spanish sentence.
        // Read the event itself because the live ratings may have changed since confirmation.
        guard language == nil,
              let match = text.wholeMatch(of: #/Sesgo (alcista|bajista|neutral)\. Condiciones (favorables|desfavorables|mixtas) para rupturas y (favorables|desfavorables|mixtas) para la reversión al precio medio ponderado por volumen\.( Cobertura limitada\.)?/#)
        else { return nil }
        let biases: [Substring: String] = ["alcista": "bullish", "bajista": "bearish", "neutral": "neutral"]
        let ratings: [Substring: String] = ["favorables": "favorable", "desfavorables": "unfavorable", "mixtas": "mixed"]
        guard let bias = biases[match.1], let breakouts = ratings[match.2],
              let reversion = ratings[match.3] else { return nil }
        let message = "Equity bias is \(bias). Conditions for directional breakouts are \(breakouts). Conditions for reversion to volume-weighted average price are \(reversion)."
        return match.4 == nil ? message : message + " Market data coverage is limited."
    }
}
