# Premarket Screener for macOS — Design

**Status:** approved by the user on 2026-11-28: they confirmed the cookie option, asked for editable thresholds, added the colour markings and told the builder to start. No objection to the right-click marking interaction, so it stands.

**Project name:** SmallCap Scanner — repository `smallcap-scanner`, app bundle `SmallCap Scanner.app`, Swift product `SmallCapScanner`. Chosen by the user from five proposals.

Decisions the user made are stated as fact. Decisions made for them are marked **[call]** and listed together in section 14.

## 1. Intent

The user follows Ross Cameron's approach to US-listed small caps: what matters is where the volume is right now and how many shares are available to trade (the float). Today they run two saved TradingView screeners:

- **"Премаркет Фильтр 1"**: what already trades heavily before the open.
- **"Фильтр регулярной сессии 2"**: what trades heavily right now during the regular session.

They want one macOS app that shows either list as a live table, for free, with no paid data.

Success on day one: in each mode the window shows the same tickers as the user's TradingView screener, sorted by that mode's volume column, and it is obvious at a glance (a) whether the numbers belong to the current session or to an earlier one and (b) whether they are real-time or 15 minutes behind.

## 2. Goals, non-goals, anti-goals

**Goals**

- One window, two modes, with the look of the user's TradingView templates: dark, filter labels above the table, Russian UI text.
- Each mode has default filters and its own columns (section 6). The volume, price and change thresholds are editable in the window; the exchange set is fixed.
- A ticker can be marked yellow, red, blue or purple; markings survive relaunch (section 9).
- Auto-refresh that is fast while the mode's session is in progress and slow when it is not.
- Data from an earlier session is labelled as such. Delayed data is labelled as delayed.
- Free: no paid services. Real-time data is possible only through the user's own free TradingView login, as an opt-in (section 5).

**Non-goals for this version**

- Editing the exchange set in the window: the three exchanges are always on (the user called the exchanges constants).
- Notes or text attached to a marking; a marking is a colour and nothing else.
- Alerts, charts, history, export, watchlists.
- Opening a ticker in TradingView or a broker.
- Switching modes automatically by time of day.
- Menu-bar mode, a light/dark toggle, an app icon, distribution.

A third mode must stay cheap to add: it is one more constant of the same shape.

**Anti-goals**

- Showing data from an earlier session, or delayed data, as if it were live.
- Polling fast while the market is closed.
- Filter values copied into several places instead of one definition per mode.
- Any paid API.

## 3. Constraints

**Environment**

- macOS 27.0, Xcode 27.0 and Swift 6.4 are installed. Node 26 is installed too.
- The app is for personal use only.

**Repository**: a new local git repository in the working folder; no remote is configured. **[call]** *(Added on 2027-01-01: the repository is now also on GitHub, `EugeneHil/smallcap-scanner`, public.)* Repository language is English: code, comments, docs and commits. The UI is Russian, so user-facing strings live in a localization resource (String Catalog with English source text and a Russian translation), not as literals in code. **[call]**

**Data source**: `POST https://scanner.tradingview.com/america/scan`, the engine behind the TradingView screener. Unofficial and undocumented. Verified by probe on 2026-11-26 and 2026-11-28:

