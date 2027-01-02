import Foundation
import Testing
@testable import EveryTime

struct DiaperFieldsTests {
    private func diaper() -> LaborEvent {
        var e = LaborEvent(kind: .diaper, time: Date(timeIntervalSince1970: 1_800_000_000)); e.setPee(.normal)
        return e
    }

    @Test func amountsDecideTheType() {
        var e = diaper()
        #expect(e.diaper == .wet)
        e.setPoop(.runny)
        #expect(e.diaper == .both)
        e.setPee(nil)
        #expect(e.diaper == .dirty && e.pee == nil)
        e.setPoop(nil)
        #expect(e.diaper == .dry && e.badge == nil)
        e.setPee(.lots)
        #expect(e.diaper == .wet && e.pee == .lots)
    }

    @Test func aColourAloneMeansSoftPoop() {
        var e = diaper()
        e.toggleStool(.yellow)
        #expect(e.diaper == .both && e.texture == .soft && e.stool == .yellow)
        e.toggleStool(.yellow)
        #expect(e.stool == nil && e.texture == .soft)
    }

    @Test func noPoopClearsItsDetails() {
        var e = diaper()
        e.toggleStool(.red)
        e.setPoop(nil)
        #expect(e.stool == nil && e.texture == nil && e.diaper == .wet)
    }
}
