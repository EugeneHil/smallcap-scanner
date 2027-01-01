import Testing
import Foundation
@testable import SmallCapScannerCore

@Suite struct SessionCookieTests {
    @Test(arguments: [
        "abc123", " abc123 ", "\n abc123\n", "sessionid=abc123", "SESSIONID=abc123", "SessionId=abc123",
        " sessionid=abc123 ",
    ])
    func pastedFormsGiveTheBareValue(_ raw: String) {
        #expect(SessionCookie.normalize(raw) == .success("abc123"))
    }

    @Test(arguments: [
        "", "   ", "sessionid=", "sessionid=abc; other=1", "abc=1", "ab c", "abc\tdef", "sessionid=abc def",
    ])
    func anythingButABareValueIsRejected(_ raw: String) {
        #expect(SessionCookie.normalize(raw) == .failure(.invalid))
    }

    @Test func storedValueIsNormalisedOnce() {
        // The header is built as `sessionid=<value>`; a doubled prefix must never reach it.
        let value = try! SessionCookie.normalize(" sessionid=XYZ ").get()
        #expect(value == "XYZ")
        #expect(!value.lowercased().hasPrefix("sessionid="))
    }
}
