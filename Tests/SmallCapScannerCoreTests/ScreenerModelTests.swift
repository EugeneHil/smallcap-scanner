import Testing
import Foundation
@testable import SmallCapScannerCore

/// Scripted scanner: pops queued results and records every request.
final class FakeScanner: TradingViewScanner, @unchecked Sendable {
    struct Call {
        let request: ScanRequest
        let cookie: String?
    }

    private(set) var calls: [Call] = []
    private var queue: [Result<ScanResponse, ScanError>] = []

    func enqueue(_ result: Result<ScanResponse, ScanError>) {
        queue.append(result)
    }

    func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse {
        calls.append(Call(request: request, cookie: cookie))
        guard !queue.isEmpty else {
            throw ScanError.badResponse("fake queue empty")
        }
        return try queue.removeFirst().get()
    }
}

final class FakeCookieStore: CookieStoring, @unchecked Sendable {
    let value: String?
    init(value: String?) { self.value = value }
    var lastError: String? { nil }
    func loadCookie() -> String? { value }
    func saveCookie(_ value: String) {}
    func deleteCookie() {}
}


/// Fixed New York moments for the model tests (file-scope, so @Sendable
/// closures can read them without actor isolation).
private enum TestDates {
    static func ny(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        var components = DateComponents()
        components.year = y
        components.month = mo
        components.day = d
        components.hour = h
        components.minute = mi
        components.timeZone = TimeZone(identifier: "America/New_York")!
        return Calendar(identifier: .gregorian).date(from: components)!
    }
}

@MainActor
@Suite(.serialized) struct ScreenerModelTests {
    /// Fri 2026-11-27 04:00 New York (premarket stamp) / 09:30 (regular stamp).
    private static let fridayPremarket = 1_795_770_000.0
    private static let thursdayPremarket = 1_795_683_600.0
    private static let fridayOpen = 1_795_789_800.0

    private func freshDefaults() -> UserDefaults {
        let name = "ScreenerModelTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    private func row(
        _ symbol: String, volume: Double?, typespecs: [String]?, stamp: Double
    ) -> ScanRow {
        var values: [String: FieldValue] = ["name": .string(symbol)]
        values["premarket_volume"] = volume.map { .number($0) } ?? .null
        values["typespecs"] = typespecs.map { .list($0) } ?? .null
        values["premarket_time"] = .number(stamp)
        values["update_mode"] = .string("delayed_streaming_900")
        return ScanRow(symbol: symbol, values: values)
    }

    private func makeModel(
        scanner: FakeScanner, defaults: UserDefaults? = nil, cookie: String? = nil,
        now: @escaping @Sendable () -> Date = { TestDates.ny(2026, 11, 28, 12, 0) }
    ) -> ScreenerModel {
        ScreenerModel(
            scanner: scanner,
            defaults: defaults ?? freshDefaults(),
            cookieStore: FakeCookieStore(value: cookie),
            now: now
        )
    }

    @Test func successfulRefreshPopulatesRows() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 3, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
            row("NASDAQ:ETFNEW", volume: 99_999_999, typespecs: ["etf"], stamp: Self.fridayPremarket),
            row("NYSE:MU", volume: 1_000_000, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner, now: { TestDates.ny(2026, 11, 27, 7, 42) })

        await model.refresh(manual: true)

