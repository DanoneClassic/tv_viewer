package dev.tvcast.transport

import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds

/** docs/protocol.md §2.3 timing is checked on ticks, so a tick may lag an event by at most this. */
private val MAX_INTERVAL = 250.milliseconds

private val DEFAULT_INTERVAL = 100.milliseconds

/**
 * The periodic [dev.tvcast.domain.SessionEvent.Tick] source. The session only notices a
 * timeout or a due PING on a tick, so a slow tick would stretch the 3 s heartbeat and the
 * 1 s PING; [MAX_INTERVAL] bounds that error to 250 ms.
 */
/** Open so tests can drive the ticks by hand and order them against other inputs. */
open class SessionTicker(val interval: Duration = DEFAULT_INTERVAL) {
    init {
        require(interval > Duration.ZERO && interval <= MAX_INTERVAL) {
            "tick interval must be in (0, $MAX_INTERVAL], was $interval"
        }
    }

    open fun ticks(): Flow<Unit> = flow {
        while (true) {
            delay(interval)
            emit(Unit)
        }
    }
}
