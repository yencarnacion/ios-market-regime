import SwiftUI

enum Ink {
    static let background = Color(red: 0.035, green: 0.055, blue: 0.065)
    static let panel = Color(red: 0.065, green: 0.091, blue: 0.103)
    static let border = Color(red: 0.17, green: 0.215, blue: 0.224)
    static let muted = Color(red: 0.65, green: 0.71, blue: 0.72)
    static let paper = Color(red: 0.94, green: 0.96, blue: 0.94)
    static let mint = Color(red: 0.43, green: 0.90, blue: 0.73)
    static let coral = Color(red: 1.00, green: 0.55, blue: 0.50)
    static let amber = Color(red: 0.98, green: 0.78, blue: 0.40)
}

enum Format {
    static let locale = Locale(identifier: "en_US_POSIX")
    static func number(_ v: Double?, _ digits: Int = 2) -> String {
        guard let v else { return "—" }
        return v.formatted(.number.locale(locale).precision(.fractionLength(digits)))
    }
    static func pct(_ v: Double?, _ digits: Int = 2, signed: Bool = true) -> String {
        guard let v else { return "—" }
        return (signed && v > 0 ? "+" : "") + number(v, digits) + "%"
    }
    static func count(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "en_US")).grouping(.automatic)) }
    private static func eastern(_ pattern: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = TimeZone(identifier: "America/New_York")
        f.dateFormat = pattern
        return f
    }
    private static let stamp = eastern("MMM d · h:mm a")
    private static let clock = eastern("h:mm a")
    private static let seconds = eastern("h:mm:ss a")
    private static let day = eastern("EEE, MMM d")
    static func time(_ t: Date) -> String { clock.string(from:t) }
    static func when(_ t: Date) -> String { stamp.string(from:t) + " ET" }
    static func clockTime(_ t: Date) -> String { seconds.string(from: t) }
    static func clockDate(_ t: Date) -> String { day.string(from: t) }
    static func stale(_ state: String?, _ t: Date?, held: Bool) -> String? {
        guard let t, state != "unavailable" else { return "Unavailable" }
        return held || state != "current" ? "Stale · " + when(t) : nil
    }
}

func valueFont(_ size: CGFloat) -> Font { .system(size: size, weight: .medium).monospacedDigit() }
func movement(_ value: Double?) -> Color {
    guard let value, value != 0 else { return Ink.muted }
    return value > 0 ? Ink.mint : Ink.coral
}
