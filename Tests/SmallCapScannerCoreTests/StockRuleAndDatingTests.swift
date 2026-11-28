import Testing
import Foundation
@testable import SmallCapScannerCore

@Suite struct StockRuleAndDatingTests {
    /// 1795770000 = Fri 2026-11-27 04:00 New York (premarket start).
    private static let fridayStamp = Date(timeIntervalSince1970: 1_795_770_000)
    /// 1795683600 = Thu 2026-11-26 04:00 New York.
    private static let thursdayStamp = Date(timeIntervalSince1970: 1_795_683_600)
    /// Fri 2026-11-27 07:42 New York.
    private static let fridayMorning = date(2026, 11, 27, 7, 42)
    /// Sat 2026-11-28 12:00 New York.
    private static let saturdayNoon = date(2026, 11, 28, 12, 0)

    private static func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        var components = DateComponents()
        components.year = y
        components.month = mo
        components.day = d
        components.hour = h
        components.minute = mi
        components.timeZone = TimeZone(identifier: "America/New_York")!
        return Calendar(identifier: .gregorian).date(from: components)!
    }

    private static func row(_ symbol: String, typespecs: [String]?, stamp: Double) -> ScanRow {
        var values: [String: FieldValue] = ["name": .string(symbol)]
        values["premarket_time"] = stamp == 0 ? .null : .number(stamp)
        values["typespecs"] = typespecs.map { .list($0) } ?? .null
        return ScanRow(symbol: symbol, values: values)
    }

    @Test func stockRuleCases() {
        #expect(StockRule.isStock(Self.row("A", typespecs: ["common"], stamp: 1)))
        #expect(StockRule.isStock(Self.row("A", typespecs: [], stamp: 1)))
        #expect(StockRule.isStock(Self.row("A", typespecs: nil, stamp: 1)))
        #expect(StockRule.isStock(Self.row("A", typespecs: ["common", "preferred"], stamp: 1)))
        #expect(!StockRule.isStock(Self.row("A", typespecs: ["etf"], stamp: 1)))
        #expect(!StockRule.isStock(Self.row("A", typespecs: ["preferred"], stamp: 1)))
        #expect(!StockRule.isStock(Self.row("A", typespecs: ["closedend"], stamp: 1)))
        #expect(!StockRule.isStock(Self.row("A", typespecs: ["unit"], stamp: 1)))
    }

    @Test func newestStampPicksLatestSessionStart() {
        let rows = [
            Self.row("OLD", typespecs: ["common"], stamp: 1_795_683_600),
            Self.row("NEW", typespecs: ["common"], stamp: 1_795_770_000),
        ]
        #expect(SessionDating.newestStamp(of: rows, mode: .premarket) == Self.fridayStamp)
        #expect(SessionDating.newestStamp(of: [], mode: .premarket) == nil)
    }

    @Test func currentRowsKeepOnlyNewestStamp() {
        let rows = [
            Self.row("OLD", typespecs: ["common"], stamp: 1_795_683_600),
            Self.row("NEW1", typespecs: ["common"], stamp: 1_795_770_000),
            Self.row("NEW2", typespecs: ["etf"], stamp: 1_795_770_000),
        ]
        let kept = SessionDating.currentRows(of: rows, mode: .premarket)
        #expect(kept.map(\.ticker) == ["NEW1", "NEW2"])
    }

    @Test func isNewYorkDayComparesCalendarDates() {
        #expect(SessionDating.isNewYorkDay(Self.fridayStamp, sameAs: Self.fridayMorning))
        #expect(!SessionDating.isNewYorkDay(Self.fridayStamp, sameAs: Self.saturdayNoon))
    }

    @Test func pipelineDatesThenFilters() {
        let values: [String: FieldValue] = [
            "name": .string("X"),
            "premarket_time": .number(1_795_770_000),
            "typespecs": .list(["common"]),
        ]
        let staleETF = ScanRow(
            symbol: "NYSE:ETFOLD",
            values: [
                "name": .string("ETFOLD"),
                "premarket_time": .number(1_795_683_600),
                "typespecs": .list(["etf"]),
            ]
        )
        let freshETF = ScanRow(
            symbol: "NASDAQ:ETFNEW",
            values: [
                "name": .string("ETFNEW"),
                "premarket_time": .number(1_795_770_000),
                "typespecs": .list(["etf"]),
            ]
        )
        let freshStock = ScanRow(symbol: "NASDAQ:X", values: values)
        let response = ScanResponse(totalCount: 3, rows: [staleETF, freshETF, freshStock])
        let result = ScreenerPipeline.process(response, mode: .premarket)
        #expect(result.sessionDate == Self.fridayStamp)
        #expect(result.rows.map(\.ticker) == ["X"])
    }
}
