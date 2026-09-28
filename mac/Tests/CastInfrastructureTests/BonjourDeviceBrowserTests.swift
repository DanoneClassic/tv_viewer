import CastDomain
import Foundation
import Testing
import CastInfrastructure

/// Guard tests for the thin NWBrowser wrapper. What the device list shows is decided by
/// BonjourBrowseTranslator and BrowserReaction (unit-tested); these only check the stream's
/// lifecycle and never wait for a real mDNS answer.
@Suite struct BonjourDeviceBrowserTests {
    @Test func browsesTheTVCastServiceType() {
        #expect(BonjourDeviceBrowser.serviceType == "_tvcast._tcp")
    }

    @Test(.timeLimit(.minutes(1)))
    func stoppingFinishesTheEventStream() async {
        let browser: any DeviceBrowser = BonjourDeviceBrowser(serviceType: "_tvcast-test._tcp")
        let events = browser.start()

        browser.stop()

        var received: [BrowseEvent] = []
        for await event in events { received.append(event) }
        #expect(received.allSatisfy { $0 == .reset })
    }

    @Test(.timeLimit(.minutes(1)))
    func stopBeforeAnyResultStillEndsTheStreamWhenCalledTwice() async {
        let browser = BonjourDeviceBrowser(serviceType: "_tvcast-test._tcp")
        let events = browser.start()

        browser.stop()
        browser.stop()

        for await _ in events {}
    }
}
