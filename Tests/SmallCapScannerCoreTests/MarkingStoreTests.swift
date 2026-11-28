import Testing
import Foundation
@testable import SmallCapScannerCore

@MainActor
@Suite(.serialized) struct MarkingStoreTests {
    private func freshDefaults() -> UserDefaults {
        let name = "MarkingStoreTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func setReplaceAndCount() {
        let defaults = freshDefaults()
        let store = MarkingStore(defaults: defaults)
        #expect(store.markedCount == 0)

        store.set(.yellow, for: "WETO")
        #expect(store.markings["WETO"] == .yellow)
        #expect(store.markedCount == 1)

        // A new colour replaces an existing marking (design §9).
        store.set(.purple, for: "WETO")
        #expect(store.markings["WETO"] == .purple)
        #expect(store.markedCount == 1)
    }

    @Test func clearSingleAndBulk() {
        let defaults = freshDefaults()
        let store = MarkingStore(defaults: defaults)
        store.set(.red, for: "A")
        store.set(.blue, for: "B")
        #expect(store.markedCount == 2)

        store.clear("A")
        #expect(store.markings["A"] == nil)
        #expect(store.markings["B"] == .blue)

        store.clearAll()
        #expect(store.markings.isEmpty)
        #expect(store.markedCount == 0)
    }

    @Test func markingsSurviveFreshStore() {
        let defaults = freshDefaults()
        let store = MarkingStore(defaults: defaults)
        store.set(.yellow, for: "WETO")
        store.set(.purple, for: "NIVF")

        let reloaded = MarkingStore(defaults: defaults)
        #expect(reloaded.markings == ["WETO": .yellow, "NIVF": .purple])
        #expect(reloaded.markedCount == 2)
    }

    @Test func clearAllDoesNotAffectOtherKeys() {
        let defaults = freshDefaults()
        defaults.set("keep", forKey: "unrelated")
        let store = MarkingStore(defaults: defaults)
        store.set(.red, for: "A")
        store.clearAll()
        #expect(defaults.string(forKey: "unrelated") == "keep")
    }
}
