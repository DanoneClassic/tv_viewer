import AppKit
import CastDomain
import CastInfrastructure
import Foundation
import Testing

/// The workspace posts sleep and wake on its own notification center; a test can post them too,
/// so no real sleep is needed.
@Suite(.timeLimit(.minutes(1))) struct WorkspacePowerEventsTests {
    @Test func sleepAndWakeAreReportedInOrder() async {
        let events = WorkspacePowerEvents().events()
        let center = NSWorkspace.shared.notificationCenter

        center.post(name: NSWorkspace.willSleepNotification, object: NSWorkspace.shared)
        center.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)

        var received: [PowerEvent] = []
        for await event in events {
            received.append(event)
            if received.count == 2 { break }
        }
        #expect(received == [.willSleep, .didWake])
    }

    @Test func otherWorkspaceNotificationsAreNotReported() async {
        let events = WorkspacePowerEvents().events()
        let center = NSWorkspace.shared.notificationCenter

        center.post(name: NSWorkspace.screensDidSleepNotification, object: NSWorkspace.shared)
        center.post(name: NSWorkspace.didWakeNotification, object: NSWorkspace.shared)

        var first: PowerEvent?
        for await event in events {
            first = event
            break
        }
        #expect(first == .didWake)
    }
}

/// NWPathMonitor reports the current path as soon as it starts; the test only checks that it
/// arrives and is translated, whatever network the machine is on.
@Suite(.timeLimit(.minutes(1))) struct PathMonitorEventsTests {
    @Test func theCurrentPathArrivesAtStart() async {
        var first: NetworkPath?
        for await path in PathMonitorEvents().paths() {
            first = path
            break
        }
        let path = try? #require(first)
        #expect(path?.isSatisfied == true || path?.interfaces.isEmpty == true)
    }
}
