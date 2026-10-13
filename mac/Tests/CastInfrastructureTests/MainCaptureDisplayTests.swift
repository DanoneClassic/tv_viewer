import AppKit
import CastDomain
import CoreGraphics
import Testing
@testable import CastInfrastructure

/// The real main display. A headless runner (no display attached) cannot answer, so it only runs
/// where a main display is active.
@Suite(.enabled(if: CGDisplayIsActive(CGMainDisplayID()) != 0, "needs an active main display"))
struct MainCaptureDisplayTests {
    /// Retina: `CGDisplayPixelsWide/High` answer in points, so the backing pixels are points times the scale factor.
    @MainActor @Test func theMainDisplayIsReportedInPixelsNotPoints() throws {
        let main = CGMainDisplayID()
        let scale = try #require(NSScreen.screens.first).backingScaleFactor

        let size = try #require(MainCaptureDisplay().pixelSize())

        #expect(size.width == CGDisplayPixelsWide(main) * Int(scale))
        #expect(size.height == CGDisplayPixelsHigh(main) * Int(scale))
    }
}
