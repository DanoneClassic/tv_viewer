import Foundation

/// What one handled event did: the event, the state it led to and the effects the session asked for.
/// The presentation reads these; the adapters have already run the wire and trust effects.
public struct SessionUpdate: Sendable, Equatable {
    public let event: SenderEvent
    public let state: SenderState
    public let effects: [SenderEffect]
}

/// Runs a `SenderSession` against its ports. Every event (UI, connection, timer) goes through one
/// queue, so effects are performed in order and one at a time. Decisions stay in the session.
public final class SessionDriver: Sendable {
    public let updates: AsyncStream<SessionUpdate>
    private let inbound: AsyncStream<SenderEvent>.Continuation
    /// Relay sleep, wake and path updates; cancelled with the driver, which ends those streams.
    private let relays: [Task<Void, Never>]

    /// Without `mirroring`, the stream effects reach no pipeline (the session still runs).
    /// Without `autoStart`, a connected session waits for `startRequested`.
    /// `power` and `network` feed sleep, wake and network path updates to the session.
    /// `log` gets one entry per update that did something (T8.6). `activity` is held while
    /// connected, streaming or retrying (T8.5, `ActivityHold`). `displayMatch` is restored whenever the
    /// session is neither (T8.7): the stream ended, failed, gave up retrying, or the Mac sleeps.
    public init(
        session: SenderSession,
        connector: any ControlConnector,
        trustSaver: any TrustSaver,
        mirroring: (any MirroringFactory)? = nil,
        autoStart: StreamAutoStart? = nil,
        power: (any SystemPowerEvents)? = nil,
        network: (any NetworkPathEvents)? = nil,
        log: (any SessionLog)? = nil,
        activity: (any ActivityAssertion)? = nil,
        displayMatch: DisplayModeMatcher? = nil
    ) {
        let (events, inbound) = AsyncStream.makeStream(of: SenderEvent.self)
        let (updates, outbound) = AsyncStream.makeStream(of: SessionUpdate.self)
        let worker = SessionWorker(
            session: session, connector: connector, trustSaver: trustSaver,
            media: MirroringRunner(factory: mirroring, inbound: inbound, clock: session.clock), autoStart: autoStart,
            inbound: inbound, outbound: outbound, log: log, activity: activity, displayMatch: displayMatch
        )
        Task {
            for await event in events { await worker.process(event) }
            outbound.finish()
        }
        self.updates = updates
        self.inbound = inbound
        relays = [
            Self.relay(power?.events(), as: \.sessionEvent, into: inbound),
            Self.relay(network?.paths(), as: SenderEvent.networkPathUpdated, into: inbound),
        ].compactMap { $0 }
    }

    /// Submits what `source` reports, translated by `event`, until the source ends.
    private static func relay<Element: Sendable>(
        _ source: AsyncStream<Element>?,
        as event: @escaping @Sendable (Element) -> SenderEvent,
        into inbound: AsyncStream<SenderEvent>.Continuation
    ) -> Task<Void, Never>? {
        guard let source else { return nil }
        return Task {
            for await element in source { inbound.yield(event(element)) }
        }
    }

    deinit {
        relays.forEach { $0.cancel() }
        inbound.finish()
    }

    public func submit(_ event: SenderEvent) {
        _ = inbound.yield(event)
    }
}