- Answers HTTP 200 from a script with no key, login or browser User-Agent. Filtering runs on the server; one request returns every matching instrument (a range of 0–20000 returned all 10820 rows on the three exchanges). A range of at most 2000 is enough here.
- An unknown column name does not fail the request; the value comes back as `null`. An unknown filter field does not fail it either; it returns 0 rows. Tests must prove every column and filter by a recorded response.
- Exchange values are `NASDAQ`, `NYSE`, and `AMEX` for NYSE Arca. `NYSE_ARCA` and `ARCA` return 0 rows.
- `typespecs` is a list of type tags. Seen on the three exchanges: `common`, `etf`, `preferred`, `closedend`, `unit`, and an empty string (foreign issuers such as NIO, BABA, STLA, VALE). `typespecs has_none_of ["etf"]` works server-side; `none_of` is rejected; `has ["common"]` drops the untagged foreign issuers.
- Columns with a time frame are written `name|minutes`: `volume|5` is the volume of the latest 5-minute bar and `close|5`, `change|5`, `relative_volume_intraday|5` also exist. `volume|5` is still returned when the market is closed (the last bar of the last session). `volume_5m`, `5m|volume`, `Perf.5M` and `Volume*Price` are not valid.
- `change_from_open` is the change since the open in percent.
- `float_shares_outstanding` is the float and is `null` for some tickers (3 of 28 in one sample).
- `premarket_time` is the epoch start (04:00 New York) of the session the premarket numbers belong to. `time` is the 09:30 New York open of the session the regular-session numbers belong to. `postmarket_time` is that session's postmarket start: 16:00 New York normally, 13:00 on an early-close day. When the market is closed the endpoint still answers with the last session's values, and all three stamps still carry that session: probed on Saturday, rows of Friday's session carried Friday's 04:00, 09:30 and 13:00 (early close). A stamp rolls to a new session only when that session starts producing data, which is what makes the stamps usable as freshness marks; the exact flip moment under the 15-minute delay is to be confirmed on a trading day.
- `country` is TradingView's "Country" column: the company's country as an English name, not its legal place of incorporation. The user confirmed this is the column they want.
- The second mode's filter, run on the last session's final 5-minute bar, matched 141 instruments; 110 remained after the stock rule.

**Data delay, measured 2026-11-28**: every row returned to an anonymous request carries `update_mode = delayed_streaming_900`, on NASDAQ, NYSE and NYSE Arca alike. The numbers show the market as it was 15 minutes ago; they change smoothly, but they lag. On a market that is live for anonymous users the same field reads `streaming` (seen on the 24/7 crypto scanner). `update_time` gives the time of the latest update.

TradingView's public pages, as found by web search on 2026-11-28, describe real-time US stock data as a benefit of a registered account; visitors who are not logged in get data delayed by 15 minutes. So the app can get real-time numbers only by sending the user's own TradingView session cookie with each request.

**Unknown until a trading day (next one: Monday 2026-11-30)**

- What `update_mode` the endpoint reports when the user's cookie is sent. This needs the user's cookie; nobody has tested it.
- Whether the app's tables match the user's TradingView screeners row for row.

**Added on 2027-01-01.** The first item is confirmed: on 2026-12-31, with the user's cookie, the app's requests returned `update_mode = streaming`, so real time works through the cookie. Still unknown, each because it needs a trading day (or a live comparison) that has not happened yet: the anonymous lag measured by `scan`; the moment the `premarket_time` and `time` stamps flip to the new session under that delay; a row-for-row comparison with the user's TradingView screeners; the app's behaviour checked inside the wrapped `.app` bundle on a live day; and the exact shape of a real empty response (the row-less fixture is constructed, not recorded).

## 4. Approaches

| # | Approach | What it gives | What it costs |
|---|---|---|---|
| A | Native macOS app: Swift + SwiftUI in a Swift Package, no third-party dependencies | Native dark look, native table sorting, small code base, core logic testable from `swift test`, nothing to install | macOS only; the look follows macOS, not TradingView pixel for pixel |
| B | Web-technology shell (Tauri or Electron) with an HTML table | Could copy TradingView's look exactly; portable | A second toolchain, far more code and dependencies for one window |
| C | Local web page served by a small local server, opened in a browser tab | Quickest to write | Not an app: the server has to be started, and the page needs the server to relay requests |
| D | Menu-bar panel | Always one click away | Seven columns do not fit; contradicts the reference |

**Picked: A.** The user asked for "roughly like TradingView", not a pixel copy, and for a macOS app. They left the how to the builder, so A is the working choice unless they object. **[call]**

## 5. Data mode

- **Anonymous, by default.** Nothing to set up. The numbers lag 15 minutes, and the window says so.
- **Real time, opt-in.** In the app's settings the user can paste the `sessionid` cookie of their own TradingView account. Each request then carries it. The cookie is kept in the macOS Keychain or an equivalent protected store, never in the repository or in logs. Whether this yields real-time data is unverified (section 3; confirmed on 2026-12-31, see the note there). Using the account through an unofficial interface may break TradingView's terms; that risk is the user's to accept. The cookie expires from time to time and must be pasted again. The user confirmed on 2026-11-28 that they want this option.
- **Always visible.** The status area shows the mode reported by the API for the latest response: "с задержкой 15 мин" in amber for `delayed_streaming_900`, "реальное время" in green for `streaming`, and the raw text for anything else.
- The cookie value is typed into the app only. It is never sent through chat.

