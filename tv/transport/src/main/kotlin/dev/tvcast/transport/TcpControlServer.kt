package dev.tvcast.transport

import dev.tvcast.domain.ByeReason
import dev.tvcast.domain.Effect
import dev.tvcast.domain.ReceiverSession
import dev.tvcast.domain.SessionEvent
import dev.tvcast.domain.SessionState
import dev.tvcast.domain.TrustStore
import dev.tvcast.protocol.ControlDecodeResult
import dev.tvcast.protocol.ControlMessage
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
 * It only translates: socket events and frames become [SessionEvent]s, returned [Effect]s become
 * frames, closes and adapter calls.
 *
 * Every input (accepted socket, decoded frame, end of stream, tick) is handled by one coroutine,
 * so the session sees events strictly one at a time. That loop never waits on a peer: sends only
 * queue frames on the connection (a peer that stops reading is hung up on), and readers that get
 * ahead are held back by the bounded input queue.
 */
class TcpControlServer(
    private val session: ReceiverSession,
    private val profile: ReceiverProfile,
    private val trustStore: TrustStore,
    private val media: MediaPipeline,
    private val clock: MonotonicClock = SystemMonotonicClock(),
    private val ticker: SessionTicker = SessionTicker(),
    private val io: CoroutineDispatcher = Dispatchers.IO,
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
        val connection = current ?: return
        current = null
        connection.abort()
        apply(SessionEvent.Disconnected)
    }

    private suspend fun runLoop() {
        while (true) {
            select {
                ticks.onReceive { apply(SessionEvent.Tick) }
                inputs.onReceive { handle(it) }
            }
        }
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
            is Input.Received -> if (input.connection === current) received(input.result)
            is Input.Ended -> if (input.connection === current) ended()
        }
    }

    private fun accept(connection: ControlChannel) {
        if (current != null) return refuse(connection)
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

    private fun received(result: ControlDecodeResult) {
        when (result) {
            is ControlDecodeResult.Ok -> apply(result.message.toSessionEvent())
            is ControlDecodeResult.Error -> protocolError()
        }
    }

    /**
     * Ends the session with BYE protocol_error: docs/protocol.md §2.1 for a malformed frame, and
     * the closest existing reason when one of our own adapters failed (the protocol has no
     * "internal error"). The session has no event for either, so after closing it hears what it
     * is: the sender is gone.
     */
    private fun protocolError() {
        execute(Effect.SendBye(ByeReason.PROTOCOL_ERROR), newcomer = null)
        execute(Effect.CloseConnection, newcomer = null)
        apply(SessionEvent.Disconnected)
    }

    /**
     * Observers see the new state only once its effects ran (e.g. media is open when it says
     * streaming). If an adapter throws, the remaining effects are skipped and the session is ended.
     */
    private fun apply(event: SessionEvent, newcomer: ControlChannel? = null) {
        val transition = session.transition(mutableState.value, event, clock.nowMs())
        val completed = executeAll(transition.effects, newcomer)
        mutableState.value = transition.state
        if (!completed) protocolError()
    }

    /** Stops at the first effect whose adapter failed; the rest belong to a session that is ending. */
    private fun executeAll(effects: List<Effect>, newcomer: ControlChannel?): Boolean {
        for (effect in effects) if (!execute(effect, newcomer)) return false
        return true
    }

    /** False if an adapter failed; that must end the session, never the input loop. */
    private fun execute(effect: Effect, newcomer: ControlChannel?): Boolean {
        val recipient = if (effect == Effect.RejectSecondClient) newcomer else current
        effect.toWireMessage(profile)?.let { message -> recipient?.send(message) }
        return try {
            runLocally(effect)
            true
        } catch (e: Exception) {
            false
        }
    }

    /** The effects that are not (only) a frame to the sender. */
    private fun runLocally(effect: Effect) {
        when (effect) {
            is Effect.StoreTrust -> trustStore.put(effect.senderId, effect.pairingToken)
            is Effect.StartMedia -> sendToCurrent(ControlMessage.StreamStarted(mediaPort = media.start(effect.config)))
            Effect.StopMedia -> media.stop()
            Effect.CloseConnection -> dropCurrent()
            else -> Unit
        }
    }

    private fun sendToCurrent(message: ControlMessage) {
        current?.send(message)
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

    private companion object {
        const val BACKLOG = 4

        /** A few reads' worth of decoded frames; more only means a peer is flooding. */
        const val INPUT_CAPACITY = 64
    }
}
