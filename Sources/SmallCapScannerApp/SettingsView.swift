import SwiftUI
import SmallCapScannerCore

/// The settings window (⌘,): one masked field for the user's own TradingView
/// session cookie, one line of help (design §9). The cookie is stored in the
/// Keychain only; each request then carries it and may return real-time data
/// (unverified until a trading day).
struct SettingsView: View {
    let cookieStore: CookieStoring

    @State private var draft = ""
    @State private var hasCookie = false
    @State private var storeError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SecureField(loc("TradingView session cookie"), text: $draft)
                .textFieldStyle(.roundedBorder)

            Text(loc("Paste the sessionid cookie from your browser: DevTools → Application → Cookies → tradingview.com."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button(loc("Save")) {
                    cookieStore.saveCookie(draft.trimmingCharacters(in: .whitespaces))
                    draft = ""
                    refreshState()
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

    private func refreshState() {
        hasCookie = cookieStore.loadCookie() != nil
        storeError = cookieStore.lastError
    }
}
