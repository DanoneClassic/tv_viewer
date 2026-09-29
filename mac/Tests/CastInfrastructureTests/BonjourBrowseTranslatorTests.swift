import CastDomain
import Foundation
import Testing
@testable import CastInfrastructure

private func txt(id: String, name: String? = nil, version: String = "1") -> [String: String] {
    var record = ["v": version, "id": id]
    record["nm"] = name
    return record
}

private func service(_ name: String, id: String, nm: String? = nil) -> BonjourService {
    BonjourService(name: name, txt: txt(id: id, name: nm))
}

private func device(_ serviceName: String, id: String, nm: String? = nil) -> TVDevice {
    TVDevice.fromTXT(serviceName: serviceName, txt: txt(id: id, name: nm))!
}

@Suite struct BonjourBrowseTranslatorTests {
    @Test func firstSnapshotReportsEveryValidReceiverAsFound() {
        var translator = BonjourBrowseTranslator()

        let events = translator.update([service("Living Room", id: "b"), service("Bedroom", id: "a")])

        #expect(events == [.found(device("Bedroom", id: "a")), .found(device("Living Room", id: "b"))])
    }

    @Test(arguments: [
        ["v": "2", "id": "x"],
        ["v": "1"],
        ["v": "1", "id": ""],
        [:],
    ])
    func servicesWithoutAValidTXTRecordAreIgnored(record: [String: String]) {
        var translator = BonjourBrowseTranslator()

        #expect(translator.update([BonjourService(name: "Odd", txt: record)]) == [])
    }

    @Test func anUnchangedSnapshotReportsNothing() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a")])

        #expect(translator.update([service("TV", id: "a")]) == [])
    }

    @Test func aServiceThatDisappearsIsLostByItsReceiverId() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a"), service("Other", id: "b")])

        #expect(translator.update([service("Other", id: "b")]) == [.lost(id: "a")])
    }

    @Test func aChangedTXTRecordIsReportedAsFoundAgain() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a", nm: "Old name")])

        let events = translator.update([service("TV", id: "a", nm: "New name")])

        #expect(events == [.found(device("TV", id: "a", nm: "New name"))])
    }

    @Test func aServiceThatNowAnnouncesAnotherIdLosesTheOldOne() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a")])

        let events = translator.update([service("TV", id: "b")])

        #expect(events == [.lost(id: "a"), .found(device("TV", id: "b"))])
    }

    @Test func aServiceWhoseTXTBecomesInvalidIsLost() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a")])

        let events = translator.update([BonjourService(name: "TV", txt: ["v": "2", "id": "a"])])

        #expect(events == [.lost(id: "a")])
    }

    @Test func aReceiverSeenUnderTwoServiceNamesStaysWhileOneRemains() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a"), service("TV (2)", id: "a")])

        let events = translator.update([service("TV (2)", id: "a")])

        #expect(events.allSatisfy { $0 != .lost(id: "a") })
    }

    @Test func duplicateIdsResolveToTheFirstServiceNameInOrder() {
        var translator = BonjourBrowseTranslator()

        let events = translator.update([service("TV (2)", id: "a"), service("TV", id: "a")])

        #expect(events == [.found(device("TV", id: "a"))])
    }

    @Test(arguments: [
        (BrowserReaction.none, [BrowseEvent](), false),
        (.reset, [.reset], false),
        (.resetAndFinish, [.reset], true),
        (.finish, [], true),
    ])
    func browserReactionsYieldEventsAndSayWhetherTheStreamEnds(
        reaction: BrowserReaction,
        events: [BrowseEvent],
        ends: Bool
    ) {
        var translator = BonjourBrowseTranslator()

        #expect(translator.handle(reaction) == events)
        #expect(reaction.endsStream == ends)
    }

    @Test func aResetReactionMakesTheNextSnapshotFindReceiversAgain() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a")])

        _ = translator.handle(.reset)

        #expect(translator.update([service("TV", id: "a")]) == [.found(device("TV", id: "a"))])
    }

    @Test func aNoneReactionKeepsWhatWasSeen() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a")])

        _ = translator.handle(.none)

        #expect(translator.update([service("TV", id: "a")]) == [])
    }

    @Test func resetForgetsEveryReceiverSoTheNextSnapshotFindsThemAgain() {
        var translator = BonjourBrowseTranslator()
        _ = translator.update([service("TV", id: "a")])

        #expect(translator.reset() == [.reset])
        #expect(translator.update([service("TV", id: "a")]) == [.found(device("TV", id: "a"))])
    }
}
