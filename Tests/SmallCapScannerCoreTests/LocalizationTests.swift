import Testing
@testable import SmallCapScannerCore

@Suite struct LocalizationTests {
    /// The app must show Russian regardless of the system language
    /// (design §15): the resolver forces the ru localization.
    @Test func russianStringsResolve() {
        #expect(loc("Premarket Filter 1") == "Премаркет Фильтр 1")
        #expect(loc("Regular Session — Filter 2") == "Регулярная сессия — Фильтр 2")
        #expect(loc("Remove marking") == "Снять пометку")
        #expect(loc("No stocks match the filter") == "Нет акций по фильтру")
        #expect(loc("Data delayed 15 min") == "с задержкой 15 мин")
        #expect(loc("Only stocks") == "Только акции")
        #expect(loc("Reset all markings") == "Сбросить все пометки")
        #expect(loc("No colour") == "Без цвета")
        #expect(locf("Mark %@", loc("Yellow")) == "Пометить: Жёлтый")
        #expect(locf("Open %@ on TradingView", "WETO") == "Открыть WETO на TradingView")
        #expect(loc("Chart links") == "Ссылки на графики")
    }

    @Test func missingTranslationFallsBackToEnglishKey() {
        #expect(loc("No such key in the catalog") == "No such key in the catalog")
    }
}
