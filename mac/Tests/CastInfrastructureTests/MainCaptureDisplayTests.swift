import CastDomain
import CoreGraphics
import Testing
@testable import CastInfrastructure

/// The real main display. A headless runner (no display attached) cannot answer, so it only runs
/// where a main display is active.
@Suite(.enabled(if: CGDisplayIsActive(CGMainDisplayID()) != 0, "needs an active main display"))
struct MainCaptureDisplayTests {
    /// Retina: the stream is planned in backing pixels, never fewer than the display's points.
    @Test func theMainDisplayIsReportedInPixelsNotPoints() throws {
        let main = CGMainDisplayID()

        let size = try #require(MainCaptureDisplay().pixelSize())

        #expect(size.width >= CGDisplayPixelsWide(main))
        #expect(size.height >= CGDisplayPixelsHigh(main))
        #expect(size.width > 0 && size.height > 0)
    }
}
