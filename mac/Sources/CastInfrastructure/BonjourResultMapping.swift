import Foundation
import Network

extension BonjourService {
    /// The service behind one NWBrowser result; nil for results that are not DNS-SD services.
    init?(endpoint: NWEndpoint, metadata: NWBrowser.Result.Metadata) {
        guard case .service(let name, _, _, _) = endpoint else { return nil }
        self.init(name: name, txt: Self.txt(metadata))
    }

    private static func txt(_ metadata: NWBrowser.Result.Metadata) -> [String: String] {
        guard case .bonjour(let record) = metadata else { return [:] }
        return record.dictionary
    }
}

/// What a browser state change means for the device list.
enum BrowserReaction: Sendable, Equatable {
    case none
    /// The network went away (NWBrowser keeps retrying): what was seen is no longer trustworthy.
    case reset
    /// The browser gave up: clear the list and end the event stream.
    case resetAndFinish
    /// Stopped on purpose: end the event stream.
    case finish

    init(_ state: NWBrowser.State) {
        switch state {
        case .waiting: self = .reset
        case .failed: self = .resetAndFinish
        case .cancelled: self = .finish
        default: self = .none
        }
    }

    var clearsDevices: Bool { self == .reset || self == .resetAndFinish }

    var endsStream: Bool { self == .resetAndFinish || self == .finish }
}
