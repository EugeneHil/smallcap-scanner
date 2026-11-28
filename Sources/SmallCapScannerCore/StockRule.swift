/// Client-side "only stocks" rule (design §7): a row is a stock when its
/// `typespecs` contains `common` or is untagged. ETFs, preferred shares,
/// closed-end funds and units are dropped. The server already excludes ETFs
/// (`typespecs has_none_of ["etf"]`); this rule also drops preferred shares,
/// closed-end funds and units, and keeps the untagged foreign issuers.
public enum StockRule {
    public static func isStock(_ row: ScanRow) -> Bool {
        switch row["typespecs"] {
        case .null:
            return true
        case let .list(tags):
            return tags.isEmpty || tags.contains("common")
        case .number, .string:
            return true
        }
    }
}