## 6. Modes

A mode is a preset defined once in code: default filters, columns, sort, active window and fast interval. Clicking a filter chip opens a popover to edit that mode's thresholds: one number for the volume filter, two for the price range, one for the change filter. Edited thresholds are stored per mode and restored on launch; "Сбросить фильтры" in the footer brings back the defaults of the active mode. The exchange set and the stock rule are not editable: all three exchanges are always on (the user called the exchanges constants and asked for the thresholds to be editable).

| | Mode 1: Премаркет Фильтр 1 | Mode 2: Регулярная сессия — Фильтр 2 |
|---|---|---|
| Exchanges | `exchange in [NASDAQ, NYSE, AMEX]` | same |
| Volume filter | `premarket_volume > 1 000 000` | `volume\|5 > 500 000` |
| Price filter | `premarket_close` from 0.3 to 40 | `close` from 0.3 to 40 |
| Change filter | `premarket_change > −3` (percent) | `change_from_open > −5` (percent) |
| Columns, in order | Инструмент `name`, Премаркет объём `premarket_volume`, В обращении `float_shares_outstanding`, Цена в премаркете `premarket_close`, Премаркет изм. % `premarket_change`, Рын. кап. `market_cap_calc`, Регистрация `country` | Инструмент `name`, Объём 5м `volume\|5`, В обращении `float_shares_outstanding`, Изм. с откр. % `change_from_open`, Цена `close`, Регистрация `country`, Рын. кап. `market_cap_calc` |
| Default sort | Премаркет объём, largest first | Объём 5м, largest first |
| Session stamp | `premarket_time` | `time` |
| Active window, New York time | weekdays 04:00–09:30 | weekdays 09:30–16:00 |
| Fast interval | 8 seconds | 4 seconds **[call]**, the user's TradingView template for this mode refreshes every 2 seconds |

Both modes also apply `typespecs has_none_of ["etf"]` on the server and the stock rule of section 7 on the client. **[call: "only stocks" applies to both modes]**

The user switches modes with a segmented control at the top left of the window. The switch is manual. The app remembers the last selected mode. **[call]**

On an early-close day the regular session ends before 16:00 New York; the app keeps polling fast until 16:00 with frozen numbers. Accepted. **[call]**

## 7. Stock rule

A row is a stock when its `typespecs` contains `common` or is untagged; every other tag (`etf`, `preferred`, `closedend`, `unit`, and anything else) is dropped. **[call]**

Consequences: ordinary shares count, and so do the untagged shares of foreign issuers (NIO, BABA, VALE, STLA); ETFs, preferred shares, closed-end funds and units do not.

## 8. Columns and number formats

Russian locale with a comma decimal separator.

| Value | Format |
|---|---|
| Volume (either mode), float, market cap | Compact: K, M, B with up to two decimals, trailing zeros dropped (38,28M; 1,7M; 906,35K; 5,58B) |
| Price | Four decimals below 1 (0,4193; 0,7800); from 1 up, two to four decimals with trailing zeros dropped (2,13; 8,1601; 9,32) |
| Change (either mode) | Signed, two decimals; green when 0 or above, red below (+28,86%; −3,80%) |
| Country | Flag and Russian name (🇨🇳 Китай, 🇰🇾 Каймановы острова) |

- A `null` value is shown as "—".
- The Russian country name and flag come from the locale data built into macOS (Foundation), looked up by matching TradingView's English name, with a small override table for names TradingView spells differently. A name that cannot be matched is shown in English without a flag. **[call]**
- Numeric columns are centred, as in the user's TradingView templates. **[call]** Clicking a header sorts by that column; `null` values sort last.

## 9. Window layout

One window. The title bar shows the mode's name. Default size about 1180 × 620, minimum about 900 × 400. The window follows the system appearance; the user's Mac is in dark mode.

