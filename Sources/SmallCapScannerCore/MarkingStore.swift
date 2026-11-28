import Foundation
import Observation

/// The four marking colours of the right-click menu (design §9).
public enum MarkingColour: String, Codable, CaseIterable, Sendable {
    case yellow
    case red
    case blue
    case purple
}

/// Ticker → colour, keyed by ticker symbol, shared by both modes, persisted
/// in `UserDefaults` and restored on launch (design §13). Markings never
/// affect filtering or sorting.
@MainActor
@Observable
public final class MarkingStore {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private static let storageKey = "markings"

    public private(set) var markings: [String: MarkingColour] = [:]

    public var markedCount: Int { markings.count }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([String: MarkingColour].self, from: data) {
            markings = stored
        }
    }

    /// Marks a ticker, replacing an existing marking.
    public func set(_ colour: MarkingColour, for ticker: String) {
        markings[ticker] = colour
        persist()
    }

    /// Removes one marking.
    public func clear(_ ticker: String) {
        markings.removeValue(forKey: ticker)
        persist()
    }

    /// Removes every marking at once, no confirmation (design §9).
    public func clearAll() {
        markings.removeAll()
        persist()
    }

    private func persist() {
        let data = (try? JSONEncoder().encode(markings)) ?? Data()
        defaults.set(data, forKey: Self.storageKey)
    }
}
