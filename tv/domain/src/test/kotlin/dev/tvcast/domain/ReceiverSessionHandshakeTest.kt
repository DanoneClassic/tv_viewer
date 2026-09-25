package dev.tvcast.domain

import dev.tvcast.domain.support.SessionHarness
import dev.tvcast.domain.support.SessionHarness.Companion.IDENTITY
import dev.tvcast.domain.support.SessionHarness.Companion.KNOWN_SENDER
import dev.tvcast.domain.support.SessionHarness.Companion.KNOWN_TOKEN
import dev.tvcast.domain.support.SessionHarness.Companion.NEW_SENDER
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource

class ReceiverSessionHandshakeTest {

    private val tv = SessionHarness(pinDraw = 420).toHandshaking(at = 0)

    @ParameterizedTest(name = "sender={0} token={1}")
    @CsvSource(
        nullValues = ["null"],
        value = [
            "$KNOWN_SENDER, null",                 // paired sender that lost its token
            "$KNOWN_SENDER, wrong-token",          // token does not match the stored one
            "$KNOWN_SENDER, known-token-of-B",     // same length, differs in a middle byte
            "$NEW_SENDER,   $KNOWN_TOKEN",         // someone else's token for an unknown sender
            "$NEW_SENDER,   null",
        ],
    )
    fun `HELLO without the sender's own stored token requires pairing`(senderId: String, token: String?) {
        tv.hello(senderId, token, at = 10)

        assertThat(tv.state).isEqualTo(
            SessionState.ShowingPin(
                senderId,
                senderName = "Test Mac",
                pin = "0420",
                nonce = Nonce("AAECAwQFBgcICQoLDA0ODw=="),
                attemptsLeft = 3,
                since = 10,
            ),
        )
        assertThat(tv.effects).containsExactly(
            Effect.SendHelloAck(HelloStatus.PAIRING_REQUIRED, IDENTITY, Nonce("AAECAwQFBgcICQoLDA0ODw==")),
            Effect.ShowPin("0420", senderName = "Test Mac"),
        )
    }

    @ParameterizedTest(name = "protocolVersion {0}")
    @CsvSource("0", "2", "255")
    fun `HELLO with another protocol version is answered version_mismatch, then BYE and close`(version: Int) {
        tv.hello(KNOWN_SENDER, KNOWN_TOKEN, version = version, at = 10)

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(
            Effect.SendHelloAck(HelloStatus.VERSION_MISMATCH, IDENTITY),
            Effect.SendBye(ByeReason.VERSION_MISMATCH),
            Effect.CloseConnection,
        )
    }

    @ParameterizedTest(name = "{0}")
    @CsvSource(
        nullValues = ["null"],
        value = [
            "$KNOWN_SENDER, $KNOWN_TOKEN, 1",
            "$NEW_SENDER,   null,         1",
            "$KNOWN_SENDER, $KNOWN_TOKEN, 2",
        ],
    )
    fun `every HELLO_ACK announces who this receiver is`(senderId: String, token: String?, version: Int) {
        val other = IDENTITY.copy(deviceId = "tv-bedroom", deviceName = "Bedroom", videoCodecs = listOf("h264", "hevc"))
        val tv = SessionHarness(identity = other).toHandshaking(at = 0)

        tv.hello(senderId, token, version = version, at = 10)

        assertThat(tv.effects.filterIsInstance<Effect.SendHelloAck>().single().identity).isEqualTo(other)
    }

    @Test
    fun `the sender learns the TV's name, screen and codecs from HELLO_ACK`() {
        tv.hello(KNOWN_SENDER, KNOWN_TOKEN, at = 10)

        val announced = tv.effects.filterIsInstance<Effect.SendHelloAck>().single().identity
        assertThat(announced.deviceId).isEqualTo("tv-living-room")
        assertThat(announced.deviceName).isEqualTo("Living Room TV")
        assertThat(listOf(announced.display.width, announced.display.height, announced.display.refreshHz))
            .containsExactly(3840, 2160, 60)
        assertThat(announced.videoCodecs).containsExactly("h264")
        assertThat(announced.audioCodecs).containsExactly("pcm")
    }