```
+--------------------------------------------------------------------------+
| (•)(•)(•)                     Премаркет Фильтр 1                          |
+--------------------------------------------------------------------------+
| [Премаркет | Регулярная сессия]   ● Премаркет · 07:42 ET                 |
|                                  [с задержкой 15 мин] [❚❚ 8 с] [↻]       |
| NASDAQ · NYSE · NYSE Arca   Премаркет объём > 1M   Цена в премаркете     |
|                            0,3–40 USD   Премаркет изм. > −3%   Только акции|
| (only when closed)  ⚠ Показан премаркет за пятницу, 27 ноября               |
+--------------------------------------------------------------------------+
| Инструмент | ▼ Премаркет объём | В обращении | Цена в премаркете | ...     |
| WETO       | 52M                | 914,81K     | 0,6491             | ...     |
+--------------------------------------------------------------------------+
| 28 акций                                           Обновлено 07:42:15 ET    |
+--------------------------------------------------------------------------+
```

- **Mode switch.** A segmented control with one segment per mode.
- **Status (top right).** A coloured dot with a short text (section 11), the data-mode label (section 5), a pause/resume button that shows the current interval, and a manual refresh button.
- **Filter labels.** One read-only chip per filter of the active mode, including the exchanges and "Только акции", so that it is visible what the table is filtered by. They are labels, not controls.
- **Banner.** One amber line under the filter labels, shown only when the data is from an earlier session.
- **Table.** The mode's columns. Clicking a header sorts.
- **Footer.** Left: number of rows, how many rows are marked, and the reset buttons "Сбросить все пометки" and "Сбросить фильтры". Right: time of the last successful update.
- **Empty state.** When no stock passes the filter, the table area shows "Нет акций по фильтру".

A rendered mockup exists outside the repository at `.superpowers/brainstorm/49795-1795877081/content/modes.html` (the `.superpowers/` directory is git-ignored).

**Settings window.** The standard settings window of the app (⌘,) with one masked field, "Cookie сессии TradingView", and one line of help text saying where to find the cookie in a browser. **[call]** *(Added on 2027-01-01:)* below it, "Ссылки на графики" holds one field per mode for the address of the user's own chart layout. Return saves the field; an empty field means TradingView's plain chart; anything from `?` or `#` on is dropped, and an address that is not an HTTPS `tradingview.com/chart…` page is refused with an inline error. The links are persisted and not secret, so they live in `UserDefaults` like the thresholds.


### Ticker as a link

*(Added on 2027-01-01.)* The ticker text is a link: a click opens the chart link of the active mode with the symbol as `?symbol=` in the default browser, where TradingView loads the user's layout and theme for a logged-in account. Hovered, the text takes the accent colour and an underline and the pointer becomes a hand; the tooltip reads "Открыть WETO на TradingView". The symbol is the full one with its exchange, `NASDAQ:WETO`, so the chart opens on the right exchange. The desktop app of TradingView (4.0.0) takes no chart link: neither an `https://www.tradingview.com/chart/?symbol=…` address passed as a launch argument nor its `tradingview://` scheme, which it routes to sign-in and broker authorisation only; that is why the browser is the target.

### Ticker coloring

- **Picker and swatch** (the primary way, added on 2027-01-01 as the menu proved too slow): the footer holds five round swatches — Жёлтый, Красный, Синий, Фиолетовый and "Без цвета" (a slashed circle); the selected one is ringed. Every ticker has a small square swatch in front of it. One click on a row swatch applies the selected colour to that ticker; it removes the marking while "Без цвета" is selected, or when the ticker already carries the selected colour. The selected colour survives relaunch; it starts as yellow, so a click always does something visible.
- Right-click (or Control-click) a row still opens a menu with the four colours and "Снять пометку", for a one-off colour. Picking a colour marks the row and replaces an existing marking; "Снять пометку" clears it. **[call: the interaction, shown in the second mockup]**
- A marked row is tinted with its colour (a low-alpha wash over the dark background) plus a short left border in the colour.
- Markings are keyed by ticker symbol, shared by both modes, and survive relaunch.
- The footer shows how many rows are marked and holds "Сбросить все пометки", enabled only while a marking exists; it clears everything at once, with no confirmation.
- Markings change nothing in filtering or sorting; a marked row stays where the sort puts it.

