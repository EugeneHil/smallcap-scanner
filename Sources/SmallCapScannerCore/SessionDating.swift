import Foundation

/// Dates a response by the session stamps carried in its rows (design §10):
/// the session date is the newest stamp among the rows; a row whose own stamp
/// is older belongs to an earlier session and is dropped. A stamp rolls to a
/// new session only when that session starts producing data, which is what
/// makes the stamps usable as freshness marks.
public enum SessionDating {
    private static let newYork = TimeZone(identifier: "America/New_York")!

    /// The newest value of the mode's stamp column among the rows.
    public static func newestStamp(of rows: [ScanRow], mode: Mode) -> Date? {
        var newest: Double?
        for row in rows {
            if case let .number(epoch) = row[mode.stampKey] {
                newest = max(newest ?? -1, epoch)
            }
        }
        return newest.map { Date(timeIntervalSince1970: $0) }
    }

    /// Rows whose own stamp equals the newest stamp among the rows.
    public static func currentRows(of rows: [ScanRow], mode: Mode) -> [ScanRow] {
        guard let newest = newestStamp(of: rows, mode: mode) else { return rows }
        let newestEpoch = newest.timeIntervalSince1970
        return rows.filter { row in
            if case let .number(epoch) = row[mode.stampKey] { return epoch == newestEpoch }
            return false
        }
    }

    /// Whether two instants fall on the same calendar day in New York.
    public static func isNewYorkDay(_ date: Date, sameAs now: Date) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = newYork
        return calendar.isDate(date, equalTo: now, toGranularity: .day)
    }
}

/// Applies dating and the stock rule in the order the design fixes: the
/// session date is read over all rows, older-session rows are dropped, then
/// the stock rule filters what remains.
public enum ScreenerPipeline {
    public static func process(_ response: ScanResponse, mode: Mode) -> (rows: [ScanRow], sessionDate: Date?) {
        let sessionDate = SessionDating.newestStamp(of: response.rows, mode: mode)
        let current = SessionDating.currentRows(of: response.rows, mode: mode)
        let stocks = current.filter { StockRule.isStock($0) }
        return (stocks, sessionDate)
    }
}
