import Foundation

/// A client of the TradingView scanner endpoint. Injectable so tests and the
/// model can run against fakes; `cookie` is the user's own `sessionid` value
/// (design §5), nil for anonymous requests.
public protocol TradingViewScanner: Sendable {
    func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse
}

/// The real client: one POST per scan, JSON body from `ScanRequest`, optional
/// `sessionid` cookie, 15-second timeout.
public struct URLSessionScanner: TradingViewScanner {
    /// The endpoint behind the TradingView screener (design §3).
    public static let endpoint = URL(string: "https://scanner.tradingview.com/america/scan")!

    public let session: URLSession

    /// Its own session, not `URLSession.shared`: ephemeral, with the system
    /// cookie store off, so nothing stored by other apps or frameworks gets
    /// mixed into the hand-built `Cookie` header.
    private static let dedicatedSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    /// `session` is for tests (a stubbed protocol); the default is the dedicated session.
    public init(session: URLSession? = nil) {
        self.session = session ?? Self.dedicatedSession
    }

    public func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse {
        var urlRequest = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = request.httpBody
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let cookie = cookie.map({ $0.trimmingCharacters(in: .whitespaces) }), !cookie.isEmpty {
            urlRequest.setValue("sessionid=\(cookie)", forHTTPHeaderField: "Cookie")
        }
        let (data, urlResponse) = try await session.data(for: urlRequest)
        guard let http = urlResponse as? HTTPURLResponse else {
            throw ScanError.badResponse("no HTTP response")
        }
        guard http.statusCode == 200 else {
            throw ScanError.http(http.statusCode)
        }
        return try ScanResponse.decode(data: data, columns: request.allColumnKeys)
    }
}
