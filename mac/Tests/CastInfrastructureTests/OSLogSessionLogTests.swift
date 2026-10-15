import CastDomain
import CastInfrastructure
import Foundation
import OSLog
import Testing

/// T8.6: session lines land in the unified log under dev.tvcast.mac / session, readable with
/// `log stream --predicate 'subsystem == "dev.tvcast.mac"'`.
@Suite struct OSLogSessionLogTests {
    @Test func aTransitionIsWrittenToTheUnifiedLogUnderTheSessionCategory() throws {
        let started = Date().addingTimeInterval(-1)
        OSLogSessionLog().record(SessionLogEntry(event: .stopRequested, from: .idle, to: .idle, effects: [.closeConnection]))

        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let lines = try store.getEntries(at: store.position(date: started))
            .compactMap { $0 as? OSLogEntryLog }
            .filter { $0.subsystem == OSLogSessionLog.subsystem && $0.category == OSLogSessionLog.category }
            .map(\.composedMessage)

        #expect(lines.contains("stopRequested: idle -> idle [closeConnection]"))
        #expect(OSLogSessionLog.subsystem == "dev.tvcast.mac")
        #expect(OSLogSessionLog.category == "session")
    }
}
