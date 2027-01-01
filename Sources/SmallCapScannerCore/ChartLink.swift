import Foundation

/// The address a ticker click opens on TradingView: the user's chart layout
/// of the active mode with the ticker as its symbol. A link is the part of a
/// browser address before the query, `https://ru.tradingview.com/chart/<id>/`;
/// the symbol is appended as `?symbol=`.
public enum ChartLink {
    /// Used for a mode without a link of its own: TradingView's own chart.
    public static let plain = "https://ru.tradingview.com/chart/"

    /// Normalises a pasted or stored link: whitespace is trimmed and anything
    /// from `?` or `#` on is dropped, so an address copied from the browser
    /// with a symbol in it serves every ticker. Refuses what is not an HTTPS
    /// chart address of TradingView.
    public static func normalize(_ text: String) -> String? {
        var link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in ["?", "#"] {
            if let index = link.firstIndex(of: Character(marker)) {
                link = String(link[..<index])
            }
        }
        guard let components = URLComponents(string: link),
              components.scheme?.lowercased() == "https",
              let host = components.host?.lowercased(),
              host == "tradingview.com" || host.hasSuffix(".tradingview.com"),
              components.user == nil, components.password == nil,
              components.path.hasPrefix("/chart"),
              components.query == nil, components.fragment == nil
        else { return nil }
        var normalised = components
        normalised.host = host
        return normalised.url?.absoluteString
    }

    /// The link of a mode with `symbol` appended; a link that no longer
    /// validates falls back to the plain chart, so a click always opens one.
    public static func url(_ link: String?, for symbol: String) -> URL? {
        let base = normalize(link ?? "") ?? normalize(plain)!
        // Spelled out as in a browser address bar, `NASDAQ%3ANVDA`; the
        // components API would leave the colon bare.
        return URL(string: base + "?symbol=" + symbol.addingPercentEncoding(
            withAllowedCharacters: Self.symbolCharacters
        )!)
    }

    private static var symbolCharacters: CharacterSet {
        var set = CharacterSet.alphanumerics
        for character in "-._~" { set.insert(character.unicodeScalars.first!) }
        return set
    }
}

/// The chart link of each mode, persisted in `UserDefaults` (design §13):
/// the user's own layouts differ between the premarket and the regular
/// session, so each mode keeps its own.
@MainActor
@Observable
public final class ChartLinkStore {
    @ObservationIgnored private let defaults: UserDefaults
    private static func key(_ id: ModeID) -> String { "chartLink.\(id.rawValue)" }

    /// The stored link per mode; "" when none is set.
    public private(set) var links: [ModeID: String] = [:]

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        var stored: [ModeID: String] = [:]
        for id in ModeID.allCases {
            stored[id] = defaults.string(forKey: Self.key(id)) ?? ""
        }
        links = stored
    }

    /// Stores the link, or clears it with "" or whitespace.
    public func setLink(_ text: String, for id: ModeID) {
        let link = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text
        links[id] = link
        defaults.set(link, forKey: Self.key(id))
    }
}
