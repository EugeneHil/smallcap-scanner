import Testing
import Foundation
@testable import SmallCapScannerCore

@Suite struct StatusAndPolicyTests {
    /// 1795770000 = Fri 2026-11-27 04:00 New York (premarket start).
    private static let fridayPremarket = Date(timeIntervalSince1970: 1_795_770_000)
    /// 1795683600 = Thu 2026-11-26 04:00 New York.
    private static let thursdayPremarket = Date(timeIntervalSince1970: 1_795_683_600)

    private static func ny(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        var components = DateComponents()
        components.year = y
        components.month = mo
        components.day = d
        components.hour = h
        components.minute = mi
        components.timeZone = TimeZone(identifier: "America/New_York")!
        return Calendar(identifier: .gregorian).date(from: components)!
    }

    private static let friday0742 = ny(2026, 11, 27, 7, 42)
    private static let friday1030 = ny(2026, 11, 27, 10, 30)
    private static let friday1000 = ny(2026, 11, 27, 10, 0)
    private static let friday1630 = ny(2026, 11, 27, 16, 30)
    private static let saturday1200 = ny(2026, 11, 28, 12, 0)
    private static let tuesday0800 = ny(2026, 12, 1, 8, 0)

    @Test func livePremarket() {
        let status = SessionStatusCalculator.status(
            now: Self.friday0742, mode: .premarket,
            sessionDate: Self.fridayPremarket, lastError: nil
        )
        #expect(status.phase == .live)
        #expect(status.colour == .green)
        #expect(status.headline == "Премаркет · 07:42 ET")
        #expect(status.banner == nil)
    }

    @Test func overForTodayPremarket() {
        let status = SessionStatusCalculator.status(
            now: Self.friday1030, mode: .premarket,
            sessionDate: Self.fridayPremarket, lastError: nil
        )
        #expect(status.phase == .overForToday)
        #expect(status.colour == .grey)
        #expect(status.headline == "Премаркет завершён · данные за сегодня")
        #expect(status.banner == nil)
    }

    @Test func liveRegular() {
        let status = SessionStatusCalculator.status(
            now: Self.friday1000, mode: .regular,
            sessionDate: Date(timeIntervalSince1970: 1_795_789_800), lastError: nil
        )
        #expect(status.phase == .live)
        #expect(status.headline == "Регулярная сессия · 10:00 ET")
    }

    @Test func overForTodayRegular() {
        let status = SessionStatusCalculator.status(
            now: Self.friday1630, mode: .regular,
            sessionDate: Date(timeIntervalSince1970: 1_795_789_800), lastError: nil
        )
        #expect(status.phase == .overForToday)
        #expect(status.headline == "Сессия закрыта · данные за сегодня")
    }

    @Test func notStartedWeekendShowsBanner() {
        let status = SessionStatusCalculator.status(
            now: Self.saturday1200, mode: .premarket,
            sessionDate: Self.fridayPremarket, lastError: nil
        )
        #expect(status.phase == .notStarted)
        #expect(status.colour == .grey)
        #expect(status.headline == "Рынок закрыт")
        #expect(status.banner == "Показан премаркет за пятницу, 27 ноября")
    }

    @Test func notStartedWeekdayWithStaleDataShowsBanner() {
        let status = SessionStatusCalculator.status(
            now: Self.tuesday0800, mode: .premarket,
            sessionDate: Self.fridayPremarket, lastError: nil
        )
        #expect(status.phase == .notStarted)
        #expect(status.banner == "Показан премаркет за пятницу, 27 ноября")
    }

    @Test func notStartedRegularShowsSessionBanner() {
        let status = SessionStatusCalculator.status(
            now: Self.saturday1200, mode: .regular,
            sessionDate: Date(timeIntervalSince1970: 1_795_789_800), lastError: nil
        )
        #expect(status.phase == .notStarted)
        #expect(status.banner == "Показана сессия за пятницу, 27 ноября")
    }

    @Test func notStartedWithoutSessionDateHasNoBanner() {
        let status = SessionStatusCalculator.status(
            now: Self.saturday1200, mode: .premarket,
            sessionDate: nil, lastError: nil
        )
        #expect(status.phase == .notStarted)
        #expect(status.banner == nil)
    }

    @Test func errorShowsRedHeadlineWithBackoff() {
        let status = SessionStatusCalculator.status(
            now: Self.friday0742, mode: .premarket,
            sessionDate: Self.fridayPremarket, lastError: .http(500)
        )
        #expect(status.phase == .error)
        #expect(status.colour == .red)
        #expect(status.headline == "Нет связи · повтор через 30 с")
    }

