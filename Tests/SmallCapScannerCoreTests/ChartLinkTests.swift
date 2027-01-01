import Testing
import Foundation
@testable import SmallCapScannerCore

/// `ChartLink` (the address a ticker click opens) and its store.
@MainActor
@Suite(.serialized) struct ChartLinkTests {
    private func freshDefaults() -> UserDefaults {
        let name = "ChartLinkTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test(arguments: [
        ("https://ru.tradingview.com/chart/YLkkZsOY/?symbol=NASDAQ%3ANVDA", "https://ru.tradingview.com/chart/YLkkZsOY/"),
        ("https://www.tradingview.com/chart/?symbol=AAPL#x", "https://www.tradingview.com/chart/"),
        ("  https://TradingView.com/chart/abc/\n", "https://tradingview.com/chart/abc/"),
        ("https://ru.tradingview.com/chart/", "https://ru.tradingview.com/chart/"),
    ])
    func pastedAddressKeepsItsLayoutPart(_ text: String, _ expected: String) {
        #expect(ChartLink.normalize(text) == expected)
    }

    @Test(arguments: [
        "",
        "ru.tradingview.com/chart/",
        "http://ru.tradingview.com/chart/",
        "https://example.com/chart/",
        "https://tradingview.com.evil.example/chart/",
        "https://ru.tradingview.com/screener/",
        "https://user@ru.tradingview.com/chart/",
    ])
    func otherAddressesAreRefused(_ text: String) {
        #expect(ChartLink.normalize(text) == nil)
    }

    @Test func urlCarriesTheSymbolOfTheModeLayoutOrThePlainChart() throws {
        let layout = "https://ru.tradingview.com/chart/YLkkZsOY/"
        let inLayout = try #require(ChartLink.url(layout, for: "NASDAQ:NVDA"))
        #expect(inLayout.absoluteString == "https://ru.tradingview.com/chart/YLkkZsOY/?symbol=NASDAQ%3ANVDA")

        let plain = try #require(ChartLink.url("", for: "NASDAQ:BRK.B"))
        #expect(plain.absoluteString == "https://ru.tradingview.com/chart/?symbol=NASDAQ%3ABRK.B")

        // A stored link that stopped validating still opens a chart.
        let broken = try #require(ChartLink.url("https://example.com/chart/", for: "WETO"))
        #expect(broken.absoluteString == "https://ru.tradingview.com/chart/?symbol=WETO")
    }

    @Test func linksAreStoredPerModeAndSurviveANewStore() {
        let defaults = freshDefaults()
        let store = ChartLinkStore(defaults: defaults)
        #expect(store.links == [.premarket: "", .regular: ""])

        store.setLink("https://ru.tradingview.com/chart/YLkkZsOY/", for: .premarket)
        store.setLink("  ", for: .regular)
        #expect(store.links[.premarket] == "https://ru.tradingview.com/chart/YLkkZsOY/")
        #expect(store.links[.regular] == "")

        let restored = ChartLinkStore(defaults: defaults)
        #expect(restored.links == store.links)
    }
}
