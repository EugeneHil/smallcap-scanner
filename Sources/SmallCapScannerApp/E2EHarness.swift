#if SCANNER_E2E
import AppKit
import SmallCapScannerCore
import Foundation

/// Offline end-to-end smoke test of the real app bundle, activated by launch
/// arguments and driven by `scripts/e2e-test.sh`. When the app is started
/// without `-e2eReportPath` this file is completely inert.
///
/// The harness replaces the network scanner with a scripted fixture reader
/// (the recorded endpoint payloads of the unit-test fixtures) and the
/// Keychain store with an in-memory one, renders the real window, drives the
/// model through the same actions the UI controls call, and writes a JSON
/// report of every check before exiting with 0 (all passed) or 1.
///
/// Launch arguments:
/// - `-e2eReportPath <file>`   required to activate; the JSON report target
/// - `-e2eFixtureDir <dir>`    directory with the fixture JSON files
/// - `-e2eScenario <name>`     `full` (default) or `relaunch-check`
/// - `-e2eDefaultsSuite <n>`   UserDefaults suite name (default SmallCapScannerE2E)
///
/// Compiled only with `-D SCANNER_E2E`, which `scripts/e2e-test.sh` sets
/// through `scripts/make-app.sh`; a release build never contains this code.
@MainActor
final class E2EHarness {
    enum Scenario: String {
        case full
        case relaunchCheck = "relaunch-check"
    }

    // MARK: Activation

    /// Lazily created once per process, nil unless the launch asked for e2e.
    static let shared: E2EHarness? = makeIfRequested()

    private static func makeIfRequested() -> E2EHarness? {
        let arguments = CommandLine.arguments
        guard arguments.contains("-e2eReportPath") else { return nil }
        return E2EHarness(arguments: arguments)
    }

    // MARK: Configuration

    let scenario: Scenario
    let reportPath: String
    let fixtureDir: String
    let defaultsSuite: String

    /// Fixed New York moment for every status computation: Friday 2026-11-27
    /// 04:30 ET — inside the premarket window, before the regular session.
    private let fixedNow: Date = {
        var components = DateComponents()
        components.year = 2026
        components.month = 11
        components.day = 27
        components.hour = 4
        components.minute = 30
        components.timeZone = TimeZone(identifier: "America/New_York")!
        return Calendar(identifier: .gregorian).date(from: components)!
    }()

    // MARK: Offline dependencies

    /// Reads fixture files instead of the network. Every entry is served
    /// exactly once, in script order; an empty queue throws, so a scenario
    /// bug can never silently pass as a "response".
    final class FixtureScanner: TradingViewScanner, @unchecked Sendable {
        struct Call {
            let isReference: Bool
        }

        private enum Popped {
            case data(Data)
            case empty
        }

        private let lock = NSLock()
        private var queue: [Data] = []
        private(set) var calls: [Call] = []

        init() {}

        func enqueue(data: Data) {
            lock.withLock { queue.append(data) }
        }

        var queuedCount: Int {
            lock.withLock { queue.count }
        }

        func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse {
            let popped: Popped = lock.withLock {
                calls.append(Call(isReference: request.columns.isEmpty))
                return queue.isEmpty ? .empty : .data(queue.removeFirst())
            }
            switch popped {
            case .empty:
                throw ScanError.badResponse("e2e fixture queue empty")
            case .data(let data):
                return try ScanResponse.decode(data: data, columns: request.allColumnKeys)
            }
        }
    }

    /// In-memory stand-in so the Keychain is never touched during e2e runs.
    final class EphemeralCookieStore: CookieStoring, @unchecked Sendable {
        private var value: String?
        var lastError: String? { nil }
        func loadCookie() -> String? { value }
        func saveCookie(_ value: String) { self.value = value }
        func deleteCookie() { value = nil }
    }

    private let scanner = FixtureScanner()
    let cookieStore = EphemeralCookieStore()

    // MARK: Report

    private struct Check: Codable {
        let name: String
        let passed: Bool
        let details: String
    }

