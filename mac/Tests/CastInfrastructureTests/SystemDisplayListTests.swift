import CastDomain
import CoreGraphics
import Testing
@testable import CastInfrastructure

/// The real displays. A headless runner (no display attached) cannot answer, so it only runs
/// where a main display is active.
@Suite(.enabled(if: CGDisplayIsActive(CGMainDisplayID()) != 0, "needs an active main display"))
struct SystemDisplayListTests {
    @Test func theMainDisplayComesFirstInBackingPixels() throws {
        let displays = SystemDisplayList().displays()

        let first = try #require(displays.first)
        #expect(first.isMain)
        #expect(first.id == CGMainDisplayID())
        #expect(first.size.width >= Int(CGDisplayPixelsWide(first.id)))
        #expect(first.size.height >= Int(CGDisplayPixelsHigh(first.id)))
    }

    @Test func onlyOneDisplayIsTheMainOne() {
        #expect(SystemDisplayList().displays().filter(\.isMain).count == 1)
    }

    @Test func theMainDisplayAgreesWithWhatTheStreamPlannerUses() throws {
        let first = try #require(SystemDisplayList().displays().first)

        #expect(MainCaptureDisplay().pixelSize() == first.size)
    }
}