        // ETF dropped, sorted by the mode's sort key descending.
        #expect(model.rows.map(\.ticker) == ["WETO", "MU"])
        #expect(model.dataMode == .delayed15)
        #expect(model.lastUpdate != nil)
        #expect(model.lastError == nil)
        #expect(model.status.phase == .live)
        #expect(model.status.headline == "Премаркет · 07:42 ET")
    }

    @Test func emptyResponseFallsBackToReferenceRequest() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        let referenceRow = ScanRow(symbol: "NASDAQ:AAPL", values: [
            "name": .string("AAPL"),
            "premarket_time": .number(Self.fridayPremarket),
            "time": .number(Self.fridayOpen),
            "update_mode": .string("delayed_streaming_900"),
        ])
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [referenceRow])))
        let model = makeModel(scanner: scanner)

        await model.refresh(manual: true)

        #expect(scanner.calls.count == 2)
        let referenceCall = try #require(scanner.calls.last)
        #expect(referenceCall.request.allColumnKeys == ["name", "premarket_time", "time", "update_mode", "update_time"])
        #expect(model.rows.isEmpty)
        #expect(model.status.phase == .notStarted)
        #expect(model.status.banner == "Показан премаркет за пятницу, 27 ноября")
    }

    @Test func failureKeepsRowsAndSetsError() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        scanner.enqueue(.failure(.http(500)))
        let model = makeModel(scanner: scanner)

        await model.refresh(manual: true)
        #expect(model.rows.map(\.ticker) == ["WETO"])
        await model.refresh(manual: true)

        #expect(model.rows.map(\.ticker) == ["WETO"])
        #expect(model.lastError != nil)
        #expect(model.status.phase == .error)
    }

    @Test func staleSessionRowsDropped() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 2, rows: [
            row("NASDAQ:OLD", volume: 90_000_000, typespecs: ["common"], stamp: Self.thursdayPremarket),
            row("NASDAQ:NEW", volume: 10_000_000, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner)

        await model.refresh(manual: true)

        #expect(model.rows.map(\.ticker) == ["NEW"])
    }

    @Test func pauseStopsAutoTickButNotManualRefresh() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner)

        model.togglePause()
        await model.autoTick()
        #expect(scanner.calls.isEmpty)

        await model.refresh(manual: true)
        #expect(scanner.calls.count == 1)
    }

    @Test func modeSwitchChangesNextRequestAndPersists() async throws {
        let defaults = freshDefaults()
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            ScanRow(symbol: "NYSE:NU", values: [
                "name": .string("NU"),
                "volume|5": .number(7_240_707),
                "time": .number(Self.fridayOpen),
                "typespecs": .list(["common"]),
                "update_mode": .string("delayed_streaming_900"),
            ]),
        ])))
        let model = makeModel(scanner: scanner, defaults: defaults)

        model.select(.regular)
        #expect(defaults.string(forKey: "lastMode") == "regular")

        await model.refresh(manual: true)

        let call = try #require(scanner.calls.last)
        #expect(call.request.columns.map(\.key).contains("volume|5"))
        #expect(model.rows.map(\.ticker) == ["NU"])
    }

    @Test func thresholdEditRebuildsAndPersists() async throws {
        let defaults = freshDefaults()
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        let model = makeModel(scanner: scanner, defaults: defaults)

        var thresholds = Mode.premarket.defaultThresholds
        thresholds.volumeMin = 2_000_000
        model.setThresholds(thresholds, for: .premarket)

        await model.refresh(manual: true)

        let body = try JSONSerialization.jsonObject(with: scanner.calls[0].request.httpBody) as? [String: Any]
        let filters = try #require(body?["filter"] as? [[String: Any]])
        #expect((filters[2]["right"] as? Double) == 2_000_000)

        // A fresh model reads the edited thresholds back.
        let reloaded = makeModel(scanner: FakeScanner(), defaults: defaults)
        #expect(reloaded.thresholds[.premarket]?.volumeMin == 2_000_000)
    }

    @Test func resetFiltersRestoresModeDefaults() async throws {
        let defaults = freshDefaults()
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        let model = makeModel(scanner: scanner, defaults: defaults)

        var thresholds = Mode.regular.defaultThresholds
        thresholds.volumeMin = 3_000_000
        model.setThresholds(thresholds, for: .regular)
        model.select(.regular)
        model.resetFilters()

        #expect(model.thresholds[.regular] == Mode.regular.defaultThresholds)
    }

    @Test func cookieReachesScanner() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner, cookie: "SECRET")

        await model.refresh(manual: true)
        #expect(scanner.calls[0].cookie == "SECRET")

        // Without a stored cookie the model requests anonymously.
        let anonymousScanner = FakeScanner()
        anonymousScanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let anonymous = makeModel(scanner: anonymousScanner, cookie: nil)
        await anonymous.refresh(manual: true)
        #expect(anonymousScanner.calls[0].cookie == nil)
    }

    @Test func setSortTogglesAndReordersNullsLast() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 4, rows: [
            row("NASDAQ:B", volume: 100, typespecs: ["common"], stamp: Self.fridayPremarket),
            row("NASDAQ:A", volume: 300, typespecs: ["common"], stamp: Self.fridayPremarket),
            row("NASDAQ:C", volume: nil, typespecs: ["common"], stamp: Self.fridayPremarket),
            row("NASDAQ:D", volume: 200, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner)

        await model.refresh(manual: true)
        // Default sort: the mode's sort key, descending, nulls last.
        #expect(model.rows.map(\.ticker) == ["A", "D", "B", "C"])

        model.setSort(key: "premarket_volume") // same key → toggle ascending
        #expect(model.rows.map(\.ticker) == ["B", "D", "A", "C"])

        model.setSort(key: "premarket_volume") // toggle back to descending
        #expect(model.rows.map(\.ticker) == ["A", "D", "B", "C"])

        model.setSort(key: "name") // new column → descending by name, nulls unaffected
        #expect(model.rows.map(\.ticker) == ["D", "C", "B", "A"])
    }

    @Test func freshModelRestoresLastMode() {
        let defaults = freshDefaults()
        defaults.set("regular", forKey: "lastMode")
        let model = makeModel(scanner: FakeScanner(), defaults: defaults)
        #expect(model.selectedMode == .regular)
    }
}
