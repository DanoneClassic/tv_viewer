import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.7: the matcher switches the captured display once per stream and restores it once.
@Suite struct DisplayModeMatcherTests {
    static let macbook = "1440x900@2x/60 1920x1080@1x/60 960x540@2x/60"
    static let fullHd = Resolution(width: 1920, height: 1080)

    private func rig(_ modes: String = macbook, failsSwitches: Bool = false, display: UInt32? = FakeDisplayModes.displayId)
        throws -> (DisplayModeMatcher, FakeDisplayModes) {
        let all = try displayModes(modes)
        let fake = FakeDisplayModes(modes: all, current: all[0], failsSwitches: failsSwitches)
        return (DisplayModeMatcher(modes: fake, displayId: { display }), fake)
    }

    @Test func aStreamSwitchesTheDisplayToTheChosenMode() throws {
        let (matcher, modes) = try rig()

        matcher.match(tv: Self.fullHd, limit: Self.fullHd)

        #expect(modes.switches == [try displayMode("1920x1080@1x/60", id: 1)])
        #expect(matcher.hasSwitched)
    }

    @Test(arguments: ["1440x900@2x/60 1920x1200@1x/60", "1920x1080@1x/60"])
    func noFittingModeOrTheCurrentOneLeavesTheDisplayAlone(modes text: String) throws {
        let (matcher, modes) = try rig(text)

        matcher.match(tv: Self.fullHd, limit: Self.fullHd)

        #expect(modes.switches.isEmpty)
        #expect(!matcher.hasSwitched)
    }

    @Test func aFailedSwitchIsSilentAndNothingIsRestored() throws {
        let (matcher, modes) = try rig(failsSwitches: true)

        matcher.match(tv: Self.fullHd, limit: Self.fullHd)
        matcher.restore()

        #expect(!matcher.hasSwitched)
        #expect(modes.restores == 0)
    }

    @Test func withoutADisplayNothingHappens() throws {
        let (matcher, modes) = try rig(display: nil)

        matcher.match(tv: Self.fullHd, limit: Self.fullHd)

        #expect(modes.switches.isEmpty)
    }

    @Test func restoringPutsTheOriginalModeBackOnce() throws {
        let (matcher, modes) = try rig()
        matcher.match(tv: Self.fullHd, limit: Self.fullHd)

        matcher.restore()
        matcher.restore()

        #expect(modes.restores == 1)
        #expect(modes.mode == (try displayMode("1440x900@2x/60")))
        #expect(!matcher.hasSwitched)
    }

    /// A retry that connects again plans the stream again; the display is already right.
    @Test func matchingAgainWhileSwitchedKeepsTheSwitch() throws {
        let (matcher, modes) = try rig()
        matcher.match(tv: Self.fullHd, limit: Self.fullHd)

        matcher.match(tv: Self.fullHd, limit: Self.fullHd)

        #expect(modes.switches.count == 1)
        #expect(matcher.hasSwitched)
    }

    @Test func nothingToRestoreWithoutASwitch() throws {
        let (matcher, modes) = try rig()

        matcher.restore()

        #expect(modes.restores == 0)
    }
}
