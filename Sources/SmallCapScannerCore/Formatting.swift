import Foundation

/// Number formats of the table (design §8): comma decimal separator, compact
/// K/M/B with up to two trimmed decimals, prices four decimals below 1 and
/// two-to-four above it, signed two-decimal percentages. Built manually —
/// `NumberFormatter`'s compact style would produce "млн", not "M".
public enum Format {
    private static let dash = "—"

    /// 38 280 000 → "38,28M"; 1 700 000 → "1,7M"; 906 350 → "906,35K".
    public static func compact(_ value: Double?) -> String {
        guard let value else { return dash }
        let scales: [(limit: Double, suffix: String)] = [
            (1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K"),
        ]
        for scale in scales where abs(value) >= scale.limit {
            let scaled = value / scale.limit
            let digits = trimmedDecimals(scaled, maximum: 2)
            return comma(scaled, digits) + scale.suffix
        }
        return comma(value, 0)
    }

    /// 0.78 → "0,7800"; 8.1601 → "8,1601"; 9.32 → "9,32".
    public static func price(_ value: Double?) -> String {
        guard let value else { return dash }
        if abs(value) < 1 {
            return comma(value, 4)
        }
        // Up to four decimals, trailing zeros dropped, never fewer than two.
        let raw = comma(value, 4)
        let parts = raw.split(separator: ",", maxSplits: 1)
        guard parts.count == 2 else { return raw }
        var decimals = String(parts[1])
        while decimals.count > 2 && decimals.hasSuffix("0") {
            decimals.removeLast()
        }
        return String(parts[0]) + "," + decimals
    }

    /// 28.86 → "+28,86%"; -3.8 → "-3,80%".
    public static func change(_ value: Double?) -> String {
        guard let value else { return dash }
        let sign = value < 0 ? "" : "+"
        return sign + comma(value, 2) + "%"
    }

    /// Green at zero and above, red below (design §8).
    public static func changeColour(_ value: Double) -> StatusColour {
        value < 0 ? .red : .green
    }

    /// Russian plural of "акция" for the footer row count.
    public static func stocksPlural(_ count: Int) -> String {
        let last = abs(count) % 10
        let tens = abs(count) % 100
        if last == 1 && tens != 11 { return "акция" }
        if last >= 2 && last <= 4 && !(tens >= 12 && tens <= 14) { return "акции" }
        return "акций"
    }

    /// Round half away from zero, trim trailing zeros of the fraction.
    private static func trimmedDecimals(_ value: Double, maximum: Int) -> Int {
        let factor = pow(10, Double(maximum))
        let rounded = (value * factor).rounded(.toNearestOrAwayFromZero) / factor
        var decimals = 0
        var fraction = abs(rounded).truncatingRemainder(dividingBy: 1)
        while decimals < maximum {
            fraction *= 10
            let digit = fraction.rounded(.down)
            fraction -= digit
            decimals += 1
            if fraction == 0 { break }
        }
        return decimals
    }

    /// Comma decimal separator, exactly `digits` decimals, half away from zero.
    private static func comma(_ value: Double, _ digits: Int) -> String {
        let formatted = String(format: "%.*f", digits, value)
        return formatted.replacingOccurrences(of: ".", with: ",")
    }
}