    @Test(arguments: [
        (ScanError.http(401), "Cookie не действует · повтор через 30 с"),
        (ScanError.http(403), "Cookie не действует · повтор через 30 с"),
        (ScanError.http(429), "Слишком много запросов · повтор через 30 с"),
        (ScanError.http(500), "Нет связи · повтор через 30 с"),
        (ScanError.http(404), "Нет связи · повтор через 30 с"),
        (ScanError.transport("timed out"), "Нет связи · повтор через 30 с"),
        (ScanError.badResponse("no columns"), "Нет связи · повтор через 30 с"),
    ])
    func errorHeadlineNamesTheCause(error: ScanError, headline: String) {
        let status = SessionStatusCalculator.status(
            now: Self.friday0742, mode: .regular, sessionDate: nil, lastError: error
        )
        #expect(status.phase == .error)
        #expect(status.colour == .red)
        #expect(status.headline == headline)
    }

    @Test func errorKinds() {
        #expect(ScanError.http(401).kind == .cookieRejected)
        #expect(ScanError.http(403).kind == .cookieRejected)
        #expect(ScanError.http(429).kind == .throttled)
        #expect(ScanError.http(500).kind == .connection)
        #expect(ScanError.transport("x").kind == .connection)
        #expect(ScanError.badResponse("x").kind == .connection)
    }

    @Test func loadingStatusIsNeutral() {
        #expect(SessionStatus.loading.phase == .loading)
        #expect(SessionStatus.loading.colour == .grey)
        #expect(SessionStatus.loading.headline == "Загрузка…")
        #expect(SessionStatus.loading.banner == nil)
    }

    @Test func modeCarriesItsStatusTexts() {
        // The calculator reads every text from the mode: a third mode needs no new branch.
        #expect(Mode.premarket.liveHeadlineKey == "Premarket · %@ ET")
        #expect(Mode.regular.liveHeadlineKey == "Regular session · %@ ET")
        #expect(Mode.premarket.overHeadlineKey == "Premarket over · today's data")
        #expect(Mode.regular.overHeadlineKey == "Session closed · today's data")
        #expect(Mode.premarket.staleBannerKey == "Showing premarket for %@")
        #expect(Mode.regular.staleBannerKey == "Showing session for %@")
        #expect(Mode.premarket.priceFilterKey == "premarket_close")
        #expect(Mode.premarket.changeFilterKey == "premarket_change")
        #expect(Mode.regular.priceFilterKey == "close")
        #expect(Mode.regular.changeFilterKey == "change_from_open")
    }

    @Test func refreshIntervals() {
        // Fast: weekday in window with today's session data.
        #expect(RefreshPolicy.seconds(now: Self.friday0742, mode: .premarket, sessionDate: Self.fridayPremarket, failed: false) == 8)
        #expect(RefreshPolicy.seconds(now: Self.friday1000, mode: .regular, sessionDate: Date(timeIntervalSince1970: 1_795_789_800), failed: false) == 4)
        // Slow: weekend, and weekday before the first fresh response.
        #expect(RefreshPolicy.seconds(now: Self.saturday1200, mode: .premarket, sessionDate: Self.fridayPremarket, failed: false) == 60)
        #expect(RefreshPolicy.seconds(now: Self.friday0742, mode: .premarket, sessionDate: Self.thursdayPremarket, failed: false) == 60)
        // Slow: outside the window even with today's data.
        #expect(RefreshPolicy.seconds(now: Self.friday1030, mode: .premarket, sessionDate: Self.fridayPremarket, failed: false) == 60)
        // Backoff after a failure beats everything.
        #expect(RefreshPolicy.seconds(now: Self.friday0742, mode: .premarket, sessionDate: Self.fridayPremarket, failed: true) == 30)
    }

    @Test func dataModeMapping() {
        #expect(DataMode.from("delayed_streaming_900") == .delayed15)
        #expect(DataMode.from("streaming") == .realtime)
        #expect(DataMode.from("some_new_mode") == .other("some_new_mode"))
        #expect(DataMode.from(nil) == .other("—"))

        #expect(DataMode.delayed15.label == "с задержкой 15 мин")
        #expect(DataMode.delayed15.colour == .amber)
        #expect(DataMode.realtime.label == "реальное время")
        #expect(DataMode.realtime.colour == .green)
        let other = DataMode.other("some_new_mode")
        #expect(other.label == "some_new_mode")
        #expect(other.colour == .grey)
    }
}
