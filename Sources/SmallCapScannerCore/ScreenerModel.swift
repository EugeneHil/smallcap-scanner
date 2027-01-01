import Foundation
import Observation

/// Where the TradingView session cookie lives (design §13): the Keychain in
/// the app, a fake in tests. Loading must never throw — a broken Keychain
/// degrades to anonymous requests. `lastError` is why the most recent
/// access failed, nil when it did not; only shown, never thrown.
public protocol CookieStoring: Sendable {
    var lastError: String? { get }
    func loadCookie() -> String?
    func saveCookie(_ value: String)
    func deleteCookie()
}

/// The observable state of the window (design §12): owns the polling loop,
/// applies the stock rule and session dating, sorts, and exposes rows, status,
/// data mode, last update time and the last error.
@MainActor
@Observable
public final class ScreenerModel {
    // MARK: Persisted state

    private let defaults: UserDefaults
    private static let lastModeKey = "lastMode"
    private static func thresholdsKey(_ id: ModeID) -> String { "thresholds.\(id.rawValue)" }

    // MARK: Dependencies

    private let scanner: TradingViewScanner
    private let cookieStore: CookieStoring
    private let now: @Sendable () -> Date

    // MARK: Observable state

    public private(set) var selectedMode: ModeID
    public private(set) var thresholds: [ModeID: Thresholds]
    public private(set) var rows: [ScanRow] = []
    public private(set) var status: SessionStatus
    public private(set) var dataMode: DataMode?
    public private(set) var lastUpdate: Date?
    /// Why the latest request of the current mode failed, nil when it did not.
    public private(set) var lastError: ScanError?
    public private(set) var isPaused = false
    /// False until the current mode gets its first answer (a response or a
    /// failure): launch and the moment of a mode switch show "Loading…" then.
    public private(set) var hasAnswer = false
    /// True while a request is in flight; a second one is not started on top.
    public private(set) var isFetching = false
    /// Seconds until the next automatic request, by `RefreshPolicy` for the
    /// moment of the latest status recomputation.
    public private(set) var refreshInterval = 60
    /// Session date of the latest response (design §10), kept across failed
    /// refreshes and empty tables so the banner and policy stay correct.
    public private(set) var sessionDate: Date?
    /// Bumped by every mode switch; a request started under an older value is
    /// discarded, so the previous mode's answer or error never lands in the new one.
    private var generation = 0
    /// A filter edit arrived while a request was in flight; one more follows.
    private var filterEditPending = false
    public let markings: MarkingStore

    /// Not persisted (design §13): the session starts with the mode's sort.
    public private(set) var sortKey: String
    public private(set) var sortAscending = false

    /// The active mode's full preset.
    public var mode: Mode { Mode.premarket.mode(for: selectedMode) }

    /// The active mode's thresholds in effect: the stored ones or the defaults.
    public var activeThresholds: Thresholds { thresholds[selectedMode] ?? mode.defaultThresholds }

    /// Rows of the current table whose ticker is marked (design §9: how many
    /// rows are marked, not how many tickers are marked in total).
    public var markedRowCount: Int {
        rows.filter { markings.markings[$0.ticker] != nil }.count
    }

    public init(
        scanner: TradingViewScanner,
        defaults: UserDefaults,
        cookieStore: CookieStoring,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.scanner = scanner
        self.defaults = defaults
        self.cookieStore = cookieStore
        self.now = now
        self.markings = MarkingStore(defaults: defaults)

        let storedMode = defaults.string(forKey: Self.lastModeKey)
            .flatMap(ModeID.init(rawValue:)) ?? .premarket
        self.selectedMode = storedMode

        var storedThresholds: [ModeID: Thresholds] = [:]
        for id in ModeID.allCases {
            if let data = defaults.data(forKey: Self.thresholdsKey(id)),
               let decoded = try? JSONDecoder().decode(Thresholds.self, from: data) {
                storedThresholds[id] = decoded
            }
        }
        self.thresholds = storedThresholds
        self.sortKey = Mode.premarket.mode(for: storedMode).sortKey
        self.status = SessionStatus.loading
    }

    // MARK: Refresh cycle

    /// One automatic tick: a paused model only recomputes the status.
    public func autoTick() async {
        if isPaused {
            recomputeStatus()
            return
        }
        await refresh(manual: false)
    }

    /// One fetch-and-process cycle. A manual refresh works while paused
    /// (design §10). Does nothing while another request is in flight.
    public func refresh(manual: Bool) async {
        guard manual || !isPaused else { return }
        guard !isFetching else { return }
        await fetch()
        if filterEditPending && !isFetching {
            filterEditPending = false
            await fetch()
        }
        recomputeStatus()
    }

    /// A filter of the active mode changed (threshold popover closed or
    /// "Reset filters"): one request, not one per keystroke. Honours the pause,
    /// like the automatic ticks; if a request is in flight, the new request
    /// follows it.
    public func refreshAfterFilterEdit() async {
        if isFetching {
            filterEditPending = true
        } else {
            await refresh(manual: false)
        }
    }

