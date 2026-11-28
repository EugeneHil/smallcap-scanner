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

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func scan(_ request: ScanRequest, cookie: String?) async throws -> ScanResponse {
        var urlRequest = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        urlRequest.httpMethod = "POST"
        urlRequest.httpBody = request.httpBody
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let cookie, !cookie.isEmpty {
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
