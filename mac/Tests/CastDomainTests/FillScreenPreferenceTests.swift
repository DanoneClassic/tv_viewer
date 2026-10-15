import CastDomain
import Foundation
import Testing
import TestSupport

/// ADR-009: the picture is stretched over the whole TV unless the person asks for "Fill the screen" (crop).
@Suite struct FillScreenPreferenceTests {
    @Test func fillScreenIsOffByDefault() {
        #expect(!StreamPreferences.standard.fillScreen)
        #expect(!StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil).fillScreen)
    }

    @Test func fillScreenCanBeTurnedOn() {
        #expect(StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil, fillScreen: true).fillScreen)
    }

    @Test(arguments: [(false, ScreenFit.stretch), (true, ScreenFit.crop)])
    func theStreamIsPlannedToStretchOrToCrop(fillScreen: Bool, fit: ScreenFit) {
        let settings = StreamSettings(store: InMemoryPreferencesStore(
            StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil, matchTV: false, fillScreen: fillScreen)))
        let autoStart = StreamAutoStart(settings: settings, display: FakeCaptureDisplay(Resolution(width: 1470, height: 956)))

        let event = autoStart.event(for: LiveLinkFixture.ready.link)

        guard case .startRequested(let start) = event else {
            Issue.record("expected a start request, got \(event)")
            return
        }
        #expect(start.fit == fit)
    }
}
