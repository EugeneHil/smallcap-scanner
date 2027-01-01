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

    /// Test hook: when set, the next request takes its result but holds it
    /// back until `release()` — a slow network.
    var suspendNext = false
    private(set) var suspended: [CheckedContinuation<Void, Never>] = []

    func enqueue(_ result: Result<ScanResponse, ScanError>) {
        queue.append(result)
    }

    func release() {
        let continuations = suspended
        suspended = []
        for continuation in continuations { continuation.resume() }
    }

    func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse {
        calls.append(Call(request: request, cookie: cookie))
        guard !queue.isEmpty else {
            throw ScanError.badResponse("fake queue empty")
        }
        let result = queue.removeFirst()
        if suspendNext {
            suspendNext = false
            await withCheckedContinuation { suspended.append($0) }
        }
        return try result.get()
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

        // The switch itself sends the request.
        await model.select(.regular)
        #expect(defaults.string(forKey: "lastMode") == "regular")

        #expect(scanner.calls.count == 1)
        let call = try #require(scanner.calls.last)
        #expect(call.request.columns.map(\.key).contains("volume|5"))
        #expect(model.rows.map(\.ticker) == ["NU"])
    }

    @Test func freshModelWaitsForFirstAnswer() {
        let model = makeModel(scanner: FakeScanner())
        #expect(model.hasAnswer == false)
        #expect(model.status.phase == .loading)
        #expect(model.status.colour == .grey)
        #expect(model.status.headline == "Загрузка…")
        #expect(model.refreshInterval == 60)
    }

    @Test func modeSwitchClearsPreviousModeAndRequestsAtOnce() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            ScanRow(symbol: "NYSE:NU", values: [
                "name": .string("NU"),
                "volume|5": .number(7_240_707),
                "time": .number(Self.fridayOpen),
                "typespecs": .list(["common"]),
                "update_mode": .string("delayed_streaming_900"),
            ]),
        ])))
        // 09:30 New York: the regular session is live, the premarket is over.
        let model = makeModel(scanner: scanner, now: { TestDates.ny(2026, 11, 27, 9, 30) })
        await model.refresh(manual: true)
        model.setSort(key: "name")
        #expect(model.rows.count == 1)

        await model.select(.regular)

        // Nothing of the premarket is left under the regular columns.
        #expect(model.rows.map(\.ticker) == ["NU"])
        #expect(model.sessionDate == Date(timeIntervalSince1970: Self.fridayOpen))
        #expect(model.dataMode == .delayed15)
        #expect(model.lastError == nil)
        #expect(model.sortKey == Mode.regular.sortKey)
        #expect(model.sortAscending == false)
        #expect(scanner.calls.count == 2)
        #expect(try #require(scanner.calls.last).request.columns.map(\.key).contains("volume|5"))
        #expect(model.status.phase == .live)
    }

    @Test func modeSwitchClearsOldRowsBeforeTheAnswerArrives() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner)
        await model.refresh(manual: true)
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: []))) // reference request
        scanner.suspendNext = true

        let switching = Task { await model.select(.regular) }
        while scanner.suspended.isEmpty { await Task.yield() }

        // The regular request is in flight: no premarket rows, no premarket
        // session date behind a green live dot, a loading status instead.
        #expect(model.selectedMode == .regular)
        #expect(model.rows.isEmpty)
        #expect(model.sessionDate == nil)
        #expect(model.lastUpdate == nil)
        #expect(model.dataMode == nil)
        #expect(model.hasAnswer == false)
        #expect(model.status.phase == .loading)

        scanner.release()
        await switching.value
        #expect(model.rows.isEmpty) // the empty regular answer dated by the reference below
    }

    @Test(arguments: [
        Result<ScanResponse, ScanError>.success(ScanResponse(totalCount: 1, rows: [
            ScanRow(symbol: "NASDAQ:OLD", values: [
                "name": .string("OLD"),
                "premarket_volume": .number(9_000_000),
                "premarket_time": .number(1_795_770_000),
                "typespecs": .list(["common"]),
            ]),
        ])),
        .failure(.http(401)),
        .failure(.transport("timed out")),
    ])
    func staleAnswerOfPreviousModeIsDiscarded(oldOutcome: Result<ScanResponse, ScanError>) async throws {
        let scanner = FakeScanner()
        scanner.enqueue(oldOutcome)
        let model = makeModel(scanner: scanner)
        scanner.suspendNext = true

        let old = Task { await model.refresh(manual: true) }
        while scanner.suspended.isEmpty { await Task.yield() }

        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            ScanRow(symbol: "NYSE:NEW", values: [
                "name": .string("NEW"),
                "volume|5": .number(7_240_707),
                "time": .number(Self.fridayOpen),
                "typespecs": .list(["common"]),
                "update_mode": .string("streaming"),
            ]),
        ])))
        await model.select(.regular)

        scanner.release()
        await old.value

        #expect(model.rows.map(\.ticker) == ["NEW"])
        #expect(model.sessionDate == Date(timeIntervalSince1970: Self.fridayOpen))
        #expect(model.dataMode == .realtime)
        #expect(model.lastError == nil)
        #expect(model.status.phase == .notStarted) // Saturday: no live claim
        #expect(model.isFetching == false)
    }

    @Test func overlappingRefreshIsNotStarted() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            ScanRow(symbol: "NASDAQ:AAPL", values: [
                "name": .string("AAPL"),
                "premarket_time": .number(Self.fridayPremarket),
                "time": .number(Self.fridayOpen),
            ]),
        ])))
        let model = makeModel(scanner: scanner)
        scanner.suspendNext = true
        #expect(model.isFetching == false)

        let first = Task { await model.refresh(manual: true) }
        while scanner.suspended.isEmpty { await Task.yield() }
        #expect(model.isFetching == true)

        await model.refresh(manual: true) // dropped: one request at a time
        await model.autoTick()            // same
        #expect(scanner.calls.count == 1)

        scanner.release()
        await first.value
        #expect(scanner.calls.count == 2) // the row-less answer's reference request
        #expect(model.isFetching == false)
    }

    @Test(arguments: [
        (ScanError.http(401), ScanError.Kind.cookieRejected),
        (ScanError.http(429), ScanError.Kind.throttled),
        (ScanError.http(503), ScanError.Kind.connection),
        (ScanError.transport("no connection"), ScanError.Kind.connection),
    ])
    func modelKeepsTheTypedError(error: ScanError, kind: ScanError.Kind) async {
        let scanner = FakeScanner()
        scanner.enqueue(.failure(error))
        let model = makeModel(scanner: scanner)
        await model.refresh(manual: true)
        #expect(model.lastError == error)
        #expect(model.lastError?.kind == kind)
        #expect(model.hasAnswer == true)
        #expect(model.refreshInterval == 30)
    }

    @Test func errorFromNonScannerErrorIsTypedAsTransport() async {
        struct Odd: Error {}
        let scanner = OddScanner(error: Odd())
        let model = ScreenerModel(
            scanner: scanner, defaults: freshDefaults(), cookieStore: FakeCookieStore(value: nil),
            now: { TestDates.ny(2026, 11, 28, 12, 0) }
        )
        await model.refresh(manual: true)
        #expect(model.lastError == .transport("Odd()"))
    }

    @Test func refreshIntervalFollowsThePolicy() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 1, rows: [
            row("NASDAQ:WETO", volume: 51_999_241, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        // Friday 07:42 New York: premarket in progress.
        let model = makeModel(scanner: scanner, now: { TestDates.ny(2026, 11, 27, 7, 42) })
        await model.refresh(manual: true)
        #expect(model.refreshInterval == 8)

        scanner.enqueue(.failure(.http(429)))
        await model.refresh(manual: true)
        #expect(model.refreshInterval == 30)

        // After the mode switch the interval is the new mode's, without an answer yet.
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        await model.select(.regular)
        #expect(model.refreshInterval == 60) // 07:42 is before the regular session
    }

    @Test func markedRowCountsOnlyTheCurrentTable() async throws {
        let scanner = FakeScanner()
        scanner.enqueue(.success(ScanResponse(totalCount: 2, rows: [
            row("NASDAQ:A", volume: 300, typespecs: ["common"], stamp: Self.fridayPremarket),
            row("NASDAQ:B", volume: 200, typespecs: ["common"], stamp: Self.fridayPremarket),
        ])))
        let model = makeModel(scanner: scanner)
        #expect(model.markedRowCount == 0)

        await model.refresh(manual: true)
        model.markings.set(.red, for: "A")
        model.markings.set(.blue, for: "Z") // marked, but not in the table
        #expect(model.markings.markedCount == 2)
        #expect(model.markedRowCount == 1)

        model.markings.clear("A")
        #expect(model.markedRowCount == 0)
        #expect(model.markings.markedCount == 1)
    }

    @Test func invertedPriceRangeIsDetected() {
        #expect(Thresholds(volumeMin: 1, priceMin: 5, priceMax: 5, changeMin: 0).isPriceRangeInverted)
        #expect(Thresholds(volumeMin: 1, priceMin: 6, priceMax: 5, changeMin: 0).isPriceRangeInverted)
        #expect(!Thresholds(volumeMin: 1, priceMin: 4.9, priceMax: 5, changeMin: 0).isPriceRangeInverted)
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
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: []))) // reference request
        let model = makeModel(scanner: scanner, defaults: defaults)

        var thresholds = Mode.regular.defaultThresholds
        thresholds.volumeMin = 3_000_000
        model.setThresholds(thresholds, for: .regular)
        await model.select(.regular)
        #expect(model.thresholds[.regular] == thresholds)

        model.resetFilters()
        #expect(model.thresholds[.regular] == Mode.regular.defaultThresholds)

        // The reset is applied with one request carrying the defaults.
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        scanner.enqueue(.success(ScanResponse(totalCount: 0, rows: [])))
        await model.refreshAfterFilterEdit()
        #expect(scanner.calls.count == 4)
        let body = try JSONSerialization.jsonObject(with: scanner.calls[2].request.httpBody) as? [String: Any]
        let filters = try #require(body?["filter"] as? [[String: Any]])
        #expect((filters[2]["right"] as? Double) == Mode.regular.defaultThresholds.volumeMin)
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

/// A scanner that fails with an error of its own, outside `ScanError`.
private final class OddScanner: TradingViewScanner, @unchecked Sendable {
    let error: any Error
    init(error: any Error) { self.error = error }
    func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse {
        throw error
    }
}
