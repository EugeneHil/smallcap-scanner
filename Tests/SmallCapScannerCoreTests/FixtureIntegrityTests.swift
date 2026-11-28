import Testing
import Foundation
@testable import SmallCapScannerCore

/// The recorded fixtures are ground truth for the decoding tests. A fixture
/// carrying the endpoint's own error payload would silently lie to them.
@Suite struct FixtureIntegrityTests {
    @Test func fixturesCarryNoEndpointError() throws {
        for name in ["premarket", "regular", "reference-aapl", "zero-rows"] {
            let url = try #require(
                Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"),
                "fixture \(name).json not found"
            )
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
            #expect(object?["error"] == nil, "fixture \(name).json recorded an endpoint error")
        }
    }
}
