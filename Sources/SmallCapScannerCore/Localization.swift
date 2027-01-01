import Foundation

/// Resolution of user-facing text. The Swift Package compiles the String
/// Catalog into the target's resource bundle; the bundle is looked up next to
/// the executable (`swift run`, tests) or inside the wrapped app's Resources.
/// On top of that, the ru localization is forced: the app must show Russian
/// regardless of the system language (design §15).
public enum Localization {
    static let resourceBundleName = "SmallCapScanner_SmallCapScannerCore"

    /// Marker for the module that physically contains this code: when the core
    /// is linked into a test bundle or framework, `Bundle(for:)` returns that
    /// container — the same trick SPM's generated bundle accessor uses.
    private class BundleFinder {}

    /// The core target's resource bundle, wherever SPM put it: inside the
    /// wrapped app's Resources, inside a test bundle's Resources, or next to
    /// a bare executable (`swift run`, release CLI).
    static let ui: Bundle = {
        let bundleName = "\(resourceBundleName).bundle"
        var directories: [URL] = []
        if let resourceURL = Bundle.main.resourceURL { directories.append(resourceURL) }
        let container = Bundle(for: BundleFinder.self)
        if let containerResourceURL = container.resourceURL { directories.append(containerResourceURL) }
        directories.append(Bundle.main.bundleURL)
        // Under `swift test` on some toolchains `Bundle.main` is the
        // toolchain's testing helper, so the bundle is only reachable from
        // the test bundle's own location.
        for start in [Bundle.main.executableURL, container.bundleURL, container.executableURL] {
            guard var dir = start?.deletingLastPathComponent() else { continue }
            for _ in 0..<8 {
                directories.append(dir)
                let parent = dir.deletingLastPathComponent()
                if parent == dir { break }
                dir = parent
            }
        }
        for directory in directories {
            if let bundle = Bundle(url: directory.appendingPathComponent(bundleName)) {
                return bundle
            }
        }
        return .main
    }()

    /// The ru localization inside `ui`, loaded directly so lookups never
    /// depend on the system's preferred languages.
    static let russian: Bundle = {
        if let loctablePath = ui.path(forResource: "Localizable", ofType: "loctable"),
           let lproj = Bundle(path: loctablePath + "/ru.lproj") {
            return lproj
        }
        if let lprojPath = ui.path(
            forResource: nil, ofType: "lproj", inDirectory: nil, forLocalization: "ru"),
           let lproj = Bundle(path: lprojPath) {
            return lproj
        }
        return ui
    }()
}

/// The single lookup for user-facing text. Keys are the English source
/// strings of the String Catalog; the Russian translation is returned, with
/// the English key as fallback for anything not yet translated.
public func loc(_ key: String) -> String {
    NSLocalizedString(
        key, tableName: "Localizable", bundle: Localization.russian, value: key, comment: ""
    )
}

/// Convenience for a formatted localized string, e.g. `locf("Updated %@", "07:42")`.
public func locf(_ key: String, _ arguments: CVarArg...) -> String {
    String(format: loc(key), locale: Locale(identifier: "ru_RU"), arguments: arguments)
}
