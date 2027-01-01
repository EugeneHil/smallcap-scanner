import SwiftUI
import SmallCapScannerCore

/// The settings window (⌘,): one masked field for the user's own TradingView
/// session cookie, one line of help (design §9). The cookie is stored in the
/// Keychain only; each request then carries it and returns real-time data
/// (confirmed live on 2026-12-31: `update_mode = streaming`). The pasted text
/// is normalised by `SessionCookie`: a `sessionid=` prefix is dropped, anything
/// that is not a bare cookie value is refused with an inline error. Below it,
/// the chart link of each mode: the user's own layout that a ticker click
/// opens (⌘, then Return in a field saves it).
struct SettingsView: View {
    let cookieStore: CookieStoring
    let chartLinks: ChartLinkStore

    @State private var draft = ""
    @State private var chartDrafts: [ModeID: String] = [:]
    @State private var chartError = false
    @State private var chartSaved = false
    @State private var hasCookie = false
    @State private var storeError: String?
    /// Why the draft cannot be saved; cleared by the next edit.
    @State private var inputError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SecureField(loc("TradingView session cookie"), text: $draft)
                .textFieldStyle(.roundedBorder)

            Text(loc("Paste the sessionid cookie from your browser: DevTools → Application → Cookies → tradingview.com."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let inputError {
                Text(inputError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button(loc("Save")) {
                    save()
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)

                Button(loc("Clear cookie"), role: .destructive) {
                    cookieStore.deleteCookie()
                    refreshState()
                }
                .disabled(!hasCookie && storeError == nil)
            }

            if let storeError {
                Text(storeError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(hasCookie ? loc("Cookie saved") : loc("No cookie set — anonymous mode, data delayed 15 min"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Text(loc("Chart links"))
                .font(.headline)
            chartLinkField(.premarket, title: loc("Premarket chart link"))
            chartLinkField(.regular, title: loc("Regular session chart link"))
            Text(loc("Paste your chart layout address from the browser. A click on a ticker opens it with that ticker; an empty field opens a plain chart."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if chartError {
                Text(loc("Paste a TradingView chart address: https://ru.tradingview.com/chart/…"))
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if chartSaved {
                Text(loc("Chart links saved"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(width: 420)
        .onAppear {
            refreshState()
            for id in ModeID.allCases {
                chartDrafts[id] = chartLinks.links[id] ?? ""
            }
        }
    }

    /// Saved on Return: an empty field means the plain chart; an address
    /// copied with a symbol in it is accepted and keeps only its layout part.
    private func chartLinkField(_ id: ModeID, title: String) -> some View {
        TextField(title, text: Binding(
            get: { chartDrafts[id] ?? "" },
            set: { chartDrafts[id] = $0 }
        ))
        .textFieldStyle(.roundedBorder)
        .onSubmit { saveChartLink(id) }
    }

    private func saveChartLink(_ id: ModeID) {
        let text = chartDrafts[id] ?? ""
        if text.trimmingCharacters(in: .whitespaces).isEmpty {
            chartLinks.setLink("", for: id)
        } else if let link = ChartLink.normalize(text) {
            chartLinks.setLink(link, for: id)
            chartDrafts[id] = link
        } else {
            chartError = true
            chartSaved = false
            return
        }
        chartError = false
        chartSaved = true
    }

    /// A leading `sessionid=` is tolerated; other cookies, a second `=` or
    /// spaces inside the value are not.
    private func save() {
        switch SessionCookie.normalize(draft) {
        case let .success(value):
            cookieStore.saveCookie(value)
            draft = ""
            inputError = nil
        case .failure:
            inputError = loc("Paste the cookie value alone: without “sessionid=”, other cookies or spaces.")
        }
        refreshState()
    }

    private func refreshState() {
        hasCookie = cookieStore.loadCookie() != nil
        storeError = cookieStore.lastError
    }
}