private actor SessionWorker {
    private var session: SenderSession
    private let connector: any ControlConnector
    private let trustSaver: any TrustSaver
    private let media: MirroringRunner
    private let autoStart: StreamAutoStart?
    private let inbound: AsyncStream<SenderEvent>.Continuation
    private let outbound: AsyncStream<SessionUpdate>.Continuation
    private let log: (any SessionLog)?
    private let activity: (any ActivityAssertion)?
    private var hold = ActivityHold()
    private let displayMatch: DisplayModeMatcher?
    private var connection: (any ControlConnection)?
    private var relay: Task<Void, Never>?
    /// Where the current control connection goes; the media stream goes to the same receiver.
    private var endpoint: Endpoint?

    init(
        session: SenderSession,
        connector: any ControlConnector,
        trustSaver: any TrustSaver,
        media: MirroringRunner,
        autoStart: StreamAutoStart?,
        inbound: AsyncStream<SenderEvent>.Continuation,
        outbound: AsyncStream<SessionUpdate>.Continuation,
        log: (any SessionLog)?,
        activity: (any ActivityAssertion)?,
        displayMatch: DisplayModeMatcher?
    ) {
        self.displayMatch = displayMatch
        self.log = log
        self.activity = activity
        self.session = session
        self.connector = connector
        self.trustSaver = trustSaver
        self.media = media
        self.autoStart = autoStart
        self.inbound = inbound
        self.outbound = outbound
    }

    func process(_ received: SenderEvent) async {
        guard let event = planned(received) else { return }
        let previous = session.state
        let effects = session.handle(event)
        record(SessionLogEntry(event: event, from: previous, to: session.state, effects: effects))
        for effect in effects {
            await perform(effect)
            let peer = effect.startsMirroring ? connection?.resolvedPeer() : nil
            await media.perform(effect, receiver: endpoint, peer: peer)
        }
        // The planner runs first: a `ready` that is about to stream (again) keeps its display mode.
        let next = autoStart?.event(from: previous, to: session.state)
        // Changed settings stop the stream only to plan it again, so the display mode stays as it is.
        let restarting = restartsStream(event)
        followStreamLifetime(startingStream: next != nil || restarting)
        outbound.yield(SessionUpdate(event: event, state: session.state, effects: effects))
        if let next { inbound.yield(next) }
        if restarting { inbound.yield(.startMirroringRequested) }
    }

    /// A restart (changed settings or a lower pixel-rate rung) that really stopped a stream (the link is `ready` again).
    private func restartsStream(_ event: SenderEvent) -> Bool {
        guard event == .restartStreamRequested || event == .pixelRateStepRequested, case .ready = session.state else { return false }
        return true
    }

    private func followStreamLifetime(startingStream: Bool) {
        switch hold.update(for: session.state) {
        case .begin: activity?.begin()
        case .end: activity?.end()
        case nil: break
        }
        if !startingStream, !session.state.streamsOrRetries { displayMatch?.restore() }
    }

    private func record(_ entry: SessionLogEntry) {
        guard !entry.isQuiet else { return }
        log?.record(entry)
    }

    /// The event the session should handle: a user's request for a stream becomes a planned
    /// `startRequested`, and is dropped unless the link is ready and a planner is configured.
    /// A pixel-rate step goes on only while streaming and when the planner found a lower rung.
    private func planned(_ event: SenderEvent) -> SenderEvent? {
        switch event {
        case .startMirroringRequested:
            guard case .ready(let link) = session.state else { return nil }
            return autoStart?.event(for: link)
        case .pixelRateStepRequested:
            guard case .streaming(let link, _) = session.state, autoStart?.stepDown(for: link) == true else { return nil }
            return event
        default:
            return event
        }
    }

    private func perform(_ effect: SenderEffect) async {
        switch effect {
        case .openConnection(let endpoint): open(endpoint)
        case .closeConnection: connection?.close()
        case .storeTrust(let receiverId, let token): store(token, receiverId)
        default: await sendFrame(effect)
        }
    }

    private func open(_ endpoint: Endpoint) {
        relay?.cancel()
        self.endpoint = endpoint
        let opened = connector.open(endpoint)
        connection = opened
        let inbound = inbound
        relay = Task { for await event in opened.events() { inbound.yield(event) } }
    }

    private func store(_ token: String, _ receiverId: String) {
        do {
            try trustSaver.save(pairingToken: token, forReceiver: receiverId)
        } catch {
            inbound.yield(.trustStoreFailed)
        }
    }

    private func sendFrame(_ effect: SenderEffect) async {
        guard effect.isFrame, let connection else { return }
        do {
            try await connection.send(effect)
        } catch {
            inbound.yield(.disconnected)
        }
    }
}

private extension SenderEffect {
    /// Only this effect needs the peer address, so the connection is asked only then.
    var startsMirroring: Bool {
        if case .startMirroring = self { return true }
        return false
    }

    /// Effects that become a control frame; the rest is for the UI or the mirroring pipeline.
    var isFrame: Bool {
        switch self {
        case .sendHello, .sendPairConfirm, .sendStreamStart, .sendStreamReconfigure, .sendStreamStop, .sendBye, .sendPing, .sendPong:
            return true
        default:
            return false
        }
    }
}
