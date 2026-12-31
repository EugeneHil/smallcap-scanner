import SwiftUI
import SmallCapScannerCore

@main
struct SmallCapScannerApp: App {
    /// Set only when the app was launched by the offline e2e harness; nil in
    /// normal use, where the app talks to the real endpoint and Keychain.
    private let e2e = E2EHarness.shared

    @State private var model: ScreenerModel

    init() {
        if let e2e {
            _model = State(initialValue: e2e.makeModel())
        } else {
            _model = State(initialValue: ScreenerModel(
                scanner: URLSessionScanner(),
                defaults: .standard,
                cookieStore: KeychainCookieStore()
            ))
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 400)
                .task {
                    if let e2e {
                        await e2e.run(model: model)
                    } else {
                        await model.run()
                    }
                }
        }
        .defaultSize(width: 1180, height: 620)

        Settings {
            SettingsView(cookieStore: e2e?.cookieStore ?? KeychainCookieStore())
        }
    }
}
