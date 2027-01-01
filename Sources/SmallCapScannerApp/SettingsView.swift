import SwiftUI
import SmallCapScannerCore

/// The settings window (⌘,): one masked field for the user's own TradingView
/// session cookie, one line of help (design §9). The cookie is stored in the
/// Keychain only; each request then carries it and returns real-time data
/// (confirmed live on 2026-12-31: `update_mode = streaming`). The pasted text
/// is normalised by `SessionCookie`: a `sessionid=` prefix is dropped, anything
/// that is not a bare cookie value is refused with an inline error.
struct SettingsView: View {
    let cookieStore: CookieStoring

    @State private var draft = ""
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
        }
        .padding(16)
        .frame(width: 420)
        .onAppear { refreshState() }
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
