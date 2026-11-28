import Foundation

/// A single decoded value of a scanner row. Unknown column names and missing
/// slots decode as `.null` (design §3).
public enum FieldValue: Equatable, Sendable {
    case null
    case number(Double)
    case string(String)
    case list([String])
}

/// One instrument of a scan response.
public struct ScanRow: Identifiable, Sendable {
    /// Raw symbol, e.g. "NASDAQ:WETO".
    public let symbol: String
    /// Exchange part of the symbol, "" when the symbol has no prefix.
    public let exchange: String
    /// Ticker part of the symbol.
    public let ticker: String
    /// Decoded values keyed by the request's column names.
    public let values: [String: FieldValue]

    public var id: String { symbol }

    public subscript(key: String) -> FieldValue {
        values[key] ?? .null
    }

    init(symbol: String, values: [String: FieldValue]) {
        self.symbol = symbol
        if let colon = symbol.firstIndex(of: ":") {
            self.exchange = String(symbol[symbol.startIndex..<colon])
            self.ticker = String(symbol[symbol.index(after: colon)...])
        } else {
            self.exchange = ""
            self.ticker = symbol
        }
        self.values = values
    }
}

/// A decoded scan response: rows plus response-level data mode and update time.
public struct ScanResponse: Sendable {
    public let totalCount: Int
    public let rows: [ScanRow]
    /// First row's non-null `update_mode` string, e.g. "delayed_streaming_900".
    public var updateMode: String? {
        for row in rows {
            if case let .string(mode) = row["update_mode"] { return mode }
        }
        return nil
    }
    /// Newest `update_time` epoch among the rows.
    public var updateDate: Date? {
        var newest: Double?
        for row in rows {
            if case let .number(epoch) = row["update_time"] {
                newest = max(newest ?? -1, epoch)
            }
        }
        return newest.map { Date(timeIntervalSince1970: $0) }
    }

    /// Decodes the positional `d` arrays of a response against the column
    /// keys of the request that produced it. A shorter `d` leaves the missing
    /// slots null; extra slots are ignored.
    public static func decode(data: Data, columns: [String]) throws -> ScanResponse {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            throw ScanError.badResponse(String(describing: error))
        }
        guard let dict = object as? [String: Any] else {
            throw ScanError.badResponse("response is not an object")
        }
        let totalCount = dict["totalCount"] as? Int ?? 0
        let entries = dict["data"] as? [[String: Any]] ?? []
        var rows: [ScanRow] = []
        rows.reserveCapacity(entries.count)
        for entry in entries {
            guard let symbol = entry["s"] as? String else {
                throw ScanError.badResponse("row without symbol")
            }
            let rawValues = entry["d"] as? [Any] ?? []
            var values: [String: FieldValue] = [:]
            values.reserveCapacity(columns.count)
            for (index, column) in columns.enumerated() {
                guard index < rawValues.count else { break }
                values[column] = FieldValue.decode(rawValues[index])
            }
            rows.append(ScanRow(symbol: symbol, values: values))
        }
        return ScanResponse(totalCount: totalCount, rows: rows)
    }

    private init(totalCount: Int, rows: [ScanRow]) {
        self.totalCount = totalCount
        self.rows = rows
    }
}

extension FieldValue {
    static func decode(_ value: Any) -> FieldValue {
        switch value {
        case is NSNull:
            return .null
        case let number as NSNumber:
            // Booleans arrive as NSNumber too; the scanner sends none today,
            // but keep strings out of the number slot.
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .null }
            return .number(number.doubleValue)
        case let string as String:
            return .string(string)
        case let list as [Any]:
            return .list(list.compactMap { $0 as? String })
        default:
            return .null
        }
    }
}
