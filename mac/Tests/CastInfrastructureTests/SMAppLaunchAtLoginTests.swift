import ServiceManagement
import Testing
@testable import CastInfrastructure

/// The decisions around SMAppService. Registering the real login item is not tested: it would
/// change the login items of whoever runs the tests.
@Suite struct SMAppLaunchAtLoginTests {
    @Test(arguments: [
        (SMAppService.Status.enabled, true),
        (.requiresApproval, false),
        (.notRegistered, false),
        (.notFound, false),
    ])
    func onlyAnEnabledItemOpensTheAppAtLogin(status: SMAppService.Status, expected: Bool) {
        #expect(SMAppLaunchAtLogin.isEnabled(status) == expected)
    }

    /// register() succeeds but the user still has to approve the item in System Settings.
    @Test func anItemWaitingForApprovalIsReportedAsRefused() {
        #expect(throws: SMAppLaunchAtLogin.Failure.needsApproval) {
            try SMAppLaunchAtLogin.verify(.requiresApproval)
        }
    }

    @Test(arguments: [SMAppService.Status.enabled, .notRegistered, .notFound])
    func otherStatusesAreNotARefusal(status: SMAppService.Status) throws {
        try SMAppLaunchAtLogin.verify(status)
    }
}