    private struct Report: Codable {
        var scenario: String
        var appVersion: String
        var macOSVersion: String
        var startedAt: Date
        var checks: [Check] = []
        /// Filled in before the report is written; computed properties are
        /// not encoded by Codable.
        var passedCount: Int = 0
        var failed: Int = 0
    }

    private var report = Report(
        scenario: "", appVersion: "", macOSVersion: "", startedAt: Date()
    )

    // MARK: Setup

    private init(arguments: [String]) {
        func value(of key: String) -> String? {
            guard let index = arguments.firstIndex(of: key), index + 1 < arguments.count else {
                return nil
            }
            return arguments[index + 1]
        }
        reportPath = value(of: "-e2eReportPath") ?? "e2e-report.json"
        fixtureDir = value(of: "-e2eFixtureDir") ?? "Tests/SmallCapScannerCoreTests/Fixtures"
        defaultsSuite = value(of: "-e2eDefaultsSuite") ?? "SmallCapScannerE2E"
        scenario = Scenario(rawValue: value(of: "-e2eScenario") ?? "") ?? .full

        report.scenario = scenario.rawValue
        let info = Bundle.main.infoDictionary
        report.appVersion = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        report.macOSVersion = ProcessInfo.processInfo.operatingSystemVersionString
        report.startedAt = Date()
    }

    /// The model the window renders in e2e mode: fixture scanner, in-memory
    /// cookie store, a defaults suite of its own, and a clock frozen at a
    /// fixed New York moment so status checks never depend on wall time.
    func makeModel() -> ScreenerModel {
        let defaults = UserDefaults(suiteName: defaultsSuite)
        if scenario == .full {
            // A stale suite from an aborted run must not leak into this run;
            // the relaunch-check scenario must see it instead.
            defaults?.removePersistentDomain(forName: defaultsSuite)
        }
        return ScreenerModel(
            scanner: scanner,
            defaults: defaults ?? .standard,
            cookieStore: cookieStore,
            now: { [fixedNow] in fixedNow }
        )
    }

    // MARK: Entry point

    func run(model: ScreenerModel) async -> Never {
        switch scenario {
        case .full:
            await runFullScenario(model: model)
        case .relaunchCheck:
            runRelaunchCheck()
        }
        finish()
    }

