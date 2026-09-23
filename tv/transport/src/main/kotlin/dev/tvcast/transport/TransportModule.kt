package dev.tvcast.transport

import dev.tvcast.domain.DomainModule
import dev.tvcast.protocol.ProtocolModule

/**
 * Marker for the `:transport` module. Real content (TcpControlServer,
 * UdpMediaReceiver, ControlConnection — see docs/architecture.md) lands
 * starting with M3.
 */
object TransportModule {
    const val NAME: String = "transport"
    val DEPENDS_ON: List<String> = listOf(DomainModule.NAME, ProtocolModule.NAME)
}
