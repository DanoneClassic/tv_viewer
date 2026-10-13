import CastDomain
import Foundation
import Testing
import TestSupport
@testable import CastPresentation

@MainActor private func makeViewModel() -> MenuBarViewModel {
    let session = SenderSession(
        identity: SenderIdentity(protocolVersion: 1, deviceId: "mac-1", deviceName: "MacBook"),
        trustStore: InMemoryTrustStore(), proofSigner: FakePairingProofSigner(), clock: FakeClock())
    let driver = SessionDriver(session: session, connector: FakeControlConnector(), trustSaver: FakeTrustSaver())
    return MenuBarViewModel(browser: FakeDeviceBrowser(), driver: driver)
}

/// "Add TV…" opens the address field on demand, so the menu stays calm until it is needed.
@MainActor @Suite struct MenuBarViewModelAddTVTests {
    @Test func theAddressFieldIsHiddenAtFirst() {
        #expect(!makeViewModel().isAddingTV)
    }

    @Test func addTvOpensTheAddressField() {
        let viewModel = makeViewModel()

        viewModel.beginAddingTV()

        #expect(viewModel.isAddingTV)
    }

    @Test func cancelClosesTheFieldAndForgetsTheError() {
        let viewModel = makeViewModel()
        viewModel.beginAddingTV()
        viewModel.connectManually("")

        viewModel.cancelAddingTV()

        #expect(!viewModel.isAddingTV)
        #expect(viewModel.manualEntryError == nil)
    }

    @Test func aBadAddressKeepsTheFieldOpenWithTheError() {
        let viewModel = makeViewModel()
        viewModel.beginAddingTV()

        viewModel.connectManually("tv:0")

        #expect(viewModel.isAddingTV)
        #expect(viewModel.manualEntryError == .badPort)
    }

    @Test func aGoodAddressConnectsAndClosesTheField() {
        let viewModel = makeViewModel()
        viewModel.beginAddingTV()

        viewModel.connectManually("tv.local")

        #expect(!viewModel.isAddingTV)
        #expect(viewModel.manualEntryError == nil)
    }
}
