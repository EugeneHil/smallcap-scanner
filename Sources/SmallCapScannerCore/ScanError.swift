import Foundation

/// Errors raised by the scanner client and response decoding.
public enum ScanError: Error, Equatable {
    /// The endpoint answered with a non-200 status.
    case http(Int)
    /// The endpoint answered 200 but the payload could not be decoded.
    case badResponse(String)
}
