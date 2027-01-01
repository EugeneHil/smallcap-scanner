import Foundation

/// Errors raised by the scanner client and response decoding.
public enum ScanError: Error, Equatable {
    /// The endpoint answered with a non-200 status.
    case http(Int)
    /// The endpoint answered 200 but the payload could not be decoded.
    case badResponse(String)
    /// The request never reached a usable HTTP answer: no connection, timeout,
    /// cancellation or any other error outside the scanner itself.
    case transport(String)
}

public extension ScanError {
    /// How the status headline names the failure. 401 and 403 mean the session
    /// cookie was rejected or has expired; 429 is request throttling; every
    /// other code reads as a lost connection.
    enum Kind: Equatable, Sendable {
        case cookieRejected
        case throttled
        case connection
    }

    var kind: Kind {
        switch self {
        case .http(401), .http(403): return .cookieRejected
        case .http(429): return .throttled
        default: return .connection
        }
    }
}
