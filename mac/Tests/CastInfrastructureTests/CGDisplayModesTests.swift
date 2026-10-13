import CastDomain
import CoreGraphics
import Foundation
import Testing
@testable import CastInfrastructure

/// docs/architecture.md: the switch lives only as long as the app; `.forSession` would outlive a
/// crash until logout. Checked without a display.
@Suite struct CGDisplayModesOptionTests {
    @Test func theSwitchLastsOnlyWhileTheAppRuns() {
        #expect(CGDisplayModes.configureOption == .forAppOnly)
    }
}

/// The real display modes (T8.7). Needs a display: skipped, visibly, on a headless Mac (CI).
/// The switch goes to the current mode only, so the screen of the Mac running the tests does not change.
@Suite(.enabled(if: CGDisplayModes.mainDisplayHasModes, "needs a display (headless Mac)"))
struct CGDisplayModesTests {
    private let main = UInt32(CGMainDisplayID())

    @Test func theCurrentModeIsAmongTheDisplaysModes() throws {
        let modes = CGDisplayModes()

        let current = try #require(modes.currentMode(of: main))

        #expect(modes.modes(of: main).contains(current))
        #expect(current.pixelSize.width >= current.size.width)
    }

    @Test func hiDpiModesAreListedWhereTheDisplayHasThem() {
        let all = CGDisplayModes().modes(of: main)

        #expect(!all.isEmpty)
        #expect(all.allSatisfy { $0.size.width > 0 && $0.pixelSize.height > 0 })
    }

    @Test func switchingToTheCurrentModeAndRestoringLeavesItAsItWas() throws {
        let modes = CGDisplayModes()
        let current = try #require(modes.currentMode(of: main))

        try modes.switchMode(of: main, to: current)
        modes.restore()

        #expect(modes.currentMode(of: main) == current)
    }

    @Test func aModeTheDisplayDoesNotHaveIsRefused() {
        let unknown = DisplayModeOption(
            id: -42, size: Resolution(width: 1, height: 1), pixelSize: Resolution(width: 1, height: 1), refreshHz: 1)

        #expect(throws: DisplayModeSwitchError.unknownMode) { try CGDisplayModes().switchMode(of: main, to: unknown) }
    }
}
