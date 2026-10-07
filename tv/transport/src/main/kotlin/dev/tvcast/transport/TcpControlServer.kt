package dev.tvcast.transport

import dev.tvcast.domain.Effect
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.TrustStore
import dev.tvcast.protocol.ControlDecodeResult
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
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
     * How long a sender that connects while another one is active waits before it is refused as
     * busy (see [accept]). Measured on [clock] and checked on ticks.
     */
    private val newcomerGraceMs: Long = DEFAULT_NEWCOMER_GRACE_MS,
) {
    private val mutableState = MutableStateFlow<SessionState>(SessionState.Advertising)

    /** The session state after the latest event and its effects, for the UI (PIN, streaming, idle). */
    val state: StateFlow<SessionState> = mutableState.asStateFlow()

    private val scope = CoroutineScope(SupervisorJob() + io)

    /**
     * Bounded: a reader that gets ahead of the loop suspends, stops reading its socket, and TCP
     * flow control holds its peer back. Connections still queued when the server closes are hung up on.
     */
    private val inputs = Channel<Input>(INPUT_CAPACITY) { if (it is Input.Accepted) it.connection.abort() }

    /** Conflated and served before [inputs], so timeouts fire on time however busy the peers are. */
    private val ticks = Channel<Unit>(Channel.CONFLATED)

    /** The sender whose session is active; only the input loop (or close(), after joining it) touches it. */
    private var current: ControlChannel? = null

    /** A sender that connected while [current] was active, and when; same thread rule as [current]. */
    private var waiting: Newcomer? = null

    @Volatile
    private var listener: ServerSocket? = null

    @Volatile
    private var acceptor: Thread? = null

    @Volatile
    private var loop: Job? = null

    /** How an accepted socket becomes a channel; replaceable so tests can make setup fail. */
    @Volatile
    internal var connectionFactory: (Socket) -> ControlChannel = { ControlConnection(it, io) }

    /** Starts listening on [port] (0 = ephemeral) and returns the bound port. */
    fun start(port: Int = 0, address: InetAddress? = null): Int {
        val socket = ServerSocket(port, BACKLOG, address)
        listener = socket
        // accept() blocks its thread for the server's whole life, so it gets its own thread.
        acceptor = thread(name = "tvcast-control-accept", isDaemon = true) { acceptLoop(socket) }
        loop = scope.launch { runLoop() }
        scope.launch { ticker.ticks().collect { ticks.trySend(Unit) } }
        return socket.localPort
    }

    /**
     * Stops listening and ends the active session through [ReceiverSession] (so e.g. a running
     * stream is stopped and the state is back to advertising when this returns).
     *
     * The input loop is stopped and joined first, which makes this thread the only one touching
     * the session. A thread blocked in accept() keeps the listening socket alive until it wakes
     * up, so close() also waits for the accept loop: when it returns, the port can be bound again.
     * The input channel is cancelled before that, so a sender that slips through in that window
     * finds no one to hand it to and is hung up on at once; senders still queued are hung up on too.
     *
     * Blocks the calling thread until all of that is done (usually milliseconds, at most one
     * effect's worth of adapter work), so the app must not call it on the Android main thread.
     */
    fun close() {
        scope.cancel()
        runBlocking { loop?.join() }
        inputs.cancel()
        listener?.close()
        acceptor?.join()
        endSession()
    }

    private fun endSession() {
        waiting?.connection?.abort()
        waiting = null
        val connection = current ?: return
        current = null
        connection.abort()
        apply(SessionEvent.Disconnected)
    }

    /** After every input, a waiting sender takes the place the previous one has just left. */
    private suspend fun runLoop() {
        while (true) {
            select {
                ticks.onReceive { tick() }
                inputs.onReceive { handle(it) }
            }
            admitWaiting()
        }
    }

    private fun tick() {
        apply(SessionEvent.Tick)
        val newcomer = waiting ?: return
        // A tick that timed the active sender out has freed the place: admitWaiting() takes over.
        if (current == null || clock.nowMs() - newcomer.since < newcomerGraceMs) return
        waiting = null
        refuse(newcomer.connection)
    }

    private fun admitWaiting() {
        if (current != null) return
        val newcomer = waiting ?: return
        waiting = null
        admit(newcomer.connection)
    }

    private fun acceptLoop(listener: ServerSocket) {
        while (true) {
            val socket = try {
                listener.accept()
            } catch (e: IOException) {
                return
            }
            val channel = setUp(socket) ?: continue
            if (!attach(channel)) return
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
    internal fun attach(channel: ControlChannel): Boolean = try {
        runBlocking { inputs.send(Input.Accepted(channel)) }
        true
    } catch (e: IllegalStateException) {
        // Cancelled channel (CancellationException is an IllegalStateException too).
        false
    }

    private fun handle(input: Input) {
        when (input) {
            is Input.Accepted -> accept(input.connection)
            is Input.Received -> if (input.connection === current) apply(input.result.toSessionEvent())
            is Input.Ended -> if (input.connection === current) ended()
        }
    }

    /**
     * One session at a time, but a sender that connects while another is active is not refused
     * at once: a Mac that stops and reconnects sends its BYE (or FIN) first, yet the new
     * connection is accepted on another thread and can reach this loop before that goodbye has
     * been read. So the newcomer waits [newcomerGraceMs] for the active sender to leave; only
     * one waits, any further sender is refused straight away.
     */
    private fun accept(connection: ControlChannel) {
        when {
            current == null -> admit(connection)
            waiting == null -> waiting = Newcomer(connection, clock.nowMs())
            else -> refuse(connection)
        }
    }

    private fun admit(connection: ControlChannel) {
        current = connection
        scope.launch {
            connection.incoming().collect { inputs.send(Input.Received(connection, it)) }
            inputs.send(Input.Ended(connection))
        }
        apply(SessionEvent.ClientConnected)
    }

    /**
     * One session at a time: the session decides what the extra sender is told (BYE busy);
     * its connection is closed either way and never read from.
     */
    private fun refuse(newcomer: ControlChannel) {
        apply(SessionEvent.SecondClientConnected, newcomer)
        newcomer.close()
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
        var next: SessionEvent? = event
        while (next != null) {
            val transition = session.transition(state, next, clock.nowMs())
            state = transition.state
            next = executeUntilAnswered(transition.effects, newcomer)
        }
        mutableState.value = state
    }

    private fun executeUntilAnswered(effects: List<Effect>, newcomer: ControlChannel?): SessionEvent? {
        for (effect in effects) execute(effect, newcomer)?.let { return it }
        return null
    }

    private fun execute(effect: Effect, newcomer: ControlChannel?): SessionEvent? {
        val recipient = if (effect == Effect.RejectSecondClient) newcomer else current
        effect.toWireMessage()?.let { message -> recipient?.send(message) }
        return runLocally(effect)
    }

    /** The effects that are not (only) a frame to the sender; returns the adapter's answer, if any. */
    private fun runLocally(effect: Effect): SessionEvent? = when (effect) {
        is Effect.StoreTrust -> answer(SessionEvent.TrustStoreFailed) {
            trustStore.put(effect.senderId, effect.pairingToken)
            null
        }
        is Effect.StartMedia -> answer(SessionEvent.MediaStartFailed) { SessionEvent.MediaStarted(media.start(effect.config)) }
        Effect.StopMedia -> answer(SessionEvent.MediaStopFailed) {
            media.stop()
            null
        }
        Effect.CloseConnection -> {
            dropCurrent()
            null
        }
        else -> null
    }

    /** A throwing adapter must end the session, never the input loop: its exception becomes [failure]. */
    private fun answer(failure: SessionEvent, call: () -> SessionEvent?): SessionEvent? = try {
        call()
    } catch (e: Exception) {
        failure
    }

    private fun dropCurrent() {
        current?.close()
        current = null
    }

    private sealed interface Input {
        class Accepted(val connection: ControlChannel) : Input

        class Received(val connection: ControlChannel, val result: ControlDecodeResult) : Input

        class Ended(val connection: ControlChannel) : Input
    }

    private class Newcomer(val connection: ControlChannel, val since: Long)

    companion object {
        /**
         * Far longer than reading a goodbye already in the socket takes, even on a busy TV, and
         * short enough that a sender that really is second hears BYE busy without a noticeable wait.
         */
        const val DEFAULT_NEWCOMER_GRACE_MS = 500L

        private const val BACKLOG = 4

        /** A few reads' worth of decoded frames; more only means a peer is flooding. */
        private const val INPUT_CAPACITY = 64
    }
}
