/// How fresh the numbers of the latest response are (design §5). Anonymous
/// requests always carry `delayed_streaming_900`; a logged-in account is
/// expected to report `streaming` (unverified until a trading day). Anything
/// else is shown as its raw text, never claimed to be real time.
public enum StatusColour: Sendable, Equatable {
    case green
    case amber
    case grey
    case red
}

public enum DataMode: Equatable, Sendable {
    case delayed15
    case realtime
    case other(String)

    public static func from(_ updateMode: String?) -> DataMode {
        switch updateMode {
        case "delayed_streaming_900": return .delayed15
        case "streaming": return .realtime
        case let .some(raw): return .other(raw)
        case nil: return .other("—")
        }
    }

    public var label: String {
        switch self {
        case .delayed15: return loc("Data delayed 15 min")
        case .realtime: return loc("Real-time data")
        case let .other(raw): return raw
        }
    }

    public var colour: StatusColour {
        switch self {
        case .delayed15: return .amber
        case .realtime: return .green
        case .other: return .grey
        }
    }
}
