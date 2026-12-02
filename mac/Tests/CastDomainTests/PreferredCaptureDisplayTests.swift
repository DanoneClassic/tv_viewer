import CastDomain
import Foundation
import Testing
import TestSupport

private let main = DisplayOption(id: 1, size: Resolution(width: 3024, height: 1964), isMain: true)
private let external = DisplayOption(id: 7, size: Resolution(width: 3840, height: 2160), isMain: false)

private struct FixedDisplayList: DisplayList {
    let options: [DisplayOption]
    func displays() -> [DisplayOption] { options }
}

/// The display the stream is planned from and captured: one answer for both, from the settings.
@Suite struct PreferredCaptureDisplayTests {
    private func sut(displayId: UInt32?, connected: [DisplayOption]) -> PreferredCaptureDisplay {
        let preferences = StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: displayId)
        return PreferredCaptureDisplay(
            settings: StreamSettings(store: InMemoryPreferencesStore(preferences)), displays: FixedDisplayList(options: connected))
    }

    /// T8.7: the display whose mode Match TV switches is the one that will be captured.
    @Test(arguments: [(UInt32?.none, UInt32?(1)), (7, 7), (9, 1)])
    func theDisplayToSwitchIsTheCapturedOne(chosen: UInt32?, switched: UInt32?) {
        #expect(sut(displayId: chosen, connected: [main, external]).displayIdToSwitch() == switched)
    }

    @Test func withNoDisplayThereIsNothingToSwitch() {
        #expect(sut(displayId: nil, connected: []).displayIdToSwitch() == nil)
    }

    @Test func withoutAChoiceTheMainDisplayIsPlannedAndCaptured() {
        let display = sut(displayId: nil, connected: [main, external])

        #expect(display.pixelSize() == main.size)
        #expect(display.captureDisplayId() == nil)
    }

    @Test func aChosenDisplayIsPlannedFromItsOwnSizeAndCaptured() {
        let display = sut(displayId: 7, connected: [main, external])

        #expect(display.pixelSize() == external.size)
        #expect(display.captureDisplayId() == 7)
    }

    @Test func aDisconnectedChoiceFallsBackToTheMainDisplayInBothPlaces() {
        let display = sut(displayId: 7, connected: [main])

        #expect(display.pixelSize() == main.size)
        #expect(display.captureDisplayId() == nil)
    }

    @Test func noDisplayAtAllLeavesNothingToPlan() {
        #expect(sut(displayId: nil, connected: []).pixelSize() == nil)
    }

    @Test func theFirstDisplayStandsInWhenNoneIsMarkedMain() {
        let display = sut(displayId: nil, connected: [external])

        #expect(display.pixelSize() == external.size)
    }
}
