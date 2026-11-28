import SwiftUI
import SmallCapScannerCore

@main
struct SmallCapScannerApp: App {
    @State private var model = ScreenerModel(
        scanner: URLSessionScanner(),
        defaults: .standard,
        cookieStore: KeychainCookieStore()
    )

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .frame(minWidth: 900, minHeight: 400)
                .task { await model.run() }
        }
        .defaultSize(width: 1180, height: 620)

        Settings {
            SettingsView(cookieStore: KeychainCookieStore())
        }
    }
}
