import Testing
import Foundation
@testable import SmallCapScannerCore

@Suite struct DecodeTests {
    private static func fixture(_ name: String) throws -> Data {
        let url = try #require(
            Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
            "fixture \(name).json not found"
        )
        return try Data(contentsOf: url)
    }

    /// Hand-crafted response: exercises every positional slot, nulls in the
    /// middle, empty and null typespecs. 1795770000 = Fri 2026-11-27 04:00 NY.
    private static let handCrafted = """
    {"totalCount":2,"data":[
     {"s":"NASDAQ:WETO","d":["WETO",52200000,914810,0.6491,28.86,33000000,"China",["common"],"delayed_streaming_900",1795776135,1795770000]},
     {"s":"NYSE:BABA","d":["BABA",null,null,null,null,null,"Cayman Islands",[],"delayed_streaming_900",1795776135,1795770000]}]}
    """

    @Test func handCraftedResponseMapsPositionalValues() throws {
        let response = try ScanResponse.decode(data: Data(Self.handCrafted.utf8), columns: Mode.premarket.allColumnKeys)
        #expect(response.totalCount == 2)
        #expect(response.rows.count == 2)

        let first = response.rows[0]
        #expect(first.symbol == "NASDAQ:WETO")
        #expect(first.exchange == "NASDAQ")
        #expect(first.ticker == "WETO")
        #expect(first.values["name"] == .string("WETO"))
        #expect(first.values["premarket_volume"] == .number(52_200_000))
        #expect(first.values["float_shares_outstanding"] == .number(914_810))
        #expect(first.values["premarket_close"] == .number(0.6491))
        #expect(first.values["premarket_change"] == .number(28.86))
        #expect(first.values["market_cap_calc"] == .number(33_000_000))
        #expect(first.values["country"] == .string("China"))
        #expect(first.values["typespecs"] == .list(["common"]))
        #expect(first.values["update_mode"] == .string("delayed_streaming_900"))
        #expect(first.values["update_time"] == .number(1_795_776_135))
        #expect(first.values["premarket_time"] == .number(1_795_770_000))

        let second = response.rows[1]
        #expect(second.exchange == "NYSE")
        #expect(second.ticker == "BABA")
        #expect(second.values["premarket_volume"] == .null)
        #expect(second.values["float_shares_outstanding"] == .null)
        #expect(second.values["premarket_close"] == .null)
        #expect(second.values["country"] == .string("Cayman Islands"))
        #expect(second.values["typespecs"] == .list([]))

        #expect(response.updateMode == "delayed_streaming_900")
        #expect(response.updateDate == Date(timeIntervalSince1970: 1_795_776_135))
    }

    @Test func missingTrailingSlotsDecodeAsNull() throws {
        let json = """
        {"totalCount":1,"data":[{"s":"NASDAQ:X","d":["X"]}]}
        """
        let response = try ScanResponse.decode(data: Data(json.utf8), columns: Mode.premarket.allColumnKeys)
        #expect(response.rows[0]["premarket_volume"] == .null)
        #expect(response.rows[0]["premarket_time"] == .null)
        #expect(response.updateMode == nil)
        #expect(response.updateDate == nil)
    }

    @Test func symbolWithoutColonSplitsToTickerOnly() throws {
        let json = """
        {"totalCount":1,"data":[{"s":"ODDLOT","d":["ODDL"]}]}
        """
        let response = try ScanResponse.decode(data: Data(json.utf8), columns: ["name"])
        #expect(response.rows[0].exchange == "")
        #expect(response.rows[0].ticker == "ODDLOT")
    }

    @Test func malformedResponseThrowsBadResponse() {
        #expect {
            _ = try ScanResponse.decode(data: Data("not json".utf8), columns: ["name"])
        } throws: { error in
            if case .badResponse = error as? ScanError { return true }
            return false
        }
    }

    @Test func recordedPremarketFixtureDecodes() throws {
        let response = try ScanResponse.decode(data: try Self.fixture("premarket"), columns: Mode.premarket.allColumnKeys)
        #expect(response.totalCount == 28)
        #expect(response.rows.count == 28)
        // Saturday anonymous capture: every row carries the 15-minute delay mark.
        #expect(response.updateMode == "delayed_streaming_900")
        #expect(response.updateDate != nil)
        let first = response.rows[0]
        #expect(first.symbol == "NASDAQ:WETO")
        #expect(first.ticker == "WETO")
        #expect(first.values["premarket_volume"] == .number(51_999_241))
        #expect(first.values["country"] == .string("China"))
        for row in response.rows {
            #expect(Set(row.values.keys).isSubset(of: Set(Mode.premarket.allColumnKeys)))
        }
    }

    @Test func recordedRegularFixtureDecodes() throws {
        let response = try ScanResponse.decode(data: try Self.fixture("regular"), columns: Mode.regular.allColumnKeys)
        #expect(response.totalCount == 110)
        #expect(response.rows.count == 110)
        #expect(response.updateMode == "delayed_streaming_900")
        let first = response.rows[0]
        #expect(first.symbol == "NYSE:NU")
        #expect(first.ticker == "NU")
        #expect(first.values["volume|5"] == .number(7_240_707))
        for row in response.rows {
            #expect(Set(row.values.keys).isSubset(of: Set(Mode.regular.allColumnKeys)))
        }
    }

    @Test func zeroRowsResponse() throws {
        let response = try ScanResponse.decode(data: try Self.fixture("zero-rows"), columns: Mode.premarket.allColumnKeys)
        #expect(response.totalCount == 0)
        #expect(response.rows.isEmpty)
        #expect(response.updateMode == nil)
    }

    @Test func referenceFixtureDecodes() throws {
        let response = try ScanResponse.decode(
            data: try Self.fixture("reference-aapl"),
            columns: ["name", "premarket_time", "time", "update_mode", "update_time"]
        )
        #expect(response.rows.count == 1)
        let row = response.rows[0]
        #expect(row.ticker == "AAPL")
        #expect(row.exchange == "NASDAQ")
        // Friday 2026-11-27: premarket 04:00 NY, regular open 09:30 NY.
        #expect(row.values["premarket_time"] == .number(1_795_770_000))
        #expect(row.values["time"] == .number(1_795_789_800))
    }
}