    /// The endless poll loop: tick, sleep for the current policy interval.
    /// Holds a user-initiated activity so macOS App Nap cannot stretch the
    /// cadence while the window is in the background.
    public func run() async {
        let activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "SmallCap Scanner auto-refresh"
        )
        defer { ProcessInfo.processInfo.endActivity(activity) }
        while !Task.isCancelled {
            await autoTick()
            let seconds = refreshInterval
            try? await Task.sleep(for: .seconds(seconds))
        }
    }

    // MARK: Actions

    /// Switches the mode and asks for its data at once, without waiting for
    /// the loop's next tick: the previous mode's rows, session date and error
    /// are dropped first, so nothing of it shows under the new columns.
    public func select(_ id: ModeID) async {
        guard id != selectedMode else { return }
        selectedMode = id
        defaults.set(id.rawValue, forKey: Self.lastModeKey)
        sortKey = mode.sortKey
        sortAscending = false
        generation += 1
        hasAnswer = false
        filterEditPending = false
        rows = []
        sessionDate = nil
        dataMode = nil
        lastUpdate = nil
        lastError = nil
        recomputeStatus()
        await fetch()
        recomputeStatus()
    }

    public func setThresholds(_ thresholds: Thresholds, for id: ModeID) {
        self.thresholds[id] = thresholds
        if let data = try? JSONEncoder().encode(thresholds) {
            defaults.set(data, forKey: Self.thresholdsKey(id))
        }
    }

    /// "Reset filters": the defaults of the active mode (design §6). Follow
    /// it with `refreshAfterFilterEdit()` to apply them to the table.
    public func resetFilters() {
        setThresholds(mode.defaultThresholds, for: selectedMode)
    }

    /// Header click: a new column sorts descending, the same column toggles.
    public func setSort(key: String) {
        if key == sortKey {
            sortAscending.toggle()
        } else {
            sortKey = key
            sortAscending = false
        }
        rows = sortByCurrentSort(rows, mode: mode)
    }

    public func togglePause() {
        isPaused.toggle()
    }

    // MARK: Internals

    /// One request of the active mode. `generation` is read first and
    /// checked after every `await` (the timeout is 15 s, the user may switch
    /// the mode meanwhile); a stale request leaves no trace, not even
    /// `isFetching`, which by then belongs to the newer request.
    private func fetch() async {
        isFetching = true
        let generation = self.generation
        let mode = self.mode
        let request = ScanRequest(mode: mode, thresholds: activeThresholds)
        defer { if generation == self.generation { isFetching = false } }

        do {
            let cookie = cookieStore.loadCookie()
            let response = try await scanner.scan(request, cookie: cookie)
            guard generation == self.generation else { return }
            var processed = ScreenerPipeline.process(response, mode: mode)
            if processed.rows.isEmpty {
                // No rows carry a stamp: date the response via the reference
                // symbol (design §10).
                let referenceResponse = try await scanner.scan(.reference(mode), cookie: cookie)
                guard generation == self.generation else { return }
                processed.sessionDate = SessionDating.newestStamp(of: referenceResponse.rows, mode: mode)
            }
            rows = sortByCurrentSort(processed.rows, mode: mode)
            sessionDate = processed.sessionDate
            dataMode = DataMode.from(response.updateMode)
            lastUpdate = now()
            lastError = nil
        } catch {
            guard generation == self.generation else { return }
            lastError = error as? ScanError ?? .transport(String(describing: error))
        }
        hasAnswer = true
    }

    private func sortByCurrentSort(_ rows: [ScanRow], mode: Mode) -> [ScanRow] {
        let key = sortKey
        let ascending = sortAscending
        let spec = mode.columns.first { $0.key == key }
        let sortIsNumeric: Bool
        switch spec?.kind {
        case .ticker, .country: sortIsNumeric = false
        default: sortIsNumeric = true
        }
        let sorted = rows.sorted { left, right in
            let leftValue = left[key]
            let rightValue = right[key]
            // Null values always sort last (design §8).
            switch (leftValue, rightValue) {
            case (.null, .null): return false
            case (.null, _): return false
            case (_, .null): return true
            default: break
            }
            let result: Bool
            if sortIsNumeric {
                let l = number(of: leftValue) ?? 0
                let r = number(of: rightValue) ?? 0
                result = l < r
            } else {
                result = string(of: leftValue) < string(of: rightValue)
            }
            return ascending ? result : !result
        }
        return sorted
    }

    private func number(of value: FieldValue) -> Double? {
        if case let .number(n) = value { return n }
        return nil
    }

    private func string(of value: FieldValue) -> String {
        if case let .string(s) = value { return s }
        return ""
    }

    private func recomputeStatus() {
        let moment = now()
        status = hasAnswer
            ? SessionStatusCalculator.status(now: moment, mode: mode, sessionDate: sessionDate, lastError: lastError)
            : SessionStatus.loading
        refreshInterval = RefreshPolicy.seconds(
            now: moment, mode: mode, sessionDate: sessionDate, failed: hasAnswer && lastError != nil
        )
    }
}
