import Foundation
import Observation

/// The four marking colours of the picker and the right-click menu (design §9).
public enum MarkingColour: String, Codable, CaseIterable, Sendable {
    case yellow
    case red
    case blue
    case purple
}

/// Ticker → colour, keyed by ticker symbol, shared by both modes, persisted
/// in `UserDefaults` and restored on launch (design §13). Markings never
/// affect filtering or sorting.
///
/// The store also holds the picker's selected colour, the "tool": a click on
/// a row swatch applies it to that ticker, and nil ("No colour") removes the
/// marking instead. The tool is persisted too, so the picker stays where the
/// user left it.
@MainActor
@Observable
public final class MarkingStore {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private static let storageKey = "markings"
    @ObservationIgnored private static let toolKey = "markingTool"
    /// Stored value of "No colour": it is a selection of its own and must not
    /// read back as the default.
    @ObservationIgnored private static let noColourValue = "none"

    public private(set) var markings: [String: MarkingColour] = [:]

    /// The colour a row swatch click applies; nil is "No colour".
    public private(set) var tool: MarkingColour?

    public var markedCount: Int { markings.count }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([String: MarkingColour].self, from: data) {
            markings = stored
        }
        let storedTool = defaults.object(forKey: Self.toolKey) as? String
        if storedTool == Self.noColourValue {
            tool = nil
        } else {
            // Never chosen or unreadable: the first colour, so a click on a
            // swatch always does something visible.
            tool = storedTool.flatMap(MarkingColour.init(rawValue:)) ?? .yellow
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

    /// Selects the picker's colour; nil is "No colour".
    public func selectTool(_ colour: MarkingColour?) {
        tool = colour
        defaults.set(colour?.rawValue ?? Self.noColourValue, forKey: Self.toolKey)
    }

    /// A click on a row swatch: the selected colour marks the ticker, unless
    /// it already carries that colour, in which case the click removes the
    /// marking; "No colour" removes it too.
    public func applyTool(to ticker: String) {
        if let tool, markings[ticker] != tool {
            set(tool, for: ticker)
        } else {
            clear(ticker)
        }
    }

    private func persist() {
        let data = (try? JSONEncoder().encode(markings)) ?? Data()
        defaults.set(data, forKey: Self.storageKey)
    }
}
