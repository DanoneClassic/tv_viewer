import CastDomain
import CastInfrastructure
import CastProtocol
import Foundation
import TestSupport

/// Where the fake TV (`tv/receiver-cli`) listens. `make interop` starts it and exports both
/// variables; running this target by hand without them fails loudly instead of skipping.
struct InteropTarget {
    let port: UInt16
    let pin: String

    struct MissingEnvironment: Error, CustomStringConvertible {
        let description = "Set TVCAST_INTEROP_PORT and TVCAST_INTEROP_PIN, or run `make interop`."
    }

    static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment) throws -> InteropTarget {
        guard let port = environment["TVCAST_INTEROP_PORT"].flatMap(UInt16.init),
              let pin = environment["TVCAST_INTEROP_PIN"]
        else { throw MissingEnvironment() }
        return InteropTarget(port: port, pin: pin)
    }

    /// The fake TV's identity (receiver-cli default `--device-id`); the trust store is keyed by it.
    var tv: TVDevice {
        TVDevice(
            id: "tv-cli", name: "TV Cast CLI", model: nil,
            endpoint: .hostPort(host: "127.0.0.1", port: port),
            maxResolution: nil, videoCodecs: ["h264"], source: .manual
        )
    }
}

/// The wiring the app will have, kept minimal for tests: the real SenderSession, NWControlChannel,
/// HMACPairingProofSigner and KeychainTrustStore, with effects run in order. Only the PIN prompt
/// and the clock are the test's.
actor InteropDriver {
    private(set) var prompts: [Int] = []
    private(set) var failures: [SessionFailure] = []
    private(set) var received: [ControlMessage] = []
    private(set) var channelEnded = false

    private var session: SenderSession
    private let clock: FakeClock
    private let keychain: KeychainTrustStore
    private var channel: NWControlChannel?

    init(deviceId: String, keychain: KeychainTrustStore, clock: FakeClock = FakeClock(startMs: 1_000)) {
        self.clock = clock
        self.keychain = keychain
        session = SenderSession(
            identity: SenderIdentity(protocolVersion: 1, deviceId: deviceId, deviceName: "Interop Mac"),
            trustStore: keychain,
            proofSigner: HMACPairingProofSigner(),
            clock: clock
        )
    }

    var state: SenderState { session.state }

    func connect(to tv: TVDevice) async {
        await feed(.connectRequested(tv))
    }

    func submit(pin: String) async {
        await feed(.pinSubmitted(pin))
    }

    func stop() async {
        await feed(.stopRequested)
    }

    /// Moves time forward and ticks the session, as the app's timer would.
    func tick(afterMs delta: Int64) async {
        clock.advance(byMs: delta)
        await feed(.tick)
    }

    /// Polls until `condition` holds; fails the test with a timeout instead of hanging.
    func wait(timeout: Duration = .seconds(5), until condition: @Sendable (InteropDriver) async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if await condition(self) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    private func feed(_ event: SenderEvent) async {
        for effect in session.handle(event) { await run(effect) }
    }

    private func run(_ effect: SenderEffect) async {
        switch effect {
        case .openConnection(let endpoint): open(endpoint)
        case .showPinPrompt(let attemptsLeft): prompts.append(attemptsLeft)
        case .storeTrust(let receiverId, let token): try? keychain.save(pairingToken: token, forReceiver: receiverId)
        case .reportFailure(let failure): failures.append(failure)
        case .closeConnection: channel?.close()
        default: await send(effect)
        }
    }

    private func send(_ effect: SenderEffect) async {
        guard let message = SenderWireMapping.message(for: effect) else { return }
        try? await channel?.send(message)
    }

    private func open(_ endpoint: Endpoint) {
        let channel = NWControlChannel(endpoint: endpoint)
        self.channel = channel
        let events = channel.start()
        Task { [self] in
            for await event in events { await handle(event) }
            await markEnded()
        }
    }

    private func handle(_ event: ControlChannelEvent) async {
        if case .received(let message) = event { received.append(message) }
        await feed(SenderWireMapping.event(for: event))
    }

    private func markEnded() {
        channelEnded = true
    }
}
