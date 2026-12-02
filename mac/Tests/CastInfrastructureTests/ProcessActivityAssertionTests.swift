import CastInfrastructure
import Foundation
import Testing

/// T8.5: while mirroring, App Nap is off and idle sleep is held back.
@Suite struct ProcessActivityAssertionTests {
    @Test func theActivityIsUserInitiatedLatencyCriticalAndKeepsTheMacAwake() {
        #expect(ProcessActivityAssertion.options.contains(.userInitiated))
        #expect(ProcessActivityAssertion.options.contains(.latencyCritical))
        #expect(ProcessActivityAssertion.options.contains(.idleSystemSleepDisabled))
    }

    @Test func theTokenIsKeptFromBeginUntilEnd() {
        let assertion = ProcessActivityAssertion()

        assertion.begin()
        #expect(assertion.isHeld)
        assertion.begin()
        #expect(assertion.isHeld, "a second begin keeps the one token")

        assertion.end()
        #expect(!assertion.isHeld)
        assertion.end()
        #expect(!assertion.isHeld)
    }
}
