/// Identifies a screener mode preset.
public enum ModeID: String, Codable, Sendable, CaseIterable {
    case premarket
    case regular
}

/// How a column's value is rendered.
public enum ColumnKind: Sendable {
    /// The ticker symbol, left-aligned.
    case ticker
    /// Large counts: volume, float, market cap. Compact K/M/B format.
    case compact
    /// Share price.
    case price
    /// Signed percentage change.
    case percent
    /// TradingView country name: flag + Russian name.
    case country
}

/// One column of a mode's table. `title` is the English String Catalog key.
public struct ColumnSpec: Sendable {
    public let key: String
    public let title: String
    public let kind: ColumnKind

    public init(key: String, title: String, kind: ColumnKind) {
        self.key = key
        self.title = title
        self.kind = kind
    }
}

/// The editable thresholds of a mode's volume, price and change filters.
public struct Thresholds: Codable, Equatable, Sendable {
    public var volumeMin: Double
    public var priceMin: Double
    public var priceMax: Double
    public var changeMin: Double

    public init(volumeMin: Double, priceMin: Double, priceMax: Double, changeMin: Double) {
        self.volumeMin = volumeMin
        self.priceMin = priceMin
        self.priceMax = priceMax
        self.changeMin = changeMin
    }

    /// The minimum is not below the maximum. The endpoint filters with strict
    /// "greater" and "less", so such a range always yields 0 rows; the UI says
    /// so instead of showing a bare empty table.
    public var isPriceRangeInverted: Bool { priceMin >= priceMax }
}

/// A screener preset: default filters, columns, sort, session stamp,
/// active window (New York time) and fast refresh interval (design §6).
public struct Mode: Sendable {
    public let id: ModeID
    /// Window title, English catalog key ("Premarket Filter 1").
    public let title: String
    /// Segmented-control label, English catalog key ("Premarket").
    public let segment: String
    public let columns: [ColumnSpec]
    /// Hidden columns appended after the display ones, in this order:
    /// typespecs, update_mode, update_time, then the mode's session stamp.
    public let hiddenColumnKeys: [String]
    /// Column carrying the session start epoch that dates this mode's data.
    public let stampKey: String
    /// Column the server sorts by by default.
    public let sortKey: String
    /// Column the volume threshold filters on. Currently equal to `sortKey`
    /// for both modes, but kept separate on purpose: a future mode whose sort
    /// column is not its volume column must not silently filter the wrong
    /// field (an unknown filter field returns 0 rows without an error,
    /// design §3).
    public let volumeFilterKey: String
    /// Columns the price bounds and the change minimum filter on.
    public let priceFilterKey: String
    public let changeFilterKey: String
    /// English catalog keys of this mode's status texts: the live headline
    /// ("%@ ET"), the "over for today" headline and the stale-data banner
    /// ("%@" is the session day). A new mode brings its own wording.
    public let liveHeadlineKey: String
    public let overHeadlineKey: String
    public let staleBannerKey: String
    /// Active window as minutes since New York midnight, e.g. 240..<570 for 04:00–09:30.
    public let activeWindow: Range<Int>
    /// Fast refresh interval in seconds.
    public let fastInterval: Int
    public let defaultThresholds: Thresholds

    /// Display + hidden column keys in request order.
    public var allColumnKeys: [String] { columns.map(\.key) + hiddenColumnKeys }

    public static let premarket = Mode(
        id: .premarket,
        title: "Premarket Filter 1",
        segment: "Premarket",
        columns: [
            ColumnSpec(key: "name", title: "Instrument", kind: .ticker),
            ColumnSpec(key: "premarket_volume", title: "Premarket volume", kind: .compact),
            ColumnSpec(key: "float_shares_outstanding", title: "Float", kind: .compact),
            ColumnSpec(key: "premarket_close", title: "Premarket price", kind: .price),
            ColumnSpec(key: "premarket_change", title: "Premarket change %", kind: .percent),
            ColumnSpec(key: "market_cap_calc", title: "Market cap", kind: .compact),
            ColumnSpec(key: "country", title: "Country", kind: .country),
        ],
        hiddenColumnKeys: ["typespecs", "update_mode", "update_time", "premarket_time"],
        stampKey: "premarket_time",
        sortKey: "premarket_volume",
        volumeFilterKey: "premarket_volume",
        priceFilterKey: "premarket_close",
        changeFilterKey: "premarket_change",
        liveHeadlineKey: "Premarket · %@ ET",
        overHeadlineKey: "Premarket over · today's data",
        staleBannerKey: "Showing premarket for %@",
        activeWindow: 240..<570, // 04:00–09:30 New York
        fastInterval: 8,
        defaultThresholds: Thresholds(volumeMin: 1_000_000, priceMin: 0.3, priceMax: 40, changeMin: -3)
    )

    public static let regular = Mode(
        id: .regular,
        title: "Regular Session — Filter 2",
        segment: "Regular session",
        columns: [
            ColumnSpec(key: "name", title: "Instrument", kind: .ticker),
            ColumnSpec(key: "volume|5", title: "Volume 5m", kind: .compact),
            ColumnSpec(key: "float_shares_outstanding", title: "Float", kind: .compact),
            ColumnSpec(key: "change_from_open", title: "Change from open %", kind: .percent),
            ColumnSpec(key: "close", title: "Price", kind: .price),
            ColumnSpec(key: "country", title: "Country", kind: .country),
            ColumnSpec(key: "market_cap_calc", title: "Market cap", kind: .compact),
        ],
        hiddenColumnKeys: ["typespecs", "update_mode", "update_time", "time"],
        stampKey: "time",
        sortKey: "volume|5",
        volumeFilterKey: "volume|5",
        priceFilterKey: "close",
        changeFilterKey: "change_from_open",
        liveHeadlineKey: "Regular session · %@ ET",
        overHeadlineKey: "Session closed · today's data",
        staleBannerKey: "Showing session for %@",
        activeWindow: 570..<960, // 09:30–16:00 New York
        fastInterval: 4,
        defaultThresholds: Thresholds(volumeMin: 500_000, priceMin: 0.3, priceMax: 40, changeMin: -5)
    )

    /// Both modes, in switch order.
    public static let all: [Mode] = [.premarket, .regular]

    public func mode(for id: ModeID) -> Mode {
        id == .premarket ? .premarket : .regular
    }
}
