package dev.tvcast.protocol

/**
 * The one wire protocol version this receiver speaks (docs/protocol.md): the `v` of every
 * media header (§3.1) and the `protocolVersion` of HELLO/HELLO_ACK (§2.2). The composition
 * root hands it to the domain inside its ReceiverIdentity, which decides compatibility.
 */
const val PROTOCOL_VERSION: Int = 1
