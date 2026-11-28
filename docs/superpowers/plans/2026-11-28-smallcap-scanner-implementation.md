# SmallCap Scanner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One macOS app, "SmallCap Scanner", that reproduces two TradingView screener modes (premarket, regular session) as live sortable tables with session-status labelling, editable thresholds, ticker colour markings, an opt-in TradingView cookie, and a `scan` CLI tool — from a Swift Package with no third-party dependencies.

**Architecture:** Swift Package with three targets: `SmallCapScannerCore` (pure logic + polling model, fully unit-tested against recorded endpoint fixtures), `SmallCapScannerApp` (thin SwiftUI shell, custom grid table), `ScanCLI` (the `scan` verification tool). Everything user-facing is Russian, resolved from a String Catalog through a bundle that forces Russian regardless of the system language.

**Tech Stack:** Swift 6.4 (Xcode 27), swift-tools-version 6.0 (Swift 6 language mode), SwiftUI/AppKit on macOS 14+, Swift Testing (`import Testing`), URLSession, UserDefaults, Keychain.

**Spec:** `docs/superpowers/specs/2026-11-28-premarket-screener-design.md` (APPROVED). Section 3 holds probe-verified endpoint facts — trust them, never invent column names.

## Global Constraints

- Repo language English (code, comments, commits). UI text is Russian: English source keys in `Localizable.xcstrings`, Russian translations, resolved via a bundle that forces Russian.
- Names: repository `smallcap-scanner`, app bundle `SmallCap Scanner.app`, Swift package/product `SmallCapScanner`, CLI product `scan`.
- No third-party dependencies. `swift build` and `swift test` must pass before any success claim.
- Endpoint `POST https://scanner.tradingview.com/america/scan`; responses are `{"totalCount":N,"data":[{"s":"NASDAQ:WETO","d":[...]}]}` where `d` is positional over the request's `columns`.
- Verified facts (design §3): exchange codes are exactly `NASDAQ`, `NYSE`, `AMEX`; `typespecs has_none_of ["etf"]` works server-side; columns with a frame are `name|minutes` (`volume|5` valid); `premarket_time`/`time` are epoch stamps; anonymous rows carry `update_mode = "delayed_streaming_900"`; unknown names return `null` silently.
- Mode 1 (premarket): `premarket_volume > 1 000 000`, `premarket_close` 0.3–40, `premarket_change > −3`; columns `name, premarket_volume, float_shares_outstanding, premarket_close, premarket_change, market_cap_calc, country`; sort `premarket_volume` desc; stamp `premarket_time`; window weekdays 04:00–09:30 NY; fast interval 8 s.
- Mode 2 (regular): `volume|5 > 500 000`, `close` 0.3–40, `change_from_open > −5`; columns `name, volume|5, float_shares_outstanding, change_from_open, close, country, market_cap_calc`; sort `volume|5` desc; stamp `time`; window weekdays 09:30–16:00 NY; fast interval 4 s.
- Hidden columns appended after display columns, in this order: `typespecs`, `update_mode`, `update_time`, then the mode's stamp (`premarket_time` or `time`).
- Stock rule (client-side, both modes): keep rows whose `typespecs` contains `common` or is untagged (empty/missing/null); drop everything else.
- Refresh: fast only when (weekday in NY) ∧ (inside the mode's window) ∧ (response session date is today in NY); otherwise 60 s; 30 s after a failed request. Pause stops automatic refresh only; manual refresh always works.
- Persistence: last mode + per-mode thresholds + ticker markings in `UserDefaults`; session cookie in the Keychain, never in the repo or logs.
- Session dating: response session date = newest stamp among its rows (epoch equality); rows with an older stamp are dropped; a row-less response falls back to one reference request for `AAPL`.
- Formats (design §8, comma decimal): compact `K/M/B` up to 2 decimals, zeros trimmed (`38,28M`, `1,7M`, `906,35K`, `5,58B`); price 4 decimals below 1 (`0,7800`), 2–4 above 1 trimmed (`2,13`, `8,1601`, `9,32`); change signed 2 decimals (`+28,86%`, `-3,80%`), green at ≥ 0, red below; `null` → `—`; country = flag + Russian name, unmatched names shown in English without a flag.
- Window: default 1180×620, minimum 900×400; window title = mode name; system appearance.
- Markings: four colours (yellow, red, blue, purple) via row right-click menu + "Снять пометку"; keyed by ticker, shared by both modes; footer bulk reset with no confirmation; markings never affect filtering or sorting.

## Review Focus

Inputs the spec implies but no single test fully covers — each is pinned by the named test:

1. **Positional `d` arrays silently misalign** if decode order ever diverges from request order — decoder maps strictly by the request's own column list; pinned by `DecodeTests.handCraftedResponseMapsPositionalValues` (null in the middle) and the recorded-fixture smoke tests.
2. **Stale session data shown as live** (stamps roll over ~15 min late under the delay) — dating drops older-stamp rows and `SessionStatusTests` pins the amber banner for every stale case; exact flip moment stays on the live checklist for Monday 2026-11-30.
3. **Unexpected `update_mode` values claimed as real-time** — mapping returns raw text with a neutral colour; pinned by `DataModeTests.unknownValueShowsRawText`.
4. **Keychain failure crashing the app** — cookie loading swallows errors and falls back to anonymous requests; pinned by `ScannerTests.noCookieOmitsHeader` + model test with an empty cookie store.
5. **Country names TradingView spells differently** — override table (`USA`, `UK`, `UAE`, `British Virgin Islands`, …) + English-no-flag fallback; pinned by `FormattingTests` country cases (`"Atlantis"` → English, no flag).

---

### Task 1: Package skeleton, `Mode` presets, `Thresholds`

**Files:**
- Create: `Package.swift`
- Create: `Sources/SmallCapScannerCore/Mode.swift`
- Create: `Sources/SmallCapScannerApp/SmallCapScannerApp.swift` (minimal stub app so the target builds)
- Create: `Sources/ScanCLI/ScanTool.swift` (minimal `@main` stub so the target builds)
- Test: `Tests/SmallCapScannerCoreTests/ModeTests.swift`

**Interfaces:**
- Produces:
  - `enum ModeID: String, Codable, Sendable { case premarket, regular }`
  - `enum ColumnKind: Sendable { case ticker, compact, price, percent, country }`
  - `struct ColumnSpec: Sendable { let key: String; let title: String; let kind: ColumnKind }` — `title` is the English catalog key (e.g. `"Premarket volume"`).
  - `struct Thresholds: Codable, Equatable, Sendable { var volumeMin, priceMin, priceMax, changeMin: Double }`
  - `struct Mode: Sendable { let id: ModeID; let title: String; let segment: String; let columns: [ColumnSpec]; let hiddenColumnKeys: [String]; let stampKey: String; let sortKey: String; let activeWindow: Range<Int>; let fastInterval: Int; let defaultThresholds: Thresholds; static let premarket/regular: Mode; static let all: [Mode] }` — `activeWindow` = minutes since NY midnight (240..<570 and 570..<960); `hiddenColumnKeys` = `["typespecs", "update_mode", "update_time", stampKey]`; `allColumnKeys = columns.map(\.key) + hiddenColumnKeys`.
  - `func loc(_ key: String) -> String` declared in Task 7 — until then `Mode.title`/`ColumnSpec.title` are plain English strings used as future keys.

- [ ] **Step 1: Write `Package.swift` and failing `ModeTests`** — assert, for both presets, the exact display-column key order from Global Constraints, `hiddenColumnKeys`, `stampKey`, `sortKey`, `activeWindow`, `fastInterval`, and `defaultThresholds` (`1_000_000, 0.3, 40, -3` / `500_000, 0.3, 40, -5`).

```swift
@Suite struct ModeTests {
  @Test func premarketPreset() {
    #expect(Mode.premarket.columns.map(\.key) == ["name", "premarket_volume", "float_shares_outstanding", "premarket_close", "premarket_change", "market_cap_calc", "country"])
    #expect(Mode.premarket.hiddenColumnKeys == ["typespecs", "update_mode", "update_time", "premarket_time"])
    #expect(Mode.premarket.stampKey == "premarket_time" && Mode.premarket.sortKey == "premarket_volume")
    #expect(Mode.premarket.activeWindow == 240..<570 && Mode.premarket.fastInterval == 8)
    #expect(Mode.premarket.defaultThresholds == Thresholds(volumeMin: 1_000_000, priceMin: 0.3, priceMax: 40, changeMin: -3))
  }
  @Test func regularPreset() { /* symmetric asserts for Mode.regular */ }
}
```

- [ ] **Step 2: Run `swift test`** — Expected: FAIL ("cannot find `Mode`").
- [ ] **Step 3: Implement `Mode.swift`; stub executables** so all three targets compile (app stub: `@main struct SmallCapScannerApp: App { WindowGroup { Text("SmallCap Scanner") } }`; CLI stub: `print("scan")`).
- [ ] **Step 4: Run `swift test`** — Expected: PASS (2 tests).
- [ ] **Step 5: Commit** — `git commit -m "feat: package skeleton and mode presets"`

### Task 2: Record fixture responses from the live endpoint

Market is closed today (Saturday) — the endpoint still answers with the last session's values (design §3), which is exactly what decoding fixtures need.

**Files:**
- Create: `scripts/capture-fixtures.sh`
- Create: `Tests/SmallCapScannerCoreTests/Fixtures/{premarket.json, regular.json, reference-aapl.json, zero-rows.json}`
- Modify: `Package.swift` (test target resources `[.copy("Fixtures")]`)

**Interfaces:**
- Produces: recorded responses that every later task treats as ground truth for column order, value types (`update_time`, stamps, `typespecs`) and `update_mode`.

The two request bodies the script sends (canonical; Task 3's tests reuse them verbatim). Mode 1:

```json
{"filter":[{"left":"exchange","operation":"in_range","right":["NASDAQ","NYSE","AMEX"]},
 {"left":"typespecs","operation":"has_none_of","right":["etf"]},
 {"left":"premarket_volume","operation":"greater","right":1000000},
 {"left":"premarket_close","operation":"greater","right":0.3},
 {"left":"premarket_close","operation":"less","right":40},
 {"left":"premarket_change","operation":"greater","right":-3}],
 "columns":["name","premarket_volume","float_shares_outstanding","premarket_close","premarket_change","market_cap_calc","country","typespecs","update_mode","update_time","premarket_time"],
 "sort":{"sortBy":"premarket_volume","sortOrder":"descending"},"range":[0,2000]}
```

Mode 2: filters `volume|5 > 500000`, `close` 0.3/40, `change_from_open > -5`; columns `["name","volume|5","float_shares_outstanding","change_from_open","close","country","market_cap_calc","typespecs","update_mode","update_time","time"]`; sort `volume|5`.
Reference request: `{"filter":[{"left":"name","operation":"equal","right":"AAPL"}],"columns":["name","premarket_time","time","update_mode","update_time"],"range":[0,1]}` (no sort). Zero-rows request: mode 1 body with `premarket_volume > 1000000000000`.

- [ ] **Step 1: Write `scripts/capture-fixtures.sh`** — `curl -sS -X POST -H 'Content-Type: application/json' --data-binary @- 'https://scanner.tradingview.com/america/scan'` with each body piped from a heredoc, writing the four fixture files.
- [ ] **Step 2: Run it and inspect** — Expected: HTTP 200 ×4; `premarket.json`/`regular.json` have `totalCount > 0` and a non-empty `data` array; `reference-aapl.json` has exactly 1 row containing `"AAPL"`; `zero-rows.json` has `"totalCount":0`. If the AAPL filter returns 0 rows, switch its operation to `in_range` with `"right":["AAPL"]` and rerun. Inspect the first rows and note the actual JSON types of `update_time` and the stamps (expected: numbers, epoch seconds).
- [ ] **Step 3: Commit** — `git commit -m "test: record scanner fixture responses from the live endpoint"`

### Task 3: `ScanRequest` body builder

**Files:**
- Create: `Sources/SmallCapScannerCore/ScanRequest.swift`
- Test: `Tests/SmallCapScannerCoreTests/ScanRequestBodyTests.swift`

**Interfaces:**
- Produces:
  - `struct ScanRequest: Sendable { let columns: [ColumnSpec]; let hiddenKeys: [String]; let sortKey: String; let httpBody: Data; var allColumnKeys: [String] { columns.map(\.key) + hiddenKeys } }`
  - `ScanRequest(mode: Mode, thresholds: Thresholds)` — body: `filter` (exchanges `in_range`, `typespecs has_none_of ["etf"]`, volume `greater`, price `greater` + `less`, change `greater`), `columns` = `allColumnKeys`, `sort` = `{sortBy: mode.sortKey, sortOrder: "descending"}`, `range` = `[0, 2000]`.
  - `static func reference(_ mode: Mode) -> ScanRequest` — the AAPL reference body above, no `sort` key.

- [ ] **Step 1: Write failing tests** — `premarketBodyMatchesCapturedRequest` and `regularBodyMatchesCapturedRequest`: build `ScanRequest(mode:thresholds:)` with the preset defaults, deserialize `httpBody`, and compare the whole object with an inline `NSDictionary` literal equal to the canonical body of Task 2. `thresholdEditRebuildsBody`: `volumeMin = 2_000_000` must surface as `"right":2000000` in the first data filter. `referenceRequestMatchesBody`: full equality with the reference JSON; assert the body has no `sort` key.
- [ ] **Step 2: Run `swift test --filter ScanRequestBodyTests`** — Expected: FAIL.
- [ ] **Step 3: Implement** — build with `JSONSerialization` from `[String: Any]`; filters in the exact order listed in Global Constraints.
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: scan request builder per mode"`

### Task 4: `ScanResponse` decoding

**Files:**
- Create: `Sources/SmallCapScannerCore/ScanResponse.swift`
- Test: `Tests/SmallCapScannerCoreTests/DecodeTests.swift`

**Interfaces:**
- Consumes: `ScanRequest.allColumnKeys` (positional mapping).
- Produces:
  - `enum FieldValue: Equatable, Sendable { case null, number(Double), string(String), list([String]) }`
  - `struct ScanRow: Identifiable, Sendable { let symbol: String; let exchange: String; let ticker: String; let values: [String: FieldValue]; var id: String { symbol }; subscript(key: String) -> FieldValue }` — `symbol` = the raw `s` (`"NASDAQ:WETO"`), split on the first `:`; no colon → `exchange = ""`.
  - `struct ScanResponse: Sendable { let totalCount: Int; let rows: [ScanRow]; var updateMode: String?; var updateDate: Date? }` — `updateMode` = first row's non-null `update_mode` string; `updateDate` = max epoch `update_time` (`Date(timeIntervalSince1970:)`).
  - `static func decode(data: Data, columns: [String]) throws -> ScanResponse` — `d[i]` → `columns[i]`; missing index → `.null`; unknown shape → `ScanError.badResponse`.

- [ ] **Step 1: Write failing tests** —
  - `handCraftedResponseMapsPositionalValues`: decode the exact JSON below with mode-1 columns; assert `rows[0].ticker == "WETO"`, `exchange == "NASDAQ"`, `values["premarket_volume"] == .number(52_200_000)`, `values["premarket_close"] == .number(0.6491)`, `values["country"] == .string("China")`, `values["typespecs"] == .list(["common"])`; `rows[1]` (BABA) has `values["premarket_volume"] == .null` for every null slot and `values["typespecs"] == .list([])`; `updateMode == "delayed_streaming_900"`; `updateDate == Date(timeIntervalSince1970: 1_795_776_135)`.

```json
{"totalCount":2,"data":[
 {"s":"NASDAQ:WETO","d":["WETO",52200000,914810,0.6491,28.86,33000000,"China",["common"],"delayed_streaming_900",1795776135,1795770000]},
 {"s":"NYSE:BABA","d":["BABA",null,null,null,null,null,"Cayman Islands",[],"delayed_streaming_900",1795776135,1795770000]}]}
```

  - Recorded-fixture smoke tests for `premarket.json` and `regular.json` (loaded via `Bundle.module.url(forResource:withExtension:subdirectory:"Fixtures")`): `rows.count > 0`, `updateMode == "delayed_streaming_900"` (anonymous capture, design §3), every row's `values.keys ⊆ columns`, and the first row's `ticker`/`exchange` pinned to what the file actually contains (read the fixture in Step 1 and copy its first row's values into the assertions). `zeroRowsResponse`: `rows == []`, `totalCount == 0`. `referenceFixture`: 1 row, `ticker == "AAPL"`, both stamps present as numbers.
- [ ] **Step 2: Run `swift test --filter DecodeTests`** — Expected: FAIL.
- [ ] **Step 3: Implement** — decode with `JSONSerialization`; map `d` positionally over `columns`; tolerate shorter `d` (missing → `.null`).
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: decode positional scan responses"`

### Task 5: `TradingViewScanner` protocol + URLSession implementation

**Files:**
- Create: `Sources/SmallCapScannerCore/TradingViewScanner.swift`
- Test: `Tests/SmallCapScannerCoreTests/ScannerTests.swift`

**Interfaces:**
- Consumes: `ScanRequest.httpBody`, `ScanResponse.decode`.
- Produces:
  - `enum ScanError: Error, Equatable { case http(Int), badResponse(String) }`
  - `protocol TradingViewScanner: Sendable { func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse }`
  - `struct URLSessionScanner: TradingViewScanner` — endpoint constant `https://scanner.tradingview.com/america/scan`; `POST`, `Content-Type: application/json`, timeout 15 s; `cookie != nil` → header `Cookie: sessionid=<value>`; non-200 → `.http(status)`; decodes with `request.allColumnKeys`.

- [ ] **Step 1: Write failing tests using a `URLProtocol` stub** (ephemeral `URLSessionConfiguration` + `protocolClasses`): `sendsPostWithBodyAndCookieHeader` — assert recorded URL, method, `Content-Type`, `Cookie: sessionid=SECRET`, body bytes equal `request.httpBody`, and that the stub's fixture JSON decodes into rows; `noCookieOmitsHeader` — no `Cookie` header sent; `httpErrorSurfacesAsScanError` — stub 500 → thrown `ScanError.http(500)`.
- [ ] **Step 2: Run `swift test --filter ScannerTests`** — Expected: FAIL.
- [ ] **Step 3: Implement** the protocol and the URLSession implementation.
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: scanner client with optional session cookie"`

### Task 6: Stock rule, session dating, pipeline

**Files:**
- Create: `Sources/SmallCapScannerCore/StockRule.swift`, `Sources/SmallCapScannerCore/SessionDating.swift`
- Test: `Tests/SmallCapScannerCoreTests/StockRuleAndDatingTests.swift`

**Interfaces:**
- Consumes: `ScanRow.values[mode.stampKey]`.
- Produces:
  - `enum StockRule { static func isStock(_ row: ScanRow) -> Bool }` — `typespecs` list containing `"common"` → true; empty list / `.null` / missing key → true; otherwise false.
  - `enum SessionDating { static func newestStamp(of rows: [ScanRow], mode: Mode) -> Date?; static func currentRows(of rows: [ScanRow], mode: Mode) -> [ScanRow]; static func isNewYorkDay(_ date: Date, sameAs now: Date) -> Bool }` — epoch equality for current rows; `isNewYorkDay` compares `year/month/day` in `TimeZone(identifier: "America/New_York")`.
  - `enum ScreenerPipeline { static func process(_ response: ScanResponse, mode: Mode) -> (rows: [ScanRow], sessionDate: Date?) }` — dating first (newest stamp over **all** rows), then drop older-stamp rows, then the stock rule.

- [ ] **Step 1: Write failing tests** — rule cases: `["common"]` true, `[]` true, `null` true, missing true, `["etf"]`, `["preferred"]`, `["closedend"]`, `["unit"]`, `["common","preferred"]` (contains common → true). Dating: rows stamped `1_795_770_000` (Fri 2026-11-27 04:00 NY) and `1_795_683_600` (Thu) → `newestStamp` = Friday, `currentRows` keeps only the Friday row; `isNewYorkDay(Friday, now: Fri 07:42 NY)` true, `sameAs Sat 12:00 NY` false. Pipeline: mixed response (Friday common + Thursday etf + Friday etf) → only the Friday common row remains.
- [ ] **Step 2: Run `swift test --filter StockRuleAndDatingTests`** — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: stock rule, session dating, pipeline"`

### Task 7: String Catalog + Russian-forcing localization

**Files:**
- Create: `Sources/SmallCapScannerCore/Resources/Localizable.xcstrings`
- Create: `Sources/SmallCapScannerCore/Localization.swift`
- Test: `Tests/SmallCapScannerCoreTests/LocalizationTests.swift`

**Interfaces:**
- Produces: `func loc(_ key: String) -> String` — `NSLocalizedString` over a bundle resolved as: (1) `Bundle.main.resourceURL + "SmallCapScanner_SmallCapScannerCore.bundle"`, (2) `Bundle.main.bundleURL` + same, (3) the executable's directory + same, (4) `Bundle.main` fallback. On top of it, force Russian: try `<bundle>/Localizable.loctable/ru.lproj` as a `Bundle(path:)`, else `bundle.path(forResource: nil, ofType: "lproj", forLocalization: "ru")`, else the plain bundle.

Catalog entries (English key → Russian; the implementer writes the `.xcstrings` JSON with `"sourceLanguage": "en"`):

| Key | Russian |
|---|---|
| Premarket Filter 1 | Премаркет Фильтр 1 |
| Regular Session — Filter 2 | Регулярная сессия — Фильтр 2 |
| Premarket | Премаркет |
| Regular session | Регулярная сессия |
| Instrument / Premarket volume / Float / Premarket price / Premarket change % / Market cap / Country | Инструмент / Премаркет объём / В обращении / Цена в премаркете / Премаркет изм. % / Рын. кап. / Регистрация |
| Volume 5m / Change from open % / Price | Объём 5м / Изм. с откр. % / Цена |
| Only stocks | Только акции |
| Premarket · %@ ET | Премаркет · %@ ET |
| Regular session · %@ ET | Регулярная сессия · %@ ET |
| Premarket over · today's data | Премаркет завершён · данные за сегодня |
| Session closed · today's data | Сессия закрыта · данные за сегодня |
| Market closed | Рынок закрыт |
| Connection lost · retry in %d s | Нет связи · повтор через %d с |
| Showing premarket for %@ | Показан премаркет за %@ |
| Showing session for %@ | Показана сессия за %@ |
| Data delayed 15 min / Real-time data | с задержкой 15 мин / реальное время |
| No stocks match the filter | Нет акций по фильтру |
| %d stocks / marked | %d акций / помечено |
| Reset all markings / Reset filters | Сбросить все пометки / Сбросить фильтры |
| Updated %@ | Обновлено %@ |
| Yellow / Red / Blue / Purple / Remove marking | Жёлтый / Красный / Синий / Фиолетовый / Снять пометку |
| TradingView session cookie | Cookie сессии TradingView |
| Paste the sessionid cookie from your browser: DevTools → Application → Cookies → tradingview.com. | В браузере откройте DevTools → Application → Cookies → tradingview.com и скопируйте значение sessionid. |
| Save / Clear cookie / Cookie saved | Сохранить / Удалить cookie / Cookie сохранён |
| No cookie set — anonymous mode, data delayed 15 min | Cookie не задан — анонимный режим, данные с задержкой 15 мин |
| Data mode: %@ / lag ≈ %d min / updated %@ | Режим данных: %@ / отставание ≈ %d мин / обновлено %@ |

- [ ] **Step 1: Write failing `LocalizationTests`** — `russianStringsResolve`: `loc("Premarket Filter 1") == "Премаркет Фильтр 1"`, `loc("Remove marking") == "Снять пометку"`, `loc("No stocks match the filter") == "Нет акций по фильтру"`, `loc("Data delayed 15 min") == "с задержкой 15 мин"` (this test is what proves the forced-Russian resolver works on any system language).
- [ ] **Step 2: Run `swift test --filter LocalizationTests`** — Expected: FAIL.
- [ ] **Step 3: Write the catalog + `Localization.swift`.** If the compiled bundle ends up with `.lproj` folders instead of a `.loctable`, adjust the resolver candidates accordingly — the test stays the judge.
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: russian string catalog with forced-ru resolution"`

### Task 8: Data mode, session status, refresh policy

**Files:**
- Create: `Sources/SmallCapScannerCore/DataMode.swift`, `Sources/SmallCapScannerCore/SessionStatus.swift`, `Sources/SmallCapScannerCore/RefreshPolicy.swift`
- Test: `Tests/SmallCapScannerCoreTests/StatusAndPolicyTests.swift`

**Interfaces:**
- Consumes: `loc`, `Mode.activeWindow/fastInterval`, `SessionDating.isNewYorkDay`.
- Produces:
  - `enum StatusColour: Sendable { case green, amber, grey, red }`
  - `enum DataMode: Equatable, Sendable { case delayed15, realtime, other(String); static func from(_ updateMode: String?) -> DataMode; var label: String; var colour: StatusColour }` — `delayed_streaming_900` → `.delayed15` ("с задержкой 15 мин", amber); `streaming` → `.realtime` ("реальное время", green); anything else/nil → `.other(raw)` with the raw text shown, grey.
  - `enum RefreshPolicy { static func seconds(now: Date, mode: Mode, sessionDate: Date?, lastError: String?) -> Int }` — 30 if `lastError != nil`; else fast (`mode.fastInterval`) iff weekday in NY ∧ `now` inside `activeWindow` ∧ `isNewYorkDay(sessionDate, now)`; else 60.
  - `struct SessionStatus: Equatable, Sendable { let phase: Phase; let colour: StatusColour; let headline: String; let banner: String?; enum Phase { case live, overForToday, notStarted, error } }`
  - `enum SessionStatusCalculator { static func status(now: Date, mode: Mode, sessionDate: Date?, lastError: String?) -> SessionStatus }`

Status rules (all times New York; headline time = current NY time `HH:mm` + " ET"; banner date = `EEEE, d MMMM` in ru locale):

| Condition | Phase | Headline | Banner |
|---|---|---|---|
| `lastError != nil` | error (red) | "Нет связи · повтор через 30 с" | same rule as notStarted |
| weekday ∧ in window ∧ session date is today | live (green) | "Премаркет · 07:42 ET" / "Регулярная сессия · 07:42 ET" | none |
| weekday ∧ session date is today ∧ now ≥ window end | overForToday (grey) | "Премаркет завершён · данные за сегодня" / "Сессия закрыта · данные за сегодня" | none |
| everything else | notStarted (grey) | "Рынок закрыт" | "Показан премаркет за ⟨date⟩" / "Показана сессия за ⟨date⟩" (nil if no session date) |

- [ ] **Step 1: Write failing tests at fixed NY moments** (build dates via `DateComponents` in `America/New_York`; Friday stamp `1_795_770_000`): live premarket Fri 07:42 (headline "Премаркет · 07:42 ET", green, no banner); over premarket Fri 10:30; live regular Fri 10:00; over regular Fri 16:30 ("Сессия закрыта · данные за сегодня"); not started Sat 12:00 with Friday data → banner exactly "Показан премаркет за пятницу, 27 ноября"; weekday-stale Tuesday 08:00 with Friday data → banner; error → red + "Нет связи · повтор через 30 с"; regular banner wording "Показана сессия за …". Intervals: 8 (Fri 07:42 + today's stamp), 4 (Fri 10:00 regular + today), 60 (Sat; and Fri 07:42 with Thursday's stamp), 30 (with error). `DataModeTests`: mapping of the three known/raw/nil values, labels pinned.
- [ ] **Step 2: Run `swift test --filter StatusAndPolicyTests`** — Expected: FAIL.
- [ ] **Step 3: Implement** the three files.
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: data mode, session status, refresh policy"`

### Task 9: Number formatting and country display

**Files:**
- Create: `Sources/SmallCapScannerCore/Formatting.swift`, `Sources/SmallCapScannerCore/Country.swift`
- Test: `Tests/SmallCapScannerCoreTests/FormattingTests.swift`

**Interfaces:**
- Produces:
  - `enum Format { static func compact(_ v: Double?) -> String; static func price(_ v: Double?) -> String; static func change(_ v: Double?) -> String; static func changeColour(_ v: Double) -> StatusColour; static func stocksPlural(_ n: Int) -> String }` — comma decimal separator; rounding half away from zero; `nil` → `"—"`.
  - `struct CountryDisplay: Equatable, Sendable { let flag: String?; let name: String }`; `enum Country { static func display(_ raw: String?) -> CountryDisplay }` — `nil` → `("—")`; name → ISO code via ICU English names (`Locale(identifier: "en_US")` over `Locale.isoRegionCodes`) + overrides `USA→US, UK→GB, UAE→AE, British Virgin Islands→VG, Macao→MO`; Russian name from `Locale(identifier: "ru_RU")`; flag from regional-indicator codepoints; unmatched name → English text, no flag.

- [ ] **Step 1: Write failing tests** — compact: `38_280_000→"38,28M"`, `1_700_000→"1,7M"`, `906_350→"906,35K"`, `5_580_000_000→"5,58B"`, `nil→"—"`; price: `0.4193→"0,4193"`, `0.78→"0,7800"`, `2.13→"2,13"`, `8.1601→"8,1601"`, `9.32→"9,32"`; change: `28.86→"+28,86%"`, `-3.8→"-3,80%"`, `0→"+0,00%"`; `changeColour(0) == .green`, `changeColour(-0.1) == .red`; plural: `1→"акция"`, `3→"акции"`, `11→"акций"`, `21→"акция"`, `22→"акции"`, `28→"акций"`; country: `"China"→flag 🇨🇳 + "Китай"`, `"Cayman Islands"→🇰🇾 + "Каймановы острова"`, `"USA"→US flag + ru name`, `"Atlantis"→("Atlantis", nil)`, `nil→"—"`.
- [ ] **Step 2: Run `swift test --filter FormattingTests`** — Expected: FAIL.
- [ ] **Step 3: Implement** — custom string building (do **not** use `NumberFormatter` compact style: it produces "млн", not "M").
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: number formats and country display"`

### Task 10: `MarkingStore`

**Files:**
- Create: `Sources/SmallCapScannerCore/MarkingStore.swift`
- Test: `Tests/SmallCapScannerCoreTests/MarkingStoreTests.swift`

**Interfaces:**
- Produces:
  - `enum MarkingColour: String, Codable, CaseIterable, Sendable { case yellow, red, blue, purple }`
  - `@MainActor final class MarkingStore: ObservableObject { @Published private(set) var markings: [String: MarkingColour]; init(defaults: UserDefaults); func set(_ colour: MarkingColour, for ticker: String); func clear(_ ticker: String); func clearAll(); var markedCount: Int }` — persisted under the `UserDefaults` key `"markings"` as a JSON dictionary, saved on every mutation, loaded in `init`.

- [ ] **Step 1: Write failing tests** (fresh `UserDefaults(suiteName:)` per test): set, replace one colour with another, clear single, `clearAll`, and a new store reading back what the first wrote. `markedCount` follows.
- [ ] **Step 2: Run `swift test --filter MarkingStoreTests`** — Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: persisted ticker markings"`

### Task 11: `ScreenerModel`

**Files:**
- Create: `Sources/SmallCapScannerCore/ScreenerModel.swift`
- Test: `Tests/SmallCapScannerCoreTests/ScreenerModelTests.swift`

**Interfaces:**
- Consumes: everything above.
- Produces:
  - `protocol CookieStoring: Sendable { func loadCookie() -> String?; func saveCookie(_ value: String); func deleteCookie() }`
  - `@MainActor @Observable final class ScreenerModel` with public read state: `selectedMode: ModeID`, `thresholds: [ModeID: Thresholds]`, `rows: [ScanRow]`, `status: SessionStatus`, `dataMode: DataMode?`, `lastUpdate: Date?`, `lastError: String?`, `isPaused: Bool`, `markings: MarkingStore`, `sortKey: String`, `sortAscending: Bool`; actions: `func refresh(manual: Bool) async`, `func autoTick() async`, `func run() async` (poll loop: tick → sleep `RefreshPolicy.seconds`), `func select(_ id: ModeID)`, `func setThresholds(_ t: Thresholds, for id: ModeID)`, `func resetFilters()`, `func setSort(key: String)`, `func togglePause()`; init `init(scanner: TradingViewScanner, defaults: UserDefaults, cookieStore: CookieStoring, now: @escaping @Sendable () -> Date = { Date() })`.
  - Behaviour: every refresh builds `ScanRequest(mode:thresholds:)`; reads the cookie from `cookieStore` each time; on success applies `ScreenerPipeline.process`, sorts (`nulls` last, default = mode's `sortKey` descending), sets `dataMode`, `lastUpdate`, clears `lastError`; on empty rows sends `ScanRequest.reference(_:)` to obtain the session date; on failure keeps previous rows, sets `lastError`; `autoTick` is a no-op (except status recompute) while paused; `select` persists `"lastMode"`, thresholds persist as JSON under `"thresholds.<modeid>"` and are restored in `init`; sort state is not persisted.

- [ ] **Step 1: Write failing tests with a scripted fake scanner** (`final class FakeScanner: TradingViewScanner, @unchecked Sendable` recording `(request, cookie)` pairs and popping a `[Result<ScanResponse, Error>]` queue; `FakeCookieStore` returning a fixed value):
  - `successfulRefreshPopulatesRows` — stock rows only, sorted by the mode's sort key descending, `dataMode == .delayed15`, `lastUpdate != nil`, `lastError == nil`, status `.notStarted`-or-`.live` per the injected `now`.
  - `emptyResponseFallsBackToReferenceRequest` — queue = [empty response, AAPL response with a Thursday stamp]; assert the second request is the reference (its `allColumnKeys` contains both stamps and no `sortKey` column) and the status carries the stale-date banner.
  - `failureKeepsRowsAndSetsError` — success then thrown `ScanError.http(500)`: rows survive, `lastError != nil`, status `.error`.
  - `staleSessionRowsDropped` — Thursday+Friday rows with a Friday `now` → only Friday rows.
  - `pauseStopsAutoTickButNotManualRefresh` — `togglePause()`; `autoTick()` sends nothing; `refresh(manual: true)` does.
  - `modeSwitchChangesNextRequest` — `select(.regular)` then refresh: recorded request columns contain `"volume|5"`; `defaults.string(forKey: "lastMode") == "regular"`.
  - `thresholdEditRebuildsAndPersists` — `setThresholds(volumeMin: 2_000_000, …)`; next request body contains `2000000`; a fresh model on the same `UserDefaults` reads the edited thresholds back.
  - `cookieReachesScanner` — fake scanner sees `cookie == "SECRET"`; empty `FakeCookieStore` → `nil`.
  - `setSortTogglesAndReorders` — click a column → descending; click again → ascending; `nil` values last in both.
- [ ] **Step 2: Run `swift test --filter ScreenerModelTests`** — Expected: FAIL.
- [ ] **Step 3: Implement** the model.
- [ ] **Step 4: Run filter** — Expected: PASS.
- [ ] **Step 5: Commit** — `git commit -m "feat: screener model with polling, dating, persistence"`

### Task 12: `scan` CLI tool

**Files:**
- Modify: `Sources/ScanCLI/ScanTool.swift`
- Create: `Sources/ScanCLI/SecureInput.swift`

**Interfaces:**
- Consumes: `Mode`, `ScanRequest`, `URLSessionScanner`, `ScreenerPipeline`, `Format`, `Country`, `DataMode`, `loc`.
- Produces: executable product `scan` — `scan [premarket|regular] [--cookie]` (default mode `premarket`): builds the mode's request with default thresholds, fetches, applies the pipeline, prints the table (localized headers, `Format` cells, `—` for nulls) plus a footer line `Режим данных: … · отставание ≈ N мин · обновлено HH:mm:ss ET` where lag = `now − updateDate` in whole minutes ("—" when unknown). `--cookie` prompts `Session cookie (input hidden): ` and reads with termios echo off (`tcgetattr`/`tcsetattr` on stdin, restore afterwards).

- [ ] **Step 1: Implement** both files.
- [ ] **Step 2: Run `swift run scan premarket` and `swift run scan regular`** — Expected: each prints rows (Saturday: last session's data), `Режим данных: с задержкой 15 мин`, a lag of roughly 15 minutes or more; no crash on nulls.
- [ ] **Step 3: Commit** — `git commit -m "feat: scan command-line verification tool"`

### Task 13: App shell — window, mode switch, chips, status, footer

**Files:**
- Modify: `Sources/SmallCapScannerApp/SmallCapScannerApp.swift`
- Create: `Sources/SmallCapScannerApp/ContentView.swift`, `Sources/SmallCapScannerApp/FilterChipsView.swift`, `Sources/SmallCapScannerApp/ThresholdPopoverView.swift`, `Sources/SmallCapScannerApp/StatusAreaView.swift`, `Sources/SmallCapScannerApp/FooterView.swift`
- Create: `Sources/SmallCapScannerApp/ColourMap.swift` (`MarkingColour`/`StatusColour` → `Color`)

**Interfaces:**
- Consumes: `ScreenerModel`, `loc`, `Format`, `SessionStatus`, `DataMode`.
- Produces: `ContentView(model:)` — top bar (`Picker` segmented with `Mode.all` short labels; status dot + headline; data-mode capsule; pause button titled `❚❚ 8 с` / `▶ 8 с`; manual refresh button), filter chips (exchanges literal `NASDAQ · NYSE · NYSE Arca`, volume/price/change chips with live values, "Только акции"; the three threshold chips open `ThresholdPopoverView` in a `.popover` with `TextField(value:format:.number)` editors for all four thresholds), amber banner line when `status.banner != nil`, a placeholder row list (ticker + volume text) to be replaced in Task 14, empty-state overlay `loc("No stocks match the filter")` when rows are empty and no error, footer (row count with `Format.stocksPlural`, marked count, "Сбросить все пометки" disabled while `markedCount == 0`, "Сбросить фильтры", right-aligned `Обновлено HH:mm:ss ET`). Window: `.frame(minWidth: 900, minHeight: 400)`, `.defaultSize(width: 1180, height: 620)`, `.navigationTitle(loc(mode.title))`. The app starts polling in `.task { await model.run() }`.

- [ ] **Step 1: Implement** the views and wire them to the model.
- [ ] **Step 2: Run `swift build`** — Expected: PASS (visual check deferred to the launch checklist).
- [ ] **Step 3: Commit** — `git commit -m "feat: app window shell with chips, status area, footer"`

### Task 14: Table — grid, sorting, markings

**Files:**
- Create: `Sources/SmallCapScannerApp/ScreenerTableView.swift`
- Modify: `Sources/SmallCapScannerApp/ContentView.swift` (replace placeholder)

**Interfaces:**
- Consumes: `ColumnSpec`, `ScanRow`, `Format`, `Country`, `MarkingStore`.
- Produces: `ScreenerTableView(columns:rows:sortKey:sortAscending:onSort:onMark:)` — a `GeometryReader`-measured row grid; column widths proportional to per-kind weights (ticker 1.2, country 1.3, percent 1.1, others 1.0); header cells are sort buttons with a chevron on the active column; numeric cells centred, ticker/country leading; cell values via `Format`/`Country`; marked rows get a low-alpha wash of the marking colour plus a 3-pt leading border rectangle; each row carries `.contextMenu` with the four colour buttons (`Yellow/Red/Blue/Purple/Remove marking`) and `onMark(colour, ticker)` / `onMark(nil, ticker)`.

- [ ] **Step 1: Implement** the table and swap it into `ContentView`.
- [ ] **Step 2: Run `swift build`** — Expected: PASS.
- [ ] **Step 3: Commit** — `git commit -m "feat: sortable table with colour markings"`

### Task 15: Settings window, Keychain cookie, App Nap guard

**Files:**
- Create: `Sources/SmallCapScannerCore/KeychainCookieStore.swift`, `Sources/SmallCapScannerApp/SettingsView.swift`
- Modify: `Sources/SmallCapScannerApp/SmallCapScannerApp.swift`, `Sources/SmallCapScannerCore/ScreenerModel.swift` (poll loop activity)

**Interfaces:**
- Produces:
  - `final class KeychainCookieStore: CookieStoring` — `kSecClassGenericPassword`, service `"SmallCapScanner"`, account `"tv-sessionid"`; save = update-or-add; delete removes; every `Sec*` error swallowed (`loadCookie()` returns nil) so a broken Keychain never crashes the app.
  - `SettingsView(cookieStore:)` — `SecureField` titled "Cookie сессии TradingView", the help line from the catalog table, `Сохранить`/`Удалить cookie` buttons, a status line ("Cookie сохранён" / "Cookie не задан — анонимный режим, данные с задержкой 15 мин").
  - Scene wiring: `Settings { SettingsView(...) }` (⌘,).
  - App Nap guard: `ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep], reason:)` held for the whole poll loop, ended on loop exit.

- [ ] **Step 1: Implement** all three pieces; make the model read the cookie through the injected `CookieStoring` (already the case from Task 11).
- [ ] **Step 2: Run `swift build`** — Expected: PASS.
- [ ] **Step 3: Commit** — `git commit -m "feat: settings window, keychain cookie, app nap guard"`

### Task 16: `scripts/make-app.sh`

**Files:**
- Create: `scripts/make-app.sh`

- [ ] **Step 1: Write the script** — `swift build -c release`; assemble `build/SmallCap Scanner.app/Contents/{MacOS,Resources}`; copy the release binary as `Contents/MacOS/SmallCapScanner`; copy `.build/release/SmallCapScanner_SmallCapScannerCore.bundle` into `Contents/Resources/`; write `Info.plist` heredoc (`CFBundleName`/`CFBundleDisplayName` = "SmallCap Scanner", `CFBundleExecutable` = SmallCapScanner, `CFBundleIdentifier` = `com.smallcapscanner.app`, `CFBundlePackageType` = APPL, `LSMinimumSystemVersion` = 14.0, `CFBundleShortVersionString` = 0.1.0, `NSHighResolutionCapable`, `CFBundleDevelopmentRegion` = ru, `CFBundleLocalizations` = [ru]); `codesign --force --sign -` the bundle.
- [ ] **Step 2: Run it and verify** — `codesign -v "build/SmallCap Scanner.app"` passes; `test -d "…/Contents/Resources/SmallCapScanner_SmallCapScannerCore.bundle"`; the bundle contains the compiled `Localizable.loctable` (or `.lproj` fallback — record which shape appeared); `plutil -lint …/Contents/Info.plist` passes.
- [ ] **Step 3: Commit** — `git commit -m "feat: make-app packaging script"`

### Task 17: Full verification

- [ ] **Step 1: `swift build && swift test`** from a clean state (`rm -rf .build`) — Expected: all green; paste the tail of the test output into the chat report.
- [ ] **Step 2: `swift run scan premarket`** once more as an end-to-end smoke.
- [ ] **Step 3: Commit any leftovers; confirm `git status` clean.**

## Live-data checklist (user + assistant, Monday 2026-11-30)

These need a trading day and cannot be verified today (Saturday):

1. Anonymous: `update_mode` reads `delayed_streaming_900` and `scan`'s lag is ≈ 15 minutes.
2. When `premarket_time`/`time` flip to the new session under the 15-minute delay (expected ≈ 04:15 / 09:45 NY), and whether a not-yet-traded row carries an older stamp.
3. With the user's cookie pasted in Settings (⌘,): what `update_mode` reads (hoping `streaming`).
4. Both tables next to the user's TradingView screeners at the same moment — same tickers, same sort.
5. Wrapped app: Russian UI regardless of system language, markings survive relaunch, bulk reset works, banner/stamp wording reads naturally.
