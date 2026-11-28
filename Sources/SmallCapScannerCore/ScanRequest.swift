import Foundation

/// Builds the JSON body of a `POST https://scanner.tradingview.com/america/scan`
/// request for a mode's filters and columns (design §3, §6).
public struct ScanRequest: Sendable {
    /// Display columns of the mode, in table order.
    public let columns: [ColumnSpec]
    /// Hidden columns appended after `columns`, in request order.
    public let hiddenKeys: [String]
    /// Column the server sorts by.
    public let sortKey: String
    /// The serialized request body.
    public let httpBody: Data

    /// All column keys in request order: display columns, then hidden ones.
    public var allColumnKeys: [String] { columns.map(\.key) + hiddenKeys }

    public init(mode: Mode, thresholds: Thresholds) {
        self.columns = mode.columns
        self.hiddenKeys = mode.hiddenColumnKeys
        self.sortKey = mode.sortKey
        self.httpBody = ScanRequest.serialize([
            "filter": ScanRequest.filters(mode: mode, thresholds: thresholds),
            "columns": mode.allColumnKeys,
            "sort": ["sortBy": mode.sortKey, "sortOrder": "desc"],
            "range": [0, 2000],
        ])
    }

    /// Small extra request for the reference symbol (AAPL) used to date a
    /// row-less response (design §10). Carries both session stamps so it
    /// works for either mode. No sort key. All its columns are hidden —
    /// nothing of it is displayed.
    public static func reference(_ mode: Mode) -> ScanRequest {
        let columns = ["name", "premarket_time", "time", "update_mode", "update_time"]
        return ScanRequest(
            columns: [], hiddenKeys: columns, sortKey: "",
            httpBody: ScanRequest.serialize([
                "filter": [["left": "name", "operation": "equal", "right": "AAPL"]],
                "columns": columns,
                "range": [0, 1],
            ])
        )
    }

    private init(columns: [ColumnSpec], hiddenKeys: [String], sortKey: String, httpBody: Data) {
        self.columns = columns
        self.hiddenKeys = hiddenKeys
        self.sortKey = sortKey
        self.httpBody = httpBody
    }

    /// Server-side filters: fixed exchanges, the stock rule, then the mode's
    /// editable thresholds in a fixed order (volume, price bounds, change).
    private static func filters(mode: Mode, thresholds: Thresholds) -> [[String: Any]] {
        let priceKey = mode.id == .premarket ? "premarket_close" : "close"
        let changeKey = mode.id == .premarket ? "premarket_change" : "change_from_open"
        let volumeKey = mode.volumeFilterKey
        return [
            ["left": "exchange", "operation": "in_range", "right": ["NASDAQ", "NYSE", "AMEX"]],
            ["left": "typespecs", "operation": "has_none_of", "right": ["etf"]],
            ["left": volumeKey, "operation": "greater", "right": thresholds.volumeMin],
            ["left": priceKey, "operation": "greater", "right": thresholds.priceMin],
            ["left": priceKey, "operation": "less", "right": thresholds.priceMax],
            ["left": changeKey, "operation": "greater", "right": thresholds.changeMin],
        ]
    }

    private static func serialize(_ object: [String: Any]) -> Data {
        // try! is safe: the payload is a plain JSON-compatible dictionary.
        try! JSONSerialization.data(withJSONObject: object, options: [])
    }
}
