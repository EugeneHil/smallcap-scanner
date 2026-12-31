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

    // MARK: Picker tool

    @Test func toolDefaultsToFirstColour() {
        let store = MarkingStore(defaults: freshDefaults())
        #expect(store.tool == .yellow)
    }

    @Test func toolPersistsAcrossFreshStore() {
        let defaults = freshDefaults()
        let store = MarkingStore(defaults: defaults)
        store.selectTool(.red)
        #expect(MarkingStore(defaults: defaults).tool == .red)

        // "No colour" is a selection of its own, not a reset to the default.
        store.selectTool(nil)
        #expect(MarkingStore(defaults: defaults).tool == nil)
    }

    @Test(arguments: ["magenta", "", "5"])
    func unreadableStoredToolFallsBackToDefault(stored: String) {
        let defaults = freshDefaults()
        defaults.set(stored, forKey: "markingTool")
        #expect(MarkingStore(defaults: defaults).tool == .yellow)
    }

    @Test func nonStringStoredToolFallsBackToDefault() {
        let defaults = freshDefaults()
        defaults.set(7, forKey: "markingTool")
        #expect(MarkingStore(defaults: defaults).tool == .yellow)
    }

    @Test func applyToolMarksWithSelectedColour() {
        let store = MarkingStore(defaults: freshDefaults())
        store.selectTool(.blue)
        store.applyTool(to: "WETO")
        #expect(store.markings["WETO"] == .blue)

        // The tool follows the picker: a new colour replaces the marking.
        store.selectTool(.purple)
        store.applyTool(to: "WETO")
        #expect(store.markings["WETO"] == .purple)
        #expect(store.markedCount == 1)
    }

    @Test func applyToolWithNoColourClears() {
        let store = MarkingStore(defaults: freshDefaults())
        store.set(.red, for: "WETO")
        store.selectTool(nil)
        store.applyTool(to: "WETO")
        #expect(store.markings["WETO"] == nil)
        #expect(store.markedCount == 0)

        // Clearing an unmarked ticker is harmless.
        store.applyTool(to: "NIVF")
        #expect(store.markings.isEmpty)
    }

    @Test func sameColourClickTogglesTheMarkingOff() {
        let store = MarkingStore(defaults: freshDefaults())
        store.selectTool(.red)
        store.applyTool(to: "WETO")
        #expect(store.markings["WETO"] == .red)
        store.applyTool(to: "WETO")
        #expect(store.markings["WETO"] == nil)
        #expect(store.markedCount == 0)
    }

    @Test func toolAndMarkingsPersistIndependently() {
        let defaults = freshDefaults()
        let store = MarkingStore(defaults: defaults)
        store.selectTool(.blue)
        store.set(.red, for: "A")
        store.clearAll()
        let reloaded = MarkingStore(defaults: defaults)
        #expect(reloaded.markings.isEmpty)
        #expect(reloaded.tool == .blue)

        reloaded.set(.yellow, for: "B")
        #expect(MarkingStore(defaults: defaults).tool == .blue)
        #expect(MarkingStore(defaults: defaults).markings == ["B": .yellow])
    }
}
