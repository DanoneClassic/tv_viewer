import CastDomain
import Testing

/// T8.7 (docs/architecture.md "Match TV display mode"): on by default, kept with the other choices.
@Suite struct MatchTVPreferenceTests {
    @Test func matchTvIsOnByDefault() {
        #expect(StreamPreferences.standard.matchTV)
        #expect(StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil).matchTV)
    }

    @Test func matchTvCanBeTurnedOff() {
        #expect(!StreamPreferences(profile: .quality, audioEnabled: true, displayId: nil, matchTV: false).matchTV)
    }
}
