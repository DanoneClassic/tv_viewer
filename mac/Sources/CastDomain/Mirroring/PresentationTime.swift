import Foundation

/// The mirroring pipeline keeps presentation times in microseconds; capture and encoder speak
/// CMTime (`value / timescale` seconds). The adapters convert through here.
public enum PresentationTime {
    static let microsPerSecond: Int64 = 1_000_000

    /// nil for an invalid time (timescale ≤ 0). Whole seconds and the remainder are scaled
    /// separately: host-time nanoseconds times 10⁶ would overflow Int64.
    public static func microseconds(value: Int64, timescale: Int32) -> Int64? {
        guard timescale > 0 else { return nil }
        let scale = Int64(timescale)
        let seconds = value / scale
        let remainder = value % scale
        return seconds * microsPerSecond + remainder * microsPerSecond / scale
    }
}
