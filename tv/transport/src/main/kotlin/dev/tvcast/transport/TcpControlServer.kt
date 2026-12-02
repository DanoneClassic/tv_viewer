package dev.tvcast.transport

import dev.tvcast.domain.Effect
import dev.tvcast.domain.PairingBackoff
import dev.tvcast.domain.ReceiverNotice
import dev.tvcast.domain.ReceiverPresence
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionLog
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.StreamMetrics
import dev.tvcast.domain.TrustStore
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlMessage
import dev.tvcast.protocol.VideoMeasurements
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.selects.select
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import kotlin.concurrent.thread

/**
 * Accepts control connections (docs/protocol.md §2) and drives one [ReceiverSession] with them.
 * It only translates: socket events, decoded frames (or decode errors) and what the adapters
 * answer (a media port, an exception) become [SessionEvent]s; returned [Effect]s become frames,
 * closes and adapter calls. Every decision, including how a failure ends the session, is the
 * session's.
 *
 * Every input (accepted socket, decoded frame, end of stream, tick) is handled by one coroutine,
 * so the session sees events strictly one at a time. That loop never waits on a peer: sends only
 * queue frames on the connection (a peer that stops reading is hung up on), and readers that get
 * ahead are held back by the bounded input queue.
 */
class TcpControlServer(
    private val session: ReceiverSession,
    private val trustStore: TrustStore,
    private val media: MediaPipeline,
    private val clock: MonotonicClock = SystemMonotonicClock(),
    private val ticker: SessionTicker = SessionTicker(),
    private val io: CoroutineDispatcher = Dispatchers.IO,
    /**
     * Whether the TV app is shown when the server is built (ADR-007). A receiver with no app screen
     * of its own to bring forward (the CLI, most tests) is always shown.
     */
    presence: ReceiverPresence = ReceiverPresence.SHOWN,
    /** Brings the app forward for a sender the user chose while the app is not shown. */
    private val foreground: ForegroundLauncher = ForegroundLauncher { false },
    private val log: SessionLog = SessionLog.Silent,
) {
    private val mutableState = MutableStateFlow<SessionState>(SessionState.Advertising)

    /** The session state after the latest event and its effects, for the UI (PIN, streaming, idle). */
    val state: StateFlow<SessionState> = mutableState.asStateFlow()

    private val mutableMetrics = MutableStateFlow<StreamMetrics?>(null)

    /**
     * The debug HUD's numbers for the latest report period (docs/protocol.md §4.10), refreshed with
     * every RECEIVER_REPORT and null whenever no stream is running.
     */
    val metrics: StateFlow<StreamMetrics?> = mutableMetrics.asStateFlow()

    private val mutableNotices = MutableSharedFlow<ReceiverNotice>(extraBufferCapacity = NOTICE_CAPACITY, onBufferOverflow = BufferOverflow.DROP_OLDEST)

    /**
     * Why sessions ended badly (pairing refused, busy, version mismatch, connection lost), for the
     * error screens. Not replayed: a screen that appears later must not show an old error. Each is
     * emitted after [state] has been updated, so a screen sees the state it belongs to.
     */
    val notices: SharedFlow<ReceiverNotice> = mutableNotices.asSharedFlow()

    /**
     * The receiver-wide pairing back-off (docs/protocol.md §2.4): it outlives every session, so it is
     * kept here rather than in the per-session state. Same thread rule as [current].
     */
    private var backoff = PairingBackoff()

    /** Whether the TV app is shown (ADR-007), receiver-wide like [backoff]. Same thread rule as [current]. */
    private var presence = presence

    /**
     * The sockets, threads and queues of one period of serving, from [start] to [close]. The app
     * closes the server when it leaves the foreground and starts it again when it is back
     * (docs/architecture.md "Resilience (T7.3)"), so each start after a close gets a fresh one,
     * while what is receiver-wide ([backoff], the state and the flows the screen observes) stays.
     */
    @Volatile
    private var run = Run()

    /** The sender whose session is active; only the input loop (or close(), after joining it) touches it. */
    private var current: ControlChannel? = null

    /** A sender the session parked while [current] was active; same thread rule as [current]. */
    private var parked: ControlChannel? = null

    /**
     * What the [parked] sender's reader has delivered so far: its first frame, or its end when it
     * hung up before sending one (docs/protocol.md §2.3 T8.8). Its reader then waits on
     * [parkedGate] before it delivers anything else. Same thread rule as [current].
     */
    private var parkedFirst: Input? = null
    private var parkedGate: CompletableDeferred<Unit>? = null

    /** The admitted sender's first frame, to be handled once the event that admitted it has settled. */
    private var replay: Input? = null

    /** How an accepted socket becomes a channel; replaceable so tests can make setup fail. */
    @Volatile
    internal var connectionFactory: (Socket) -> ControlChannel = { ControlConnection(it, io) }

    /**
     * Starts listening on [port] (0 = ephemeral) and returns the bound port; again after a [close], too.
     *
     * [start] and [close] need a single caller, alternating (the app's lifecycle driver is one): a
     * second start without a close in between would start a second period over the first, whose
     * sockets and threads nothing would close any more.
     */
    fun start(port: Int = 0, address: InetAddress? = null): Int {
        if (run.closed) run = Run()
        val serving = run
        val socket = ServerSocket(port, BACKLOG, address)
        serving.listener = socket
        // accept() blocks its thread until the server closes, so it gets its own thread.
        serving.acceptor = thread(name = "tvcast-control-accept", isDaemon = true) { acceptLoop(serving, socket) }
        serving.loop = serving.scope.launch { runLoop(serving) }
        serving.scope.launch { ticker.ticks().collect { serving.ticks.trySend(Unit) } }
        return socket.localPort
    }

    /**
     * Stops listening and ends the active session through [ReceiverSession] (so e.g. a running
     * stream is stopped, the sender has been told BYE user and the state is back to advertising
     * when this returns).
     *
     * The session is ended by the input loop itself, as its last input, while the connection is
     * still read and written as usual: that is what lets the goodbye reach the sender. The loop is
     * joined before anything else is torn down, which makes this thread the only one touching the
     * session afterwards. A thread blocked in accept() keeps the listening socket alive until it
     * wakes up, so close() also waits for the accept loop: when it returns, the port can be bound
     * again. The input channel is cancelled before that, so a sender that slips through in that
     * window finds no one to hand it to and is hung up on at once; senders still queued are hung up on too.
     *
     * Blocks the calling thread until all of that is done (usually milliseconds, at most one
     * effect's worth of adapter work), so the app must not call it on the Android main thread.
     */
    fun close() {
        val serving = run
        serving.endLoop()
        serving.tearDown()
        endSession()
    }

    /**
     * The TV app is now [presence] (ADR-007): hidden ends an active session with BYE user, shown
     * answers a sender waiting for the app. Same single caller as [start] and [close] (the app's
     * lifecycle driver), and it never blocks: while serving, the change is queued for the input loop;
     * otherwise it is applied at once, so the next [start] serves with it.
     */
    fun setPresence(presence: ReceiverPresence) {
        val event = if (presence == ReceiverPresence.SHOWN) SessionEvent.ReceiverShown else SessionEvent.ReceiverHidden
        val serving = run
        if (serving.loop != null && !serving.closed) serving.presences.trySend(event) else apply(event)
    }

    /**
     * The video path wants a keyframe (docs/protocol.md §4.3). Callable from any thread and never
     * blocks (it runs on the UDP receive thread): the request is queued for the input loop, which
     * is the only writer of the control channel, and is dropped if the queue is full or the server closed.
     */
    fun requestKeyframe() {
        run.inputs.trySend(Input.KeyframeRequested)
    }

    /**
     * Whatever the loop's own stop left behind (or all of it, for a server that never started):
     * the session's effects have closed what it knew about, so this only hangs up on leftovers.
     */
    private fun endSession() {
        current?.abort()
        current = null
        apply(SessionEvent.ReceiverStopped)
    }

    private suspend fun runLoop(serving: Run) {
        var running = true
        while (running) {
            select {
                serving.stops.onReceive {
                    // Presence changes told before the stop still count: the next start serves with them.
                    drainPresences(serving)
                    apply(SessionEvent.ReceiverStopped)
                    running = false
                }
                serving.presences.onReceive { apply(it) }
                serving.ticks.onReceive { apply(SessionEvent.Tick) }
                serving.inputs.onReceive { handle(it) }
            }
        }
    }

    /** Applies every presence change still queued, in order; the stop is served first, so some may wait. */
    private fun drainPresences(serving: Run) {
        while (true) apply(serving.presences.tryReceive().getOrNull() ?: return)
    }

    private fun acceptLoop(serving: Run, listener: ServerSocket) {
        while (true) {
            val socket = try {
                listener.accept()
            } catch (e: IOException) {
                return
            }
            val channel = setUp(socket) ?: continue
            if (!serving.attach(channel)) return
        }
    }

    /**
     * A socket that breaks before it is even set up (e.g. reset right after accept) is closed and
     * forgotten; the accept thread must survive it and keep serving later senders.
     */
    private fun setUp(socket: Socket): ControlChannel? = try {
        connectionFactory(socket)
    } catch (e: IOException) {
        socket.close()
        null
    }

    /**
     * Hands a newly connected sender to the input loop, blocking the caller (the accept thread)
     * while the loop is busy. False once the server is closing; the channel's undelivered-element
     * handler has then hung up on the sender already.
     * Internal so tests can attach scripted channels and control the order of their inputs.
     */
    internal fun attach(channel: ControlChannel): Boolean = run.attach(channel)

    private fun handle(input: Input) {
        when (input) {
            is Input.Accepted -> accept(input.connection)
            is Input.Received -> received(input)
            is Input.Ended -> if (input.connection === current) ended() else if (input.connection === parked) parkedFirst = input
            Input.KeyframeRequested -> apply(SessionEvent.KeyframeRequested)
        }
    }

    /**
     * The current sender's frames go to the session. The parked sender's first frame is kept for
     * when it is let in; only whether it is a HELLO, and from whom, is told now (T8.8).
     */
    private fun received(input: Input.Received) {
        if (input.connection === current) return apply(input.result.toSessionEvent())
        if (input.connection !== parked) return
        parkedFirst = input
        val hello = (input.result as? ControlDecodeResult.Ok)?.message as? ControlMessage.Hello ?: return
        apply(SessionEvent.ParkedHelloRead(hello.deviceId))
    }

    /** Whether a sender that connects while another is active waits or is refused is the session's decision. */
    private fun accept(connection: ControlChannel) {
        if (current == null) admit(connection) else apply(SessionEvent.SecondClientConnected, connection)
    }

    private fun admit(connection: ControlChannel) {
        current = connection
        startReading(connection)
        apply(SessionEvent.ClientConnected)
    }

    /**
     * Reads [connection] for the loop. With a [gate], everything after the first frame waits for
     * it: a parked sender has only its first frame read, and TCP flow control holds back the rest.
     */
    private fun startReading(connection: ControlChannel, gate: CompletableDeferred<Unit>? = null) {
        // Only the loop calls this, so [run] is the period that loop serves.
        val serving = run
        serving.scope.launch {
            var delivered = 0
            connection.incoming().collect {
                if (delivered++ > 0) gate?.await()
                serving.inputs.send(Input.Received(connection, it))
            }
            // Its end waits too, so a parked sender has one input held at most: its first frame, or its end.
            if (delivered > 0) gate?.await()
            serving.inputs.send(Input.Ended(connection))
        }
    }

    /** The sender went away without us closing it (after our own close, [current] is already cleared). */
    private fun ended() {
        current = null
        apply(SessionEvent.Disconnected)
    }

    /**
     * Runs [event] through the session and executes the effects it returns. An adapter that
     * answers with an event (the media port, or a failure when it threw) ends that batch, and the
     * session hears the answer next, as the domain's Transition contract says. Observers see the
     * state once that chain has settled (e.g. media is open and announced when it says streaming).
     */
    private fun apply(event: SessionEvent, newcomer: ControlChannel? = null) {
        var state = mutableState.value
        var notice: ReceiverNotice? = null
        var next: SessionEvent? = event
        while (next != null) {
            SessionLogLines.stream(next)?.let(log::record)
            val transition = session.transition(state, next, clock.nowMs(), backoff, presence)
            SessionLogLines.transition(state, transition.state)?.let(log::record)
            state = transition.state
            backoff = transition.backoff
            presence = transition.presence
            transition.notice?.let { notice = it }
            next = executeUntilAnswered(transition.effects, newcomer)
        }
        if (state !is SessionState.Streaming) mutableMetrics.value = null
        mutableState.value = state
        notice?.let(mutableNotices::tryEmit)
        // A sender let in brings the frame it was parked with: it is that sender's first frame.
        replay?.let {
            replay = null
            handle(it)
        }
    }

    private fun executeUntilAnswered(effects: List<Effect>, newcomer: ControlChannel?): SessionEvent? {
        for (effect in effects) execute(effect, newcomer)?.let { return it }
        return null
    }

    private fun execute(effect: Effect, newcomer: ControlChannel?): SessionEvent? {
        val recipient = when (effect) {
            Effect.RejectSecondClient -> newcomer
            Effect.RejectParkedClient -> parked
            else -> current
        }
        effect.toWireMessage()?.let { message -> recipient?.send(message) }
        return runLocally(effect, newcomer)
    }

    /** The effects that are not (only) a frame to the sender; returns the adapter's answer, if any. */
    private fun runLocally(effect: Effect, newcomer: ControlChannel?): SessionEvent? = when (effect) {
        is Effect.StoreTrust -> answer(SessionEvent.TrustStoreFailed) {
            trustStore.put(effect.senderId, effect.pairingToken)
            null
        }
        is Effect.StartMedia -> answer(SessionEvent.MediaStartFailed) { SessionEvent.MediaStarted(media.start(effect.config)) }
        Effect.StopMedia -> answer(SessionEvent.MediaStopFailed) {
            media.stop()
            null
        }
        Effect.SendReceiverReport -> {
            sendReport()
            null
        }
        Effect.CloseConnection -> {
            dropCurrent()
            null
        }
        Effect.BringToForeground -> answer(SessionEvent.ForegroundUnavailable) { broughtForward() }
        else -> runOnSenders(effect, newcomer)
    }

    /** What becomes of a sender that connected beside the active one (docs/protocol.md §2.3 reconnect grace). */
    private fun runOnSenders(effect: Effect, newcomer: ControlChannel?): SessionEvent? = when (effect) {
        Effect.ParkSecondClient -> {
            newcomer?.let(::park)
            null
        }
        Effect.RejectSecondClient -> {
            newcomer?.close()
            null
        }
        Effect.RejectParkedClient -> {
            parked?.close()
            forgetParked()
            null
        }
        Effect.DropParkedClient -> {
            parked?.abort()
            forgetParked()
            null
        }
        Effect.AdmitParkedClient -> parked?.let { admitParked(it) }
        else -> null
    }

    /** Null when the app was asked to come forward; the app then reports itself shown. */
    private fun broughtForward(): SessionEvent? =
        if (foreground.bringToForeground()) null else SessionEvent.ForegroundUnavailable

    /** The period's RECEIVER_REPORT to the sender, and the same numbers (with our round trip) to the HUD. */
    private fun sendReport() {
        val report = media.takeReport() ?: return
        val measurements = media.takeMeasurements() ?: NOT_MEASURED
        log.record(SessionLogLines.report(report, measurements))
        current?.send(report.toWireMessage(measurements))
        val rttMs = (mutableState.value as? SessionState.Streaming)?.rtt?.smoothedMs
        mutableMetrics.value = streamMetricsOf(report, measurements, rttMs)
    }

    /** Holds [connection], reading only its first frame (docs/protocol.md §2.3 "Same sender back"). */
    private fun park(connection: ControlChannel) {
        val gate = CompletableDeferred<Unit>()
        parked = connection
        parkedFirst = null
        parkedGate = gate
        startReading(connection, gate)
    }

    /** Lets the parked sender's reader go on: into the loop once admitted, into nothing once refused. */
    private fun forgetParked() {
        parkedGate?.complete(Unit)
        parkedGate = null
        parked = null
        parkedFirst = null
    }

    private fun admitParked(connection: ControlChannel): SessionEvent {
        replay = parkedFirst
        current = connection
        forgetParked()
        return SessionEvent.ParkedClientAdmitted
    }

    /** A throwing adapter must end the session, never the input loop: its exception becomes [failure]. */
    private fun answer(failure: SessionEvent, call: () -> SessionEvent?): SessionEvent? = try {
        call()
    } catch (e: Exception) {
        // The session only learns "an adapter failed"; the cause is kept for adb logcat.
        log.warn("adapter failed: $failure: $e")
        failure
    }

    private fun dropCurrent() {
        current?.close()
        current = null
    }

    /** One period of serving; see [run]. Its channels are closed for good by [close]. */
    private inner class Run {
        val scope = CoroutineScope(SupervisorJob() + io)

        /**
         * Bounded: a reader that gets ahead of the loop suspends, stops reading its socket, and TCP
         * flow control holds its peer back. Connections still queued when the server closes are hung up on.
         */
        val inputs = Channel<Input>(INPUT_CAPACITY) { if (it is Input.Accepted) it.connection.abort() }

        /** Conflated and served before [inputs], so timeouts fire on time however busy the peers are. */
        val ticks = Channel<Unit>(Channel.CONFLATED)

        /** [close]'s request to end the session; served before anything else, and the loop's last input. */
        val stops = Channel<Unit>(Channel.CONFLATED)

        /**
         * [setPresence]'s changes, every one in order (they are rare): shown, hidden and shown again
         * must end a session. Those still queued when [close] stops the loop are applied before the
         * stop, so none is lost for the next start.
         */
        val presences = Channel<SessionEvent>(Channel.UNLIMITED)

        @Volatile
        var closed = false

        @Volatile
        var listener: ServerSocket? = null

        @Volatile
        var acceptor: Thread? = null

        @Volatile
        var loop: Job? = null

        /** Has the loop end the session as its last input, and waits for it; [start] then needs a new period. */
        fun endLoop() {
            closed = true
            stops.trySend(Unit)
            runBlocking { loop?.join() }
        }

        /** Once the loop is done: stops the readers, hangs up on queued senders and frees the port. */
        fun tearDown() {
            scope.cancel()
            inputs.cancel()
            listener?.close()
            acceptor?.join()
        }

        fun attach(channel: ControlChannel): Boolean = try {
            runBlocking { inputs.send(Input.Accepted(channel)) }
            true
        } catch (e: IllegalStateException) {
            // Cancelled channel (CancellationException is an IllegalStateException too).
            false
        }
    }

    private sealed interface Input {
        class Accepted(val connection: ControlChannel) : Input

        class Received(val connection: ControlChannel, val result: ControlDecodeResult) : Input

        class Ended(val connection: ControlChannel) : Input

        data object KeyframeRequested : Input
    }

    companion object {
        private const val BACKLOG = 4

        /** A media side that cannot measure reports zeros (docs/protocol.md §4.8: "not measured"). */
        private val NOT_MEASURED = VideoMeasurements(jitterMs = 0, decodeMs = 0, renderedFrames = 0, bytes = 0, windowMs = 0)

        /** A few reads' worth of decoded frames; more only means a peer is flooding. */
        private const val INPUT_CAPACITY = 64

        /** Errors are rare; a screen that lags behind by a few only needs the latest. */
        private const val NOTICE_CAPACITY = 4
    }
}
