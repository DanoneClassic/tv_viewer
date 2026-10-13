import CastDomain
import Foundation
import Testing

private let main = DisplayOption(id: 1, size: Resolution(width: 3024, height: 1964), isMain: true)
private let external = DisplayOption(id: 7, size: Resolution(width: 3840, height: 2160), isMain: false)

/// Which Mac display the stream captures: the chosen one while it is connected, else the main one.
@Suite struct PreferredDisplayTests {
    @Test func noChoiceFollowsTheMainDisplay() {
        let preferences = StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: nil)

        #expect(preferences.captureDisplayId(among: [main, external]) == nil)
    }

    @Test func aConnectedChoiceIsCaptured() {
        let preferences = StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: 7)

        #expect(preferences.captureDisplayId(among: [main, external]) == 7)
    }

    /// The external screen was unplugged since the choice was made: the stream falls back, it does not fail.
    @Test func aDisconnectedChoiceFallsBackToTheMainDisplay() {
        let preferences = StreamPreferences(profile: .lowLatency, audioEnabled: true, displayId: 7)

        #expect(preferences.captureDisplayId(among: [main]) == nil)
    }
}