    @ParameterizedTest(name = "receiver v{0}, HELLO v{1} -> {2}")
    @CsvSource("1, 1, OK", "1, 2, VERSION_MISMATCH", "2, 2, OK", "2, 1, VERSION_MISMATCH")
    fun `a HELLO is compatible only when it speaks the version the receiver announces`(
        receiverVersion: Int,
        helloVersion: Int,
        status: HelloStatus,
    ) {
        val tv = SessionHarness(identity = IDENTITY.copy(protocolVersion = receiverVersion)).toHandshaking(at = 0)

        tv.hello(KNOWN_SENDER, KNOWN_TOKEN, version = helloVersion, at = 10)

        assertThat(tv.effects.filterIsInstance<Effect.SendHelloAck>().single().status).isEqualTo(status)
    }

    @Test
    fun `the PIN screen names the Mac that asked to pair`() {
        tv.hello(NEW_SENDER, null, name = "Данила MacBook Pro", at = 10)

        assertThat(tv.effects).contains(Effect.ShowPin("0420", senderName = "Данила MacBook Pro"))
        assertThat(tv.pairingWith).isEqualTo("Данила MacBook Pro")
    }

    @Test
    fun `a wrong attempt keeps naming the same Mac on the PIN screen`() {
        tv.hello(NEW_SENDER, null, name = "Office Mac", at = 10).confirmWrongPin()

        assertThat((tv.state as SessionState.ShowingPin).senderName).isEqualTo("Office Mac")
    }

    @Test
    fun `HELLO with the sender's own stored token connects that sender`() {
        tv.hello(KNOWN_SENDER, KNOWN_TOKEN, at = 10)

        assertThat(tv.state).isEqualTo(SessionState.Connected(KNOWN_SENDER, lastFrameAt = 10, lastPingSentAt = 10))
        assertThat(tv.effects).containsExactly(Effect.SendHelloAck(HelloStatus.OK, IDENTITY))
    }

    @Test
    fun `a correct proof connects the new sender and issues a fresh pairing token`() {
        tv.helloUnknown(at = 10).confirmCorrectPin(at = 20)

        val token = "AQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=" // second random draw: bytes 1..32
        assertThat(tv.state).isEqualTo(SessionState.Connected(NEW_SENDER, lastFrameAt = 20, lastPingSentAt = 20))
        assertThat(tv.effects).containsExactly(
            Effect.HidePin,
            Effect.StoreTrust(NEW_SENDER, token),
            Effect.SendPairResult(ok = true, pairingToken = token, attemptsLeft = 3),
        )
    }

    @Test
    fun `a correct proof after one wrong attempt reports the remaining attempts`() {
        tv.helloUnknown().confirmWrongPin().confirmCorrectPin()

        assertThat(tv.effects.filterIsInstance<Effect.SendPairResult>().single().attemptsLeft).isEqualTo(2)
    }

    @Test
    fun `the third wrong proof sends the final result, hides the PIN, says BYE and closes`() {
        tv.helloUnknown().confirmWrongPin().confirmWrongPin().confirmWrongPin()

        assertThat(tv.state).isEqualTo(SessionState.Advertising)
        assertThat(tv.effects).containsExactly(
            Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = 0),
            Effect.HidePin,
            Effect.SendBye(ByeReason.PAIRING_FAILED),
            Effect.CloseConnection,
        )
    }

    @Test
    fun `a wrong proof keeps the same PIN and nonce on screen`() {
        tv.helloUnknown(at = 10)
        val before = tv.state as SessionState.ShowingPin

        tv.confirmWrongPin(at = 20)

        assertThat(tv.state).isEqualTo(before.copy(attemptsLeft = 2))
        assertThat(tv.effects).containsExactly(Effect.SendPairResult(ok = false, pairingToken = null, attemptsLeft = 2))
    }
}
