import Testing
@testable import SmallCapScannerCore

@Suite struct ModeTests {
    @Test func premarketPreset() {
        #expect(Mode.premarket.id == .premarket)
        #expect(Mode.premarket.columns.map(\.key) == [
            "name", "premarket_volume", "float_shares_outstanding",
            "premarket_close", "premarket_change", "market_cap_calc", "country",
        ])
        #expect(Mode.premarket.hiddenColumnKeys == ["typespecs", "update_mode", "update_time", "premarket_time"])
        #expect(Mode.premarket.stampKey == "premarket_time")
        #expect(Mode.premarket.sortKey == "premarket_volume")
        #expect(Mode.premarket.volumeFilterKey == "premarket_volume")
        #expect(Mode.premarket.activeWindow == 240..<570)
        #expect(Mode.premarket.fastInterval == 8)
        #expect(Mode.premarket.defaultThresholds == Thresholds(volumeMin: 1_000_000, priceMin: 0.3, priceMax: 40, changeMin: -3))
        #expect(Mode.premarket.allColumnKeys == [
            "name", "premarket_volume", "float_shares_outstanding",
            "premarket_close", "premarket_change", "market_cap_calc", "country",
            "typespecs", "update_mode", "update_time", "premarket_time",
        ])
    }

    @Test func regularPreset() {
        #expect(Mode.regular.id == .regular)
        #expect(Mode.regular.columns.map(\.key) == [
            "name", "volume|5", "float_shares_outstanding",
            "change_from_open", "close", "country", "market_cap_calc",
        ])
        #expect(Mode.regular.hiddenColumnKeys == ["typespecs", "update_mode", "update_time", "time"])
        #expect(Mode.regular.stampKey == "time")
        #expect(Mode.regular.sortKey == "volume|5")
        #expect(Mode.regular.volumeFilterKey == "volume|5")
        #expect(Mode.regular.activeWindow == 570..<960)
        #expect(Mode.regular.fastInterval == 4)
        #expect(Mode.regular.defaultThresholds == Thresholds(volumeMin: 500_000, priceMin: 0.3, priceMax: 40, changeMin: -5))
        #expect(Mode.regular.allColumnKeys == [
            "name", "volume|5", "float_shares_outstanding",
            "change_from_open", "close", "country", "market_cap_calc",
            "typespecs", "update_mode", "update_time", "time",
        ])
    }

    @Test func allModes() {
        #expect(Mode.all.map(\.id) == [.premarket, .regular])
    }
}
