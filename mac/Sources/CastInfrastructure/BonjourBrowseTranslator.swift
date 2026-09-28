import CastDomain
import Foundation

/// One `_tvcast._tcp` service as the browser sees it: its instance name and TXT record.
struct BonjourService: Sendable, Equatable {
    let name: String
    let txt: [String: String]
}

/// Turns the browser's full result snapshots into `DeviceDirectory` events (docs/protocol.md §1).
/// Diffing snapshots, rather than following the browser's change list, keeps it right however the
/// browser batches changes. Receivers are keyed by their TXT `id`, which outlives service renames.
struct BonjourBrowseTranslator: Sendable {
    private var known: [String: TVDevice] = [:]

    mutating func update(_ services: [BonjourService]) -> [BrowseEvent] {
        let current = Self.devicesById(services)
        let lost = known.keys.filter { current[$0] == nil }.sorted().map { BrowseEvent.lost(id: $0) }
        let found = current.keys.sorted().compactMap { id -> BrowseEvent? in
            let device = current[id]
            return device == known[id] ? nil : device.map(BrowseEvent.found)
        }
        known = current
        return lost + found
    }

    mutating func reset() -> [BrowseEvent] {
        known = [:]
        return [.reset]
    }

    /// The events a browser state change produces; see `BrowserReaction.endsStream` for the rest.
    mutating func handle(_ reaction: BrowserReaction) -> [BrowseEvent] {
        reaction.clearsDevices ? reset() : []
    }

    /// Valid receivers by id; when two services announce the same id, the first by name wins.
    private static func devicesById(_ services: [BonjourService]) -> [String: TVDevice] {
        let devices = services
            .sorted { $0.name < $1.name }
            .compactMap { TVDevice.fromTXT(serviceName: $0.name, txt: $0.txt) }
        return Dictionary(devices.map { ($0.id, $0) }) { first, _ in first }
    }
}
