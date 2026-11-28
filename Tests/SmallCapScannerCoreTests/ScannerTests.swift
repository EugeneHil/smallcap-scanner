import Testing
import Foundation
@testable import SmallCapScannerCore

/// Intercepts URLSession traffic and serves a canned response.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: Data?
    nonisolated(unsafe) static var nextResponse: (status: Int, body: Data) = (200, Data("{}".utf8))

    static func reset() {
        lastRequest = nil
        lastBody = nil
        nextResponse = (200, Data("{}".utf8))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            let bufferSize = 64 * 1024
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
            defer { buffer.deallocate() }
            while stream.hasBytesAvailable {
                let read = stream.read(buffer, maxLength: bufferSize)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
            stream.close()
            Self.lastBody = data
        } else {
            Self.lastBody = request.httpBody
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: Self.nextResponse.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.nextResponse.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite(.serialized) struct ScannerTests {
    private func stubbedScanner() -> URLSessionScanner {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSessionScanner(session: URLSession(configuration: configuration))
    }

    private let request = ScanRequest(mode: .premarket, thresholds: Mode.premarket.defaultThresholds)

    @Test func sendsPostWithBodyAndCookieHeader() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.nextResponse = (200, Data("""
        {"totalCount":1,"data":[{"s":"NASDAQ:WETO","d":["WETO"]}]}
        """.utf8))
        let scanner = stubbedScanner()
        let response = try await scanner.scan(request, cookie: "SECRET")

        let sent = try #require(StubURLProtocol.lastRequest)
        #expect(sent.url?.absoluteString == "https://scanner.tradingview.com/america/scan")
        #expect(sent.httpMethod == "POST")
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(sent.value(forHTTPHeaderField: "Cookie") == "sessionid=SECRET")
        #expect(StubURLProtocol.lastBody == request.httpBody)
        #expect(response.rows.count == 1)
        #expect(response.rows[0].ticker == "WETO")
    }

    @Test func noCookieOmitsHeader() async throws {
        StubURLProtocol.reset()
        let scanner = stubbedScanner()
        _ = try await scanner.scan(request, cookie: nil)
        let sent = try #require(StubURLProtocol.lastRequest)
        #expect(sent.value(forHTTPHeaderField: "Cookie") == nil)
    }

    @Test func httpErrorSurfacesAsScanError() async {
        StubURLProtocol.reset()
        StubURLProtocol.nextResponse = (500, Data())
        let scanner = stubbedScanner()
        do {
            _ = try await scanner.scan(request, cookie: nil)
            Issue.record("expected ScanError.http(500)")
        } catch {
            #expect(error as? ScanError == .http(500))
        }
    }
}
