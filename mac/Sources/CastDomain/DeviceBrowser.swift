import Foundation

/// Discovers receivers on the LAN (docs/protocol.md §1) and reports them as `DeviceDirectory`
/// events. One browser serves one `start()`; the stream ends after `stop()`.
public protocol DeviceBrowser: Sendable {
    func start() -> AsyncStream<BrowseEvent>
    func stop()
}
