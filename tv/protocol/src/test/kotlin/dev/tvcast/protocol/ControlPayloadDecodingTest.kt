package dev.tvcast.protocol

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * [ControlPayloadDecoding.payloadDecoders] is read internally, inside its
 * own file, as a plain field access (`payloadDecoders[typeCode]`), which
 * never calls the generated public getter that PIT mutates. Reading it from
 * a different file forces the real getter to run, the same fix used for
 * [ControlWireDtoTest]'s DTO getters.
 */
class ControlPayloadDecodingTest {

    @Test
    fun `payloadDecoders registers every known control message type code`() {
        val knownTypeCodes = setOf(
            ControlMessage.TYPE_HELLO,
            ControlMessage.TYPE_HELLO_ACK,
            ControlMessage.TYPE_PAIR_CONFIRM,
            ControlMessage.TYPE_PAIR_RESULT,
            ControlMessage.TYPE_STREAM_START,
            ControlMessage.TYPE_STREAM_STARTED,
            ControlMessage.TYPE_STREAM_STOP,
            ControlMessage.TYPE_KEYFRAME_REQUEST,
            ControlMessage.TYPE_RECEIVER_REPORT,
            ControlMessage.TYPE_STREAM_RECONFIGURE,
            ControlMessage.TYPE_PING,
            ControlMessage.TYPE_PONG,
            ControlMessage.TYPE_BYE,
        )

        assertThat(ControlPayloadDecoding.payloadDecoders.keys).isEqualTo(knownTypeCodes)
    }
}