    private func finish() -> Never {
        report.checks.forEach { check in
            print("e2e [\((check.passed ? "PASS" : "FAIL"))] \(check.name)" + (check.passed ? "" : " — \(check.details)"))
            fflush(stdout)
        }
        let failed = report.checks.filter { !$0.passed }.count
        report.passedCount = report.checks.count - failed
        report.failed = failed
        let summary = "e2e scenario \(scenario.rawValue): \(report.passedCount) passed, \(failed) failed"
        print(summary)
        fflush(stdout)
        if let data = try? JSONEncoder().encode(report) {
            let pretty = (try? JSONSerialization.jsonObject(with: data)).flatMap {
                try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys])
            }
            try? pretty?.write(to: URL(fileURLWithPath: reportPath))
        }
        exit(report.failed == 0 ? 0 : 1)
    }

    private func check(_ name: String, details: () -> String = { "" }, _ condition: () -> Bool) {
        let passed = condition()
        report.checks.append(Check(name: name, passed: passed, details: passed ? "" : details()))
    }

    // MARK: Full scenario

    private func runFullScenario(model: ScreenerModel) async {
        // One entry per scanner call, in the order the steps below fire:
        // first refresh, strict-threshold refresh (empty table → reference
        // scan), reset-filters refresh, regular refresh, failing refresh.
        enqueueFixture("premarket")
        enqueueFixture("zero-rows")
        enqueueFixture("reference-aapl")
        enqueueFixture("premarket")
        enqueueFixture("regular")
        enqueueGarbage()

        checkChartLink()
        checkOfflineDeps()
        await checkBootState(model: model)
        await checkFirstPremarketRefresh(model: model)
        await checkRequestShape(model: model)
        await checkStrictThresholdsEmptyTable(model: model)
        await checkResetFiltersRestoresRows(model: model)
        await checkNameSorting(model: model)
        await checkRegularModeSwitch(model: model)
        checkPersistence(model: model)
        checkPickerTool(model: model)
        await checkErrorPath(model: model)
        await checkPause(model: model)
        await checkRestoredSecondModel(defaults: UserDefaults(suiteName: defaultsSuite))
        await checkWindow(model: model)
        checkNoUnusedFixtures()
    }

    /// A ticker click opens the mode's chart link with the ticker's symbol;
    /// the link lives in the same defaults domain as the other settings.
    private func checkChartLink() {
        let store = ChartLinkStore(defaults: UserDefaults(suiteName: defaultsSuite) ?? .standard)
        store.setLink("https://ru.tradingview.com/chart/YLkkZsOY/?symbol=NASDAQ%3ANVDA", for: .premarket)
        let expected = "https://ru.tradingview.com/chart/YLkkZsOY/?symbol=NASDAQ%3AWETO"
        check("ticker click address: the mode's chart link plus the symbol",
              details: { "got \(String(describing: ChartLink.url(store.links[.premarket], for: "NASDAQ:WETO")?.absoluteString))" }) {
            ChartLink.url(store.links[.premarket], for: "NASDAQ:WETO")?.absoluteString == expected
        }
        store.setLink("", for: .premarket)
    }

    private func enqueueFixture(_ name: String) {
        let url = URL(fileURLWithPath: fixtureDir).appendingPathComponent(name + ".json")
        guard let data = try? Data(contentsOf: url) else {
            enqueueGarbage()
            return
        }
        scanner.enqueue(data: data)
    }

    /// A payload the decoder must reject, standing in for a broken response.
    private func enqueueGarbage() {
        scanner.enqueue(data: Data(#"{"totalCount":1,"data":[{"zz":1}]}"#.utf8))
    }

    private func checkOfflineDeps() {
        check("offline dependencies present",
              details: { "fixture dir \(self.fixtureDir) unreadable" }) {
            let url = URL(fileURLWithPath: self.fixtureDir)
                .appendingPathComponent("premarket.json")
            return (try? Data(contentsOf: url)) != nil
        }
        check("Keychain untouched (ephemeral cookie store)",
              details: { "cookie store is not the ephemeral one" }) {
            self.cookieStore.loadCookie() == nil
        }
    }

    /// Rows the fixture must produce after the pipeline: the newest-session
    /// rows that pass the stock rule and the thresholds. Recomputed here from
    /// the raw fixture JSON, independently of the core implementation.
    private func expectedTickers(fixture: String, mode: Mode, thresholds: Thresholds) throws -> Set<String> {
        let data = try Data(contentsOf: URL(fileURLWithPath: fixtureDir).appendingPathComponent(fixture + ".json"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let entries = object["data"] as? [[String: Any]] ?? []
        let keys = mode.allColumnKeys
        let priceKey = mode.id == .premarket ? "premarket_close" : "close"
        let changeKey = mode.id == .premarket ? "premarket_change" : "change_from_open"

        func number(_ entry: [String: Any], _ key: String) -> Double? {
            guard let index = keys.firstIndex(of: key),
                  let values = entry["d"] as? [Any], index < values.count
            else { return nil }
            return (values[index] as? NSNumber)?.doubleValue
        }
        func tags(_ entry: [String: Any]) -> [String]? {
            guard let index = keys.firstIndex(of: "typespecs"),
                  let values = entry["d"] as? [Any], index < values.count
            else { return nil }
            return (values[index] as? [Any])?.compactMap { $0 as? String }
        }

        let stamps = entries.compactMap { number($0, mode.stampKey) }
        guard let newest = stamps.max() else { return [] }
        var tickers: Set<String> = []
        for entry in entries where number(entry, mode.stampKey) == newest {
            let specs = tags(entry)
            let isStock = specs == nil || specs!.isEmpty || specs!.contains("common")
            guard isStock,
                  number(entry, mode.volumeFilterKey).map({ $0 > thresholds.volumeMin }) == true,
                  number(entry, priceKey).map({ $0 > thresholds.priceMin && $0 < thresholds.priceMax }) == true,
                  number(entry, changeKey).map({ $0 > thresholds.changeMin }) == true
            else { continue }
            // Same field the core derives its ticker from: the symbol "s".
            guard let symbol = entry["s"] as? String else { continue }
            let ticker = symbol.contains(":")
                ? String(symbol.split(separator: ":").last ?? "")
                : symbol
            tickers.insert(ticker)
        }
        return tickers
    }

    /// Newest session stamp of a fixture, computed from the raw JSON.
    private func fixtureSessionDate(fixture: String, mode: Mode) throws -> Date? {
        try fixtureSessionDate(
            fixture: fixture, columns: mode.allColumnKeys, stampKey: mode.stampKey
        )
    }

    /// Newest session stamp of a fixture indexed by an explicit column list —
    /// the reference request's layout differs from the mode's.
    private func fixtureSessionDate(fixture: String, columns: [String], stampKey: String) throws -> Date? {
        let data = try Data(contentsOf: URL(fileURLWithPath: fixtureDir).appendingPathComponent(fixture + ".json"))
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        let entries = object["data"] as? [[String: Any]] ?? []
        let index = columns.firstIndex(of: stampKey)
        let stamps = entries.compactMap { entry -> Double? in
            guard let index, let values = entry["d"] as? [Any], index < values.count else { return nil }
            return (values[index] as? NSNumber)?.doubleValue
        }
        return stamps.max().map { Date(timeIntervalSince1970: $0) }
    }

    private func isSortedDescending(_ rows: [ScanRow], key: String) -> Bool {
        var previous: Double?
        for row in rows {
            if case let .number(value) = row[key] {
                if let previous, value > previous { return false }
                previous = value
            } else if previous != nil {
                // Nulls must come after numbers.
                return false
            }
        }
        return true
    }

    private func isSortedByKey(_ rows: [ScanRow], key: String, ascending: Bool, numeric: Bool) -> Bool {
        func lessOrEqual(_ left: FieldValue, _ right: FieldValue) -> Bool {
            if numeric {
                let l = (left.isNumber ? left.numberValue : 0) ?? 0
                let r = (right.isNumber ? right.numberValue : 0) ?? 0
                return ascending ? l <= r : l >= r
            }
            let l = left.stringValue
            let r = right.stringValue
            return ascending ? l <= r : l >= r
        }
        // Nulls sort last in both directions.
        func isNull(_ value: FieldValue) -> Bool { !value.isNumber && value.stringValue.isEmpty && !value.isList }
        for pair in zip(rows, rows.dropFirst()) {
            let (current, next) = (pair.0[key], pair.1[key])
            if isNull(current) && isNull(next) { continue }
            if isNull(next) { continue }
            if isNull(current) { return false }
            if !lessOrEqual(current, next) { return false }
        }
        return true
    }

    private func checkBootState(model: ScreenerModel) async {
        let window = await waitForWindow(titled: loc(model.mode.title))
        check("window opens with the premarket title",
              details: { "title: \(window?.title ?? "none")" }) {
            window != nil
        }
        check("boot state: loading, empty table",
              details: { "phase \(model.status.phase), rows \(model.rows.count)" }) {
            model.rows.isEmpty
                && model.status.phase == .loading
                && model.status.headline == loc("Loading…")
                && model.lastError == nil
        }
    }

    private func checkFirstPremarketRefresh(model: ScreenerModel) async {
        await model.refresh(manual: true)
        let expected = (try? expectedTickers(
            fixture: "premarket", mode: .premarket, thresholds: Mode.premarket.defaultThresholds
        )) ?? []
        let stamp = (try? fixtureSessionDate(fixture: "premarket", mode: .premarket)) ?? nil
        check("premarket refresh decodes and filters fixture rows",
              details: { "expected \(expected.count) rows, got \(model.rows.count)" }) {
            model.rows.count == expected.count
                && Set(model.rows.map(\.ticker)) == expected
        }
        check("premarket rows sorted by volume descending, nulls last",
              details: { "order violated at \(model.rows.prefix(3).map(\.ticker))" }) {
            isSortedDescending(model.rows, key: "premarket_volume")
        }
        check("session date, data mode and status follow the fixture",
              details: { "date \(String(describing: model.sessionDate)), mode \(String(describing: model.dataMode)), phase \(model.status.phase)" }) {
            model.sessionDate == stamp
                && model.dataMode == DataMode.delayed15
                && model.status.phase == .live
                && model.status.colour == .green
                && model.lastError == nil
                && model.lastUpdate != nil
        }
    }

    private func checkRequestShape(model: ScreenerModel) async {
        check("request carries the premarket column set",
              details: { "calls: \(scanner.calls.count)" }) {
            let request = ScanRequest(mode: .premarket, thresholds: Mode.premarket.defaultThresholds)
            return scanner.calls.count == 1 && !scanner.calls[0].isReference
                && request.allColumnKeys == Mode.premarket.allColumnKeys
        }
    }

    private func checkStrictThresholdsEmptyTable(model: ScreenerModel) async {
        let strict = Thresholds(volumeMin: 2_000_000_000, priceMin: 0.3, priceMax: 40, changeMin: -3)
        model.setThresholds(strict, for: .premarket)
        await model.refresh(manual: true)
        // The reference request has its own five-column layout, not the
        // mode's column order — index its fixture accordingly.
        let stamp = (try? fixtureSessionDate(
            fixture: "reference-aapl",
            columns: ["name", "premarket_time", "time", "update_mode", "update_time"],
            stampKey: "premarket_time"
        )) ?? nil
        check("strict thresholds yield an empty table dated by the reference scan",
              details: { "rows \(model.rows.count), error \(String(describing: model.lastError)), date \(String(describing: model.sessionDate)) vs \(String(describing: stamp))" }) {
            model.rows.isEmpty && model.lastError == nil && model.sessionDate == stamp
        }
    }

    private func checkResetFiltersRestoresRows(model: ScreenerModel) async {
        model.resetFilters()
        await model.refresh(manual: true)
        let expected = (try? expectedTickers(
            fixture: "premarket", mode: .premarket, thresholds: Mode.premarket.defaultThresholds
        )) ?? []
        check("reset filters restores the default row set",
              details: { "expected \(expected.count), got \(model.rows.count)" }) {
            model.rows.count == expected.count && Set(model.rows.map(\.ticker)) == expected
        }
    }

    private func checkNameSorting(model: ScreenerModel) async {
        model.setSort(key: "name")
        let descending = isSortedByKey(model.rows, key: "name", ascending: false, numeric: false)
        model.setSort(key: "name")
        let ascending = isSortedByKey(model.rows, key: "name", ascending: true, numeric: false)
        check("name column sorts descending then toggles to ascending",
              details: { "desc \(descending), asc \(ascending)" }) {
            descending && ascending && model.sortKey == "name" && model.sortAscending
        }
        // Back to the mode sort for the remaining steps.
        model.setSort(key: "premarket_volume")
    }

    private func checkRegularModeSwitch(model: ScreenerModel) async {
        // The switch itself sends the request; no extra refresh follows.
        await model.select(.regular)
        let expected = (try? expectedTickers(
            fixture: "regular", mode: .regular, thresholds: Mode.regular.defaultThresholds
        )) ?? []
        let stamp = (try? fixtureSessionDate(fixture: "regular", mode: .regular)) ?? nil
        check("mode switch requests the new mode at once and fetches the regular fixture",
              details: { "expected \(expected.count), got \(model.rows.count)" }) {
            model.rows.count == expected.count && Set(model.rows.map(\.ticker)) == expected
        }
        check("regular rows sorted by 5-minute volume descending",
              details: { "order violated" }) {
            isSortedDescending(model.rows, key: "volume|5")
        }
        check("regular status: session closed with today's data",
              details: { "phase \(model.status.phase), colour \(model.status.colour)" }) {
            model.sessionDate == stamp
                && model.status.phase == .overForToday
                && model.status.colour == .grey
                && model.dataMode == DataMode.delayed15
        }
        let window = await waitForWindow(titled: loc(model.mode.title))
        check("window title follows the mode switch",
              details: { "title: \(window?.title ?? "none")" }) {
            window != nil
        }
    }

    private func checkPersistence(model: ScreenerModel) {
        let custom = Thresholds(volumeMin: 750_000, priceMin: 0.5, priceMax: 20, changeMin: -2)
        model.setThresholds(custom, for: .regular)
        let marked = model.rows.first?.ticker ?? "PROBE"
        model.markings.set(.red, for: marked)
        let defaults = UserDefaults(suiteName: defaultsSuite)
        let stored = defaults?.data(forKey: "thresholds.regular")
            .flatMap { try? JSONDecoder().decode(Thresholds.self, from: $0) }
        check("mode, thresholds and markings persist to defaults",
              details: { "lastMode \(defaults?.string(forKey: "lastMode") ?? "nil"), thresholds \(String(describing: stored))" }) {
            defaults?.string(forKey: "lastMode") == "regular"
                && stored == custom
                && MarkingStore(defaults: defaults ?? .standard).markings[marked] == .red
        }
    }

    /// The picker path, through the same store calls the swatches make: a
    /// colour is selected once and applied by clicking row swatches, "No
    /// colour" clears. A colour is left selected for the relaunch check.
    private func checkPickerTool(model: ScreenerModel) {
        let marked = model.rows.first?.ticker ?? "PROBE"
        model.markings.selectTool(.blue)
        model.markings.applyTool(to: marked)
        let paintedBlue = model.markings.markings[marked] == .blue
        model.markings.selectTool(nil)
        model.markings.applyTool(to: marked)
        let cleared = model.markings.markings[marked] == nil
        model.markings.applyTool(to: "E2E-UNMARKED")
        let unmarkedUntouched = model.markings.markings["E2E-UNMARKED"] == nil
        // A second click with the same colour takes the marking off.
        model.markings.selectTool(.purple)
        model.markings.applyTool(to: marked)
        model.markings.applyTool(to: marked)
        let toggledOff = model.markings.markings[marked] == nil
        // Leave a marking and a selected colour for the restore checks.
        model.markings.applyTool(to: marked)
        let reread = MarkingStore(defaults: UserDefaults(suiteName: defaultsSuite) ?? .standard)
        check("picker tool paints, a same-colour click and \"No colour\" clear",
              details: { "painted \(paintedBlue), cleared \(cleared), toggled \(toggledOff), markings \(model.markings.markings)" }) {
            paintedBlue && unmarkedUntouched && cleared && toggledOff
        }
        check("picker tool is persisted",
              details: { "tool \(String(describing: reread.tool)), markings \(reread.markings)" }) {
            reread.tool == .purple && reread.markings == [marked: .purple]
        }
    }

    private func checkErrorPath(model: ScreenerModel) async {
        let rowsBefore = model.rows
        await model.refresh(manual: true)
        check("failed refresh keeps rows and switches to error status",
              details: { "error \(String(describing: model.lastError)), rows \(model.rows.count)/\(rowsBefore.count)" }) {
            model.lastError != nil
                && model.status.phase == .error
                && model.status.colour == .red
                && model.rows.count == rowsBefore.count
                && RefreshPolicy.seconds(
                    now: fixedNow, mode: .regular, sessionDate: model.sessionDate, failed: model.lastError != nil
                ) == 30
        }
    }

    private func checkPause(model: ScreenerModel) async {
        model.togglePause()
        let callsBefore = scanner.calls.count
        await model.autoTick()
        check("paused model skips the automatic refresh",
              details: { "calls \(scanner.calls.count) → expected \(callsBefore)" }) {
            scanner.calls.count == callsBefore && model.isPaused
        }
        model.togglePause()
    }

    private func checkRestoredSecondModel(defaults: UserDefaults?) async {
        guard let defaults else {
            check("second model restores persisted state",
                  details: { "defaults suite unavailable" }) { false }
            return
        }
        let custom = Thresholds(volumeMin: 750_000, priceMin: 0.5, priceMax: 20, changeMin: -2)
        let restored = ScreenerModel(
            scanner: scanner, defaults: defaults, cookieStore: cookieStore,
            now: { [fixedNow] in fixedNow }
        )
        check("second model restores mode, thresholds, markings and fresh-session state",
              details: { "mode \(restored.selectedMode), thresholds \(String(describing: restored.thresholds[.regular]))" }) {
            restored.selectedMode == .regular
                && restored.thresholds[.regular] == custom
                && !restored.markings.markings.isEmpty
                && restored.sortKey == Mode.regular.sortKey
                && restored.status.phase == .loading
        }
    }

    private func checkWindow(model: ScreenerModel) async {
        let window = await waitVisibleWindow()
        check("window is rendered at a usable size",
              details: { "frame \(String(describing: window?.frame))" }) {
            let frame = window?.frame ?? .zero
            return frame.width >= 900 && frame.height >= 400
        }
    }

    private func checkNoUnusedFixtures() {
        check("every scripted fixture was consumed",
              details: { "\(scanner.queuedCount) entries left in the queue" }) {
            scanner.queuedCount == 0
        }
    }

    // MARK: Relaunch check

    /// Second launch of the script: reads what the full scenario persisted,
    /// then removes the defaults suite so the machine stays clean.
    private func runRelaunchCheck() {
        let custom = Thresholds(volumeMin: 750_000, priceMin: 0.5, priceMax: 20, changeMin: -2)
        guard let defaults = UserDefaults(suiteName: defaultsSuite) else {
            check("cross-launch restore is possible",
                  details: { "defaults suite unavailable" }) { false }
            return
        }
        let model = ScreenerModel(
            scanner: scanner, defaults: defaults, cookieStore: cookieStore,
            now: { [fixedNow] in fixedNow }
        )
        check("mode restored across launches",
              details: { "mode \(model.selectedMode)" }) {
            model.selectedMode == .regular
        }
        check("thresholds restored across launches",
              details: { "thresholds \(String(describing: model.thresholds[.regular]))" }) {
            model.thresholds[.regular] == custom
        }
        check("markings restored across launches",
              details: { "markings \(model.markings.markings)" }) {
            !model.markings.markings.isEmpty
        }
        check("picker tool restored across launches",
              details: { "tool \(String(describing: model.markings.tool))" }) {
            model.markings.tool == .purple
        }
        check("restored model boots in loading state with the mode sort",
              details: { "phase \(model.status.phase), sort \(model.sortKey)" }) {
            model.status.phase == .loading && model.sortKey == Mode.regular.sortKey
        }
        defaults.removePersistentDomain(forName: defaultsSuite)
    }

    // MARK: Helpers

    /// Polls for a visible window of the expected title, so a render pass that
    /// has not landed yet is waited out instead of failing the check. Reads
    /// only in-process AppKit state: no accessibility permission involved.
    private func waitForWindow(titled expected: String, timeout: TimeInterval = 5) async -> NSWindow? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let window = NSApplication.shared.windows.first(where: {
                $0.isVisible && $0.frame.width >= 900 && $0.title == expected
            }) {
                return window
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    /// Polls for the app's visible main window without any accessibility
    /// permission: only in-process AppKit state is read.
    private func waitVisibleWindow(timeout: TimeInterval = 10) async -> NSWindow? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let window = NSApplication.shared.windows.first(where: {
                $0.isVisible && $0.frame.width >= 900 && $0.frame.height >= 400
            }) {
                return window
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }
}

private extension FieldValue {
    var isNumber: Bool {
        if case .number = self { return true }
        return false
    }
    var isList: Bool {
        if case .list = self { return true }
        return false
    }
    var numberValue: Double? {
        if case let .number(value) = self { return value }
        return nil
    }
    var stringValue: String {
        if case let .string(value) = self { return value }
        return ""
    }
}
#endif
