import Foundation

/// What the app was launched with. `--connect <host[:port]>` connects to that TV at start, as if it
/// had been typed into "Add TV…": emulator checkpoints run with nobody at the Mac.
public struct LaunchOptions: Sendable, Equatable {
    public let connectTarget: String?

    public init(arguments: [String]) {
        let value = arguments.firstIndex(of: "--connect").flatMap { flag in
            arguments.indices.contains(flag + 1) ? arguments[flag + 1] : nil
        }
        connectTarget = value.flatMap { $0.isEmpty ? nil : $0 }
    }
}
