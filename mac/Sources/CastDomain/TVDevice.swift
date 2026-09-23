import Foundation

/// A source indicating how the device was discovered.
public enum Source: Sendable, Equatable {
    case discovered
    case manual
}

/// Network endpoint for a device (either mDNS service or explicit host:port).
public enum Endpoint: Sendable, Equatable, Hashable {
    case service(name: String)
    case hostPort(host: String, port: UInt16)
}

/// Video or audio resolution.
public struct Resolution: Sendable, Equatable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// A television device on the network.
public struct TVDevice: Sendable, Equatable {
    public let id: String
    public let name: String
    public let model: String?
    public let endpoint: Endpoint
    public let maxResolution: Resolution?
    public let videoCodecs: [String]
    public let source: Source

    public init(
        id: String,
        name: String,
        model: String?,
        endpoint: Endpoint,
        maxResolution: Resolution?,
        videoCodecs: [String],
        source: Source
    ) {
        self.id = id
        self.name = name
        self.model = model
        self.endpoint = endpoint
        self.maxResolution = maxResolution
        self.videoCodecs = videoCodecs
        self.source = source
    }

    /// Parse a device from mDNS TXT record fields.
    ///
    /// - Parameter serviceName: The mDNS service instance name (e.g., "MyTV._http._tcp.local.").
    /// - Parameter txt: TXT record dictionary with keys: v (version), id, nm (name), md (model),
    ///   res (resolution "WxH"), vc (video codecs comma-list).
    /// - Returns: A TVDevice if the record is valid, or nil if required fields are missing or malformed.
    ///
    /// Rules:
    /// - Returns nil if v != "1" or id is missing/empty.
    /// - Name falls back to serviceName if nm is missing or empty.
    /// - Malformed resolution (res) results in nil maxResolution (does not fail the entire parse).
    /// - Missing or empty video codecs (vc) results in empty array.
    public static func fromTXT(serviceName: String, txt: [String: String]) -> TVDevice? {
        guard let version = txt["v"], version == "1" else { return nil }
        guard let id = txt["id"], !id.isEmpty else { return nil }

        let name = (txt["nm"]?.isEmpty ?? true) ? serviceName : txt["nm"]!
        let model = txt["md"]

        // Parse resolution
        var maxResolution: Resolution? = nil
        if let resStr = txt["res"], !resStr.isEmpty {
            let parts = resStr.split(separator: "x", omittingEmptySubsequences: false)
            if parts.count == 2,
               let width = Int(parts[0]),
               let height = Int(parts[1]) {
                maxResolution = Resolution(width: width, height: height)
            }
        }

        // Parse video codecs
        let videoCodecs: [String]
        if let vcStr = txt["vc"], !vcStr.isEmpty {
            videoCodecs = vcStr.split(separator: ",").map { String($0) }
        } else {
            videoCodecs = []
        }

        let endpoint = Endpoint.service(name: serviceName)

        return TVDevice(
            id: id,
            name: name,
            model: model,
            endpoint: endpoint,
            maxResolution: maxResolution,
            videoCodecs: videoCodecs,
            source: .discovered
        )
    }
}

/// Errors when parsing manual device entries.
public enum ManualEntryError: Sendable, Equatable, Error {
    case empty
    case badPort
}

/// Parser for manual device entries.
public enum ManualEntry {
    /// Parse a manual device entry from "host:port" or "host" format.
    ///
    /// - Parameter text: Input string in format "host:port" or "host" (port defaults to 47800).
    /// - Returns: Result with a TVDevice on success, or ManualEntryError on failure.
    ///
    /// Rules:
    /// - Whitespace is trimmed.
    /// - Empty or whitespace-only input returns .empty error.
    /// - Port must be numeric, > 0, and <= 65535. Invalid port returns .badPort error.
    /// - Port defaults to 47800 if omitted.
    /// - Device id is "manual:host:port", name is "host".
    public static func parse(_ text: String) -> Result<TVDevice, ManualEntryError> {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .failure(.empty) }

        let parts = trimmed.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let host = String(parts[0])

        let port: UInt16
        if parts.count > 1 {
            guard let portInt = UInt16(parts[1]), portInt > 0 else {
                return .failure(.badPort)
            }
            port = portInt
        } else {
            port = 47800
        }

        let id = "manual:\(host):\(port)"
        let device = TVDevice(
            id: id,
            name: host,
            model: nil,
            endpoint: .hostPort(host: host, port: port),
            maxResolution: nil,
            videoCodecs: [],
            source: .manual
        )
        return .success(device)
    }
}

/// A directory of discovered and manually-added TV devices.
///
/// Maintains a sorted list of devices: discovered devices first, then manual devices.
/// Within each group, devices are sorted by name (localized case-insensitive), with ties broken by id.
public struct DeviceDirectory: Sendable {
    private var discovered: [TVDevice] = []
    private var manual: [TVDevice] = []

    public init() {}

    /// Apply a browse event to the directory.
    ///
    /// - .found(device): Adds or updates a device by id.
    /// - .lost(id): Removes a discovered device by id (manual devices are unaffected).
    /// - .reset: Clears all discovered devices (manual devices are retained).
    public mutating func apply(_ event: BrowseEvent) {
        switch event {
        case .found(let device):
            // Update or add the device
            if let index = discovered.firstIndex(where: { $0.id == device.id }) {
                discovered[index] = device
            } else {
                discovered.append(device)
            }
        case .lost(let id):
            discovered.removeAll { $0.id == id }
        case .reset:
            discovered.removeAll()
        }
    }

    /// Add a manual device to the directory.
    public mutating func addManual(_ device: TVDevice) {
        manual.append(device)
    }

    /// Remove a manual device by id.
    public mutating func removeManual(id: String) {
        manual.removeAll { $0.id == id }
    }

    /// Sorted list of all devices: discovered first, then manual.
    /// Within each group, sorted by name (localized case-insensitive), then by id.
    public var devices: [TVDevice] {
        let sortedDiscovered = discovered.sorted { a, b in
            let nameCompare = a.name.localizedCaseInsensitiveCompare(b.name)
            if nameCompare == .orderedSame {
                return a.id < b.id
            }
            return nameCompare == .orderedAscending
        }
        let sortedManual = manual.sorted { a, b in
            let nameCompare = a.name.localizedCaseInsensitiveCompare(b.name)
            if nameCompare == .orderedSame {
                return a.id < b.id
            }
            return nameCompare == .orderedAscending
        }
        return sortedDiscovered + sortedManual
    }
}

/// Browse events for device discovery.
public enum BrowseEvent: Sendable, Equatable {
    case found(TVDevice)
    case lost(id: String)
    case reset
}
