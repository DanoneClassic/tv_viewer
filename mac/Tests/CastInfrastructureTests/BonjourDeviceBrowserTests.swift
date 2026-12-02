import CastDomain
import Foundation
import Network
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

    /// End to end through the local mDNS responder: a receiver advertised with a docs/protocol.md
    /// §1 TXT record shows up as `found`. The id is unique per run so other hosts cannot interfere.
    @Test(.timeLimit(.minutes(1)))
    func anAdvertisedReceiverIsFound() async throws {
        let id = UUID().uuidString.lowercased()
        let advertiser = try advertise(id: id, name: "Gate TV \(id.prefix(8))")
        defer { advertiser.cancel() }
        let browser = BonjourDeviceBrowser(serviceType: Self.testServiceType)
        defer { browser.stop() }

        var found: TVDevice?
        for await event in browser.start() {
            if case .found(let device) = event, device.id == id { found = device; break }
        }

        #expect(found?.name == "Gate TV \(id.prefix(8))")
    }

    private static let testServiceType = "_tvcast-test._tcp"

    private func advertise(id: String, name: String) throws -> NWListener {
        let txt = NWTXTRecord(["v": "1", "id": id, "nm": name, "res": "1920x1080", "vc": "h264", "ac": "pcm"])
        let listener = try NWListener(using: .tcp)
        listener.service = NWListener.Service(name: name, type: Self.testServiceType, domain: "local.", txtRecord: txt)
        listener.newConnectionHandler = { $0.cancel() }
        listener.start(queue: DispatchQueue(label: "dev.tvcast.tests.bonjour-advertiser"))
        return listener
    }

    /// After a network change the menu browses again with the same browser.
    @Test(.timeLimit(.minutes(1)))
    func aStoppedBrowserFindsAReceiverWhenStartedAgain() async throws {
        let id = UUID().uuidString.lowercased()
        let advertiser = try advertise(id: id, name: "Gate TV \(id.prefix(8))")
        defer { advertiser.cancel() }
        let browser = BonjourDeviceBrowser(serviceType: Self.testServiceType)
        defer { browser.stop() }
        let first = browser.start()
        browser.stop()
        for await _ in first {}

        var found: TVDevice?
        for await event in browser.start() {
            if case .found(let device) = event, device.id == id { found = device; break }
        }

        #expect(found?.id == id)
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
