import SwiftUI
import SmallCapScannerCore

@main
struct SmallCapScannerApp: App {
#if SCANNER_E2E
    /// Set only when the app was launched by the offline e2e harness; nil in
    /// normal use, where the app talks to the real endpoint and Keychain.
    /// The harness exists only in the e2e build (`-D SCANNER_E2E`).
    private let e2e = E2EHarness.shared
#endif

    /// One store for the model and the settings window: the cookie saved in
    /// the settings must be what the next request reads.
    private let cookieStore: CookieStoring
    @State private var model: ScreenerModel
    /// The chart link of each mode: the table opens a ticker in it and the
    /// settings window edits it.
    private let chartLinks: ChartLinkStore

    init() {
#if SCANNER_E2E
        let store: CookieStoring = e2e?.cookieStore ?? KeychainCookieStore()
        if let e2e {
            _model = State(initialValue: e2e.makeModel())
        } else {
            _model = State(initialValue: ScreenerModel(
                scanner: URLSessionScanner(), defaults: .standard, cookieStore: store
            ))
        }
#else
        let store = KeychainCookieStore()
        _model = State(initialValue: ScreenerModel(
            scanner: URLSessionScanner(), defaults: .standard, cookieStore: store
        ))
#endif
        cookieStore = store
        chartLinks = ChartLinkStore(defaults: .standard)
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model, chartLinks: chartLinks)
                .frame(minWidth: 900, minHeight: 400)
                .task {
                    #if SCANNER_E2E
                    if let e2e {
                        await e2e.run(model: model)
                        return
                    }
                    #endif
                    await model.run()
                }
        }
        .defaultSize(width: 1180, height: 620)

        Settings {
            SettingsView(cookieStore: cookieStore, chartLinks: chartLinks)
        }
    }
}