A second mockup, showing the marking menu, the tinted rows and the editable threshold popover: `.superpowers/brainstorm/49795-1795877081/content/coloring.html` (git-ignored).

## 10. Refresh policy

- **Fast interval** (8 or 4 seconds, per mode): used only when both are true: it is a weekday inside the mode's active window in New York, and the latest response belongs to today's session.
- **Slow interval: 60 seconds.** Every other case: nights, weekends, holidays, and the moment before the first fresh response of a new session. No holiday calendar is needed: on a holiday the data never becomes fresh, so the app keeps polling slowly. **[call]**
- After a failed request the next attempt is 30 seconds later. **[call]**
- The pause button stops and resumes automatic refresh; the manual refresh button always works.
- Refresh keeps running while the app is in the background, so the cadence must survive macOS App Nap.

**Session date.** Each mode is dated by its own stamp (section 6): mode 1 by `premarket_time`, mode 2 by `time`. The response's session date is the newest stamp among its rows, in New York time; a row whose own stamp is older than that is a leftover from an earlier session and is dropped from the table. When a response has no rows, there is nothing to read a stamp from, so the app sends one small extra request for a reference symbol (AAPL) and takes the date from there.

## 11. Session status

Computed from the current New York time, the mode's active window, and the session date of the latest response. All times shown are New York times. **[call]**

| State | Condition | Dot | Text | Banner | Table |
|---|---|---|---|---|---|
| Live | Inside the mode's window, and the session date is today | green | Mode 1: Премаркет · HH:MM ET. Mode 2: Регулярная сессия · HH:MM ET | none | current |
| Over for today | Session date is today, window has ended | grey | Mode 1: Премаркет завершён · данные за сегодня. Mode 2: Сессия закрыта · данные за сегодня | none | today's final values |
| Not started | Today's session has not begun, or it is not a weekday | grey | Рынок закрыт | amber: Показан премаркет за ⟨date⟩ / Показана сессия за ⟨date⟩ | last session's values |
| Error | The last request failed | red | Нет связи · повтор через N с | as above | last rows, dimmed; footer shows the time of the last successful update |

Exact wording may be adjusted by the builder as long as the four cases stay distinguishable.

## 12. Components

A Swift Package with no third-party dependencies:

- **Core library** (no UI, fully unit-tested)
  - `Mode`: the preset type and its two constants (section 6).
  - `ScanRequest`: builds the request body for a mode (columns, filters, options, range).
  - `TradingViewScanner` protocol and one `URLSession` implementation: `scan(_ request:) async throws -> ScanResponse`, with an optional cookie.
  - `ScanResponse`: decoded rows plus the stamps of each row (`premarket_time`, `time`), `update_mode` and `update_time`.
  - Stock rule (section 7).
  - Session status and refresh policy as pure functions of (now, mode, session date of the latest response, last error).
  - Data-mode mapping of `update_mode`.
  - Number formatting and country localisation (section 8).
  - `MarkingStore`: ticker → colour, saved in `UserDefaults`, with a bulk reset.
  - `ScreenerModel`: the observable state of the window. Owns the polling loop, applies the stock rule, sorts, and exposes rows, status, data mode, last update time and the last error.
- **App** (SwiftUI, thin): the window of section 9 and the settings window.
- **`scan` command-line tool**: runs either mode once through the same core and prints the table as text together with the data mode and the lag (`now` minus `update_time`). It prompts for the cookie without echoing it. Used for the checks in section 13. **[call]**

## 13. Persistence, packaging, verification

**Persistence.** In `UserDefaults`: the last selected mode, the thresholds of each mode, and the ticker markings. In the Keychain or an equivalent protected store: the session cookie. The sort order is not persisted.

**Packaging.** `swift build` and `swift test` work from the command line. `scripts/make-app.sh` builds the release binary and wraps it into `SmallCap Scanner.app` (ad-hoc signed, no icon) that can be copied into `/Applications`. Minimum macOS version: 14. **[call]**

