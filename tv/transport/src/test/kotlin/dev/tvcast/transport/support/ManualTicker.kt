package dev.tvcast.transport.support

import dev.tvcast.transport.SessionTicker
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

/** Ticks only when the test calls [tick], which returns once the server has taken the tick. */
class ManualTicker : SessionTicker() {
    private val requests = Channel<Unit>()
    private val taken = Channel<Unit>()

    override fun ticks(): Flow<Unit> = flow {
        for (request in requests) {
            emit(request)
            taken.send(Unit)
        }
    }

    fun tick() = runBlocking {
        withTimeout(ServerFixture.SAFETY_MS) {
            requests.send(Unit)
            taken.receive()
        }
    }
}
