import Testing
import Foundation
@testable import SmallCapScannerCore

@Suite struct ScanRequestBodyTests {
    /// The canonical mode 1 body — identical to scripts/capture-fixtures.sh.
    private static func premarketBody() -> NSDictionary { [
        "filter": [
            ["left": "exchange", "operation": "in_range", "right": ["NASDAQ", "NYSE", "AMEX"]],
            ["left": "typespecs", "operation": "has_none_of", "right": ["etf"]],
            ["left": "premarket_volume", "operation": "greater", "right": 1_000_000],
            ["left": "premarket_close", "operation": "greater", "right": 0.3],
            ["left": "premarket_close", "operation": "less", "right": 40],
            ["left": "premarket_change", "operation": "greater", "right": -3],
        ],
        "columns": [
            "name", "premarket_volume", "float_shares_outstanding", "premarket_close",
            "premarket_change", "market_cap_calc", "country",
            "typespecs", "update_mode", "update_time", "premarket_time",
        ],
        "sort": ["sortBy": "premarket_volume", "sortOrder": "desc"],
        "range": [0, 2000],
        ]
    }

    /// The canonical mode 2 body — identical to scripts/capture-fixtures.sh.
    private static func regularBody() -> NSDictionary { [
        "filter": [
            ["left": "exchange", "operation": "in_range", "right": ["NASDAQ", "NYSE", "AMEX"]],
            ["left": "typespecs", "operation": "has_none_of", "right": ["etf"]],
            ["left": "volume|5", "operation": "greater", "right": 500_000],
            ["left": "close", "operation": "greater", "right": 0.3],
            ["left": "close", "operation": "less", "right": 40],
            ["left": "change_from_open", "operation": "greater", "right": -5],
        ],
        "columns": [
            "name", "volume|5", "float_shares_outstanding", "change_from_open",
            "close", "country", "market_cap_calc",
            "typespecs", "update_mode", "update_time", "time",
        ],
        "sort": ["sortBy": "volume|5", "sortOrder": "desc"],
        "range": [0, 2000],
        ]
    }

    private func bodyObject(of request: ScanRequest) throws -> NSDictionary {
        try JSONSerialization.jsonObject(with: request.httpBody, options: []) as? NSDictionary
            ?? NSDictionary()
    }

    @Test func premarketBodyMatchesCapturedRequest() throws {
        let request = ScanRequest(mode: .premarket, thresholds: Mode.premarket.defaultThresholds)
        #expect(try bodyObject(of: request) == Self.premarketBody())
    }

    @Test func regularBodyMatchesCapturedRequest() throws {
        let request = ScanRequest(mode: .regular, thresholds: Mode.regular.defaultThresholds)
        #expect(try bodyObject(of: request) == Self.regularBody())
    }

    @Test func thresholdEditRebuildsBody() throws {
        var thresholds = Mode.premarket.defaultThresholds
        thresholds.volumeMin = 2_000_000
        thresholds.priceMin = 0.5
        thresholds.priceMax = 20
        thresholds.changeMin = -1
        let request = ScanRequest(mode: .premarket, thresholds: thresholds)
        let body = try bodyObject(of: request)
        let filters = body["filter"] as? [NSDictionary] ?? []
        #expect(filters.count == 6)
        #expect((filters[2]["right"] as? Double) == 2_000_000)
        #expect((filters[3]["right"] as? Double) == 0.5)
        #expect((filters[4]["right"] as? Double) == 20)
        #expect((filters[5]["right"] as? Double) == -1)
    }

    @Test func referenceRequestMatchesBody() throws {
        let request = ScanRequest.reference(.premarket)
        let body = try bodyObject(of: request)
        #expect(body == [
            "filter": [["left": "name", "operation": "equal", "right": "AAPL"]],
            "columns": ["name", "premarket_time", "time", "update_mode", "update_time"],
            "range": [0, 1],
        ])
        #expect(body["sort"] == nil)
    }
}
