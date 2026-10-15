import CastDomain
import Foundation
import Testing
import TestSupport

/// T8.7: with Match TV on, the display is switched before the stream is negotiated, so the stream
/// is planned from the new size and fills the TV.
@Suite struct StreamAutoStartMatchTests {
    private func sut(matchTV: Bool, profile: StreamProfile = .lowLatency) throws -> (StreamAutoStart, FakeDisplayModes) {
        let modes = try displayModes(DisplayModeMatcherTests.macbook)
        let display = FakeDisplayModes(modes: modes, current: modes[0])
        let settings = StreamSettings(store: InMemoryPreferencesStore(
            StreamPreferences(profile: profile, audioEnabled: false, displayId: nil, matchTV: matchTV)))
        let matcher = DisplayModeMatcher(modes: display, displayId: { FakeDisplayModes.displayId })
        return (StreamAutoStart(settings: settings, display: display, matcher: matcher), display)
    }

    private func plannedResolution(_ event: SenderEvent) -> Resolution? {
        guard case .startRequested(let start) = event else { return nil }
        return start.video.resolution
    }

    @Test func matchTvPlansTheStreamFromTheSwitchedMode() throws {
        let (autoStart, display) = try sut(matchTV: true)

        let event = autoStart.event(for: LiveLinkFixture.ready.link)

        #expect(display.switches.count == 1)
        #expect(plannedResolution(event) == Resolution(width: 1920, height: 1080))
    }

    @Test func withMatchTvOffTheDisplayIsLeftAndTheStreamStillHasTheTvShape() throws {
        let (autoStart, display) = try sut(matchTV: false)

        let event = autoStart.event(for: LiveLinkFixture.ready.link)

        #expect(display.switches.isEmpty)
        #expect(plannedResolution(event) == Resolution(width: 1920, height: 1080))
    }

    /// The TV's 1080p display is the limit even when the profile allows 4K.
    @Test func theTvDisplayLimitsTheModeAsMuchAsTheProfile() throws {
        let (autoStart, display) = try sut(matchTV: true, profile: .quality)

        _ = autoStart.event(for: LiveLinkFixture.ready.link)

        #expect(display.mode == (try displayMode("1920x1080@1x/60", id: 1)))
    }

    /// Turning Match TV off while the display is switched (settings apply live) puts the mode back.
    @Test func turningMatchTvOffPutsTheSwitchedModeBack() throws {
        let modes = try displayModes(DisplayModeMatcherTests.macbook)
        let display = FakeDisplayModes(modes: modes, current: modes[0])
        let store = InMemoryPreferencesStore(
            StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil, matchTV: true))
        let matcher = DisplayModeMatcher(modes: display, displayId: { FakeDisplayModes.displayId })
        let autoStart = StreamAutoStart(settings: StreamSettings(store: store), display: display, matcher: matcher)
        _ = autoStart.event(for: LiveLinkFixture.ready.link)
        #expect(display.switches.count == 1)

        store.save(StreamPreferences(profile: .lowLatency, audioEnabled: false, displayId: nil, matchTV: false))
        let settings = StreamSettings(store: store)
        _ = StreamAutoStart(settings: settings, display: display, matcher: matcher).event(for: LiveLinkFixture.ready.link)

        #expect(display.restores == 1)
    }
}
