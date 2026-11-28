import Testing
import Foundation
@testable import SmallCapScannerCore

@Suite struct FormattingTests {
    @Test func compactFormat() {
        #expect(Format.compact(38_280_000) == "38,28M")
        #expect(Format.compact(1_700_000) == "1,7M")
        #expect(Format.compact(906_350) == "906,35K")
        #expect(Format.compact(5_580_000_000) == "5,58B")
        #expect(Format.compact(nil) == "—")
        #expect(Format.compact(0) == "0")
        #expect(Format.compact(999) == "999")
    }

    @Test func priceFormat() {
        #expect(Format.price(0.4193) == "0,4193")
        #expect(Format.price(0.78) == "0,7800")
        #expect(Format.price(2.13) == "2,13")
        #expect(Format.price(8.1601) == "8,1601")
        #expect(Format.price(9.32) == "9,32")
        #expect(Format.price(nil) == "—")
    }

    @Test func changeFormat() {
        #expect(Format.change(28.86) == "+28,86%")
        #expect(Format.change(-3.8) == "-3,80%")
        #expect(Format.change(0) == "+0,00%")
        #expect(Format.change(nil) == "—")
    }

    @Test func changeColour() {
        #expect(Format.changeColour(0) == .green)
        #expect(Format.changeColour(0.5) == .green)
        #expect(Format.changeColour(-0.1) == .red)
    }

    @Test func russianStocksPlural() {
        #expect(Format.stocksPlural(1) == "акция")
        #expect(Format.stocksPlural(3) == "акции")
        #expect(Format.stocksPlural(11) == "акций")
        #expect(Format.stocksPlural(21) == "акция")
        #expect(Format.stocksPlural(22) == "акции")
        #expect(Format.stocksPlural(28) == "акций")
        #expect(Format.stocksPlural(0) == "акций")
    }
}

@Suite struct CountryTests {
    @Test func knownCountriesShowFlagAndRussianName() {
        let china = Country.display("China")
        #expect(china.flag == "🇨🇳")
        #expect(china.name == "Китай")

        let cayman = Country.display("Cayman Islands")
        #expect(cayman.flag == "🇰🇾")
        #expect(cayman.name == "Каймановы острова")
    }

    @Test func tradingViewSpellingOverrides() {
        let usa = Country.display("USA")
        #expect(usa.flag == "🇺🇸")
        #expect(usa.name == Locale(identifier: "ru_RU").localizedString(forRegionCode: "US"))
    }

    @Test func unknownCountryFallsBackToEnglish() {
        let atlantis = Country.display("Atlantis")
        #expect(atlantis.flag == nil)
        #expect(atlantis.name == "Atlantis")
    }

    @Test func nullCountryShowsDash() {
        let none = Country.display(nil)
        #expect(none.flag == nil)
        #expect(none.name == "—")
    }
}