*Added on 2027-01-01.* The bundle is signed with the Apple Development identity when the keychain holds one, and ad-hoc only otherwise. The reason is the Keychain: it ties access to the stored cookie to the app's code signature, and an ad-hoc signature changes on every rebuild, so the app was asked for permission on each read. A development identity is stable across rebuilds, so the cookie is read without a prompt. The offline end-to-end harness (`scripts/e2e-test.sh`) is compiled into the bundle only for that run, through `-D SCANNER_E2E`; the normal build does not contain it and `scripts/make-app.sh` checks that it is absent.

*Added on 2027-01-01, review findings.* A mode switch clears the rows, session date and error of the previous mode, shows a neutral "loading" state and asks for the new mode's data at once. A request's answer or error is dropped when the mode has changed while it was in flight. The status names the cause of a failed request: a rejected or expired cookie (HTTP 401 and 403), too many requests (429), or a lost connection for everything else. The pause button shows the interval the loop runs at right now. An inverted price range is pointed out in the filter popover and under an empty table. "N marked" in the footer counts the marked rows of the current table. A pasted cookie is normalised: a `sessionid=` prefix is dropped, anything but a bare value is refused.

**Automated tests** (no network): request body per mode; decoding of recorded responses, including `null` values and a row-less response; stock rule; session dating for both modes: a mixed response is dated by its newest stamp and older rows are dropped, a row-less response falls back to the reference symbol; number formats; country names, including the fallback; session status and refresh interval at fixed moments for both modes (live, over for today, night, weekend, weekday holiday with stale data, error); data-mode mapping; threshold edits rebuild the request body and are stored per mode; the marking store (set, replace, clear, bulk reset, read back by a fresh store); the model against a fake scanner (success, empty result, failure, stale session, pause and resume, mode switch).

**Checks on a trading day**, with the user, on Monday 2026-11-30:

1. Anonymous: `update_mode` reads `delayed_streaming_900`, and the lag reported by `scan` is about 15 minutes.
2. When `premarket_time` and `time` flip to the new session under the anonymous delay (expected: about 15 minutes after 04:00 and 09:30 New York), and whether a row that has not traded yet in the session carries an older stamp.
3. With the user's cookie, if they opt in: what `update_mode` reads. *(Done 2026-12-31: `streaming`.)*
4. Both tables next to the user's TradingView screeners at the same moment.

*Added on 2027-01-01: items 1, 2 and 4 and the wrapped app on a live day are still open.*

## 14. Calls to confirm

1. Approach A, the native SwiftUI app.
2. A new local git repository in the working folder, with no remote. *(As of 2027-01-01 it is also pushed to GitHub, `EugeneHil/smallcap-scanner`, public.)*
3. The exchanges are fixed; the thresholds are editable per mode and remembered.
4. The mode switch is manual, and the app remembers the last mode.
5. "Only stocks" applies to both modes, including the treatment of untagged foreign issuers.
6. Intervals: 8 seconds in mode 1, 4 seconds in mode 2, 60 seconds when not live, 30 seconds after a failure.
7. Real time through the user's TradingView cookie is an opt-in setting; anonymous use with the 15-minute delay works without any setup (the user confirmed they want the option).
8. Numeric columns are centred.
9. Status text shows New York time.
10. The window follows the system appearance.
11. No click-through from a ticker to TradingView or a broker.
12. A `scan` command-line tool ships with the package.
13. Tickers are marked through a right-click menu with four colours and a bulk reset in the footer (the interaction is shown in the second mockup).

## 15. Left to the builder

- Swift language mode and file organisation inside the targets.
- How the table, sorting, the segmented control and the settings window are built in SwiftUI.
- The exact status wording within the four cases of section 11.
- Where the localisation resource bundle goes inside the `.app`: the generated `Bundle.module` accessor searches fixed paths, so this has to be verified in the wrapped app.
- How the app guarantees Russian UI text on the user's Mac.
- The mechanism that keeps the refresh cadence when the app is in the background.
- How the cookie is stored (Keychain API or an equivalent protected store) and how it is masked.
- HTTP details: timeouts, User-Agent text, whether the cookie is sent as `sessionid` alone or with companion cookies.
- Test framework (Swift Testing or XCTest).
