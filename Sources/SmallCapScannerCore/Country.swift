import Foundation

/// How a country cell renders: the flag emoji and the Russian country name.
public struct CountryDisplay: Equatable, Sendable {
    public let flag: String?
    public let name: String
}

/// Maps TradingView's English country names (the `country` column, design §3)
/// to a flag and the Russian name. Names come from macOS locale data
/// (Foundation), with a small override table for names TradingView spells
/// differently and where the locale's Russian differs from common usage
/// (design §8). A name that cannot be matched is shown in English, no flag.
public enum Country {
    /// TradingView spellings / newer-CLDR names that must not go through the
    /// generic English lookup: direct ISO code.
    private static let codeOverrides: [String: String] = [
        "China": "CN",
        "China mainland": "CN",
        "USA": "US",
        "UK": "GB",
        "UAE": "AE",
        "British Virgin Islands": "VG",
        "Macao": "MO",
    ]

    /// Russian display names where the locale data differs from what the
    /// user's TradingView screeners show (design §8 pins both examples).
    private static let russianOverrides: [String: String] = [
        "CN": "Китай",
        "KY": "Каймановы острова",
    ]

    /// English region name → ISO code, built once from locale data.
    private static let englishNames: [String: String] = {
        var names: [String: String] = codeOverrides
        let english = Locale(identifier: "en_US")
        for region in Locale.Region.isoRegions {
            let code = region.identifier
            if let name = english.localizedString(forRegionCode: code) {
                names[name] = code
            }
        }
        return names
    }()

    private static let russian = Locale(identifier: "ru_RU")

    public static func display(_ raw: String?) -> CountryDisplay {
        guard let raw else { return CountryDisplay(flag: nil, name: "—") }
        guard let code = englishNames[raw] else {
            return CountryDisplay(flag: nil, name: raw)
        }
        let name = russianOverrides[code]
            ?? russian.localizedString(forRegionCode: code)
            ?? raw
        return CountryDisplay(flag: flagEmoji(code), name: name)
    }

    /// Two regional-indicator codepoints per ISO letter, e.g. CN → 🇨🇳.
    private static func flagEmoji(_ code: String) -> String? {
        guard code.count == 2, code.allSatisfy({ $0.isLetter && $0.isASCII }) else { return nil }
        let scalars = code.uppercased().unicodeScalars.map {
            Unicode.Scalar(0x1F1E6 + ($0.value - 65))!
        }
        return String(scalars.map { Character($0) })
    }
}
