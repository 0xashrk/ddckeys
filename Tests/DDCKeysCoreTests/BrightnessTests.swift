import CoreGraphics
import Testing
@testable import DDCKeysCore

struct BrightnessTests {
    func up(_ value: UInt16, max: UInt16 = 100, steps: Int = 16, fine: Bool = false) -> UInt16 {
        Brightness.step(value, maximum: max, up: true, steps: steps, fine: fine)
    }

    func down(_ value: UInt16, max: UInt16 = 100, steps: Int = 16, fine: Bool = false) -> UInt16 {
        Brightness.step(value, maximum: max, up: false, steps: steps, fine: fine)
    }

    @Test func walksSixteenStepsFromZeroToMaximum() {
        var value: UInt16 = 0
        var seen: [UInt16] = []
        while value < 100 {
            value = up(value)
            seen.append(value)
        }
        #expect(seen == [6, 13, 19, 25, 31, 38, 44, 50, 56, 63, 69, 75, 81, 88, 94, 100])
    }

    @Test func offGridValuesMoveToTheNearestPointInThatDirection() {
        #expect(up(30) == 31)
        #expect(down(30) == 25)
        #expect(up(25) == 31)
        #expect(down(25) == 19)
    }

    @Test func clampsAtTheEnds() {
        #expect(up(100) == 100)
        #expect(down(0) == 0)
        #expect(up(150) == 100)
        #expect(down(150) == 94)
        #expect(down(3) == 0)
    }

    @Test func fineStepsAreAQuarterStep() {
        #expect(up(50, fine: true) == 52)
        #expect(down(50, fine: true) == 48)
    }

    @Test func alwaysMovesOnASmallRange() {
        var value: UInt16 = 0
        var presses = 0
        while value < 10 {
            let next = up(value, max: 10, fine: true)
            #expect(next > value)
            value = next
            presses += 1
        }
        #expect(presses == 10)
    }

    @Test func zeroMaximumStaysAtZero() {
        #expect(up(0, max: 0) == 0)
        #expect(down(0, max: 0) == 0)
    }

    @Test func chicletsRoundToQuarters() {
        #expect(Brightness.chiclets(0, maximum: 100) == 0)
        #expect(Brightness.chiclets(100, maximum: 100) == 16)
        #expect(Brightness.chiclets(50, maximum: 100) == 8)
        #expect(Brightness.chiclets(51, maximum: 100) == 8.25)
        #expect(Brightness.chiclets(1, maximum: 100) == 0.25)
        #expect(Brightness.chiclets(120, maximum: 100) == 16)
        #expect(Brightness.chiclets(5, maximum: 0) == 0)
    }

    @Test func keyActions() {
        #expect(Brightness.keyAction(flags: []) == .step(fine: false))
        #expect(Brightness.keyAction(flags: [.maskShift]) == .step(fine: false))
        #expect(Brightness.keyAction(flags: [.maskAlternate, .maskShift]) == .step(fine: true))
        #expect(Brightness.keyAction(flags: [.maskAlternate]) == .passThrough)
        #expect(Brightness.keyAction(flags: [.maskCommand]) == .passThrough)
        #expect(Brightness.keyAction(flags: [.maskControl, .maskAlternate, .maskShift]) == .passThrough)
        #expect(Brightness.keyAction(flags: [.maskSecondaryFn, .maskAlphaShift]) == .step(fine: false))
    }
}
