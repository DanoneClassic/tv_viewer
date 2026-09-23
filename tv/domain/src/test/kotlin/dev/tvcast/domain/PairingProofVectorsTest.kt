package dev.tvcast.domain

import dev.tvcast.domain.support.JcaHmacSha256
import dev.tvcast.domain.support.MiniJson
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Named
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.Arguments
import org.junit.jupiter.params.provider.MethodSource
import java.io.File

/** Drives [PairingVerifier] with specs/vectors/pairing_proof.json (docs/protocol.md §2.4). */
class PairingProofVectorsTest {

    private val verifier = PairingVerifier(JcaHmacSha256())

    @ParameterizedTest(name = "{0}")
    @MethodSource("positiveCases")
    fun `receiver computes the same proof as the golden vector`(case: VectorCase) {
        assertThat(verifier.proofFor(case.pin, case.nonce, case.senderId)).isEqualTo(case.proof)
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("positiveCases")
    fun `receiver accepts the proof a sender computed with the right PIN`(case: VectorCase) {
        assertThat(verifier.verify(case.pin, case.nonce, case.senderId, case.proof)).isTrue()
    }

    @ParameterizedTest(name = "{0}")
    @MethodSource("negativeCases")
    fun `receiver rejects a proof computed with a wrong PIN`(case: VectorCase) {
        assertThat(verifier.verify(case.pin, case.nonce, case.senderId, case.proof)).isFalse()
    }

    data class VectorCase(val pin: String, val nonce: Nonce, val senderId: String, val proof: String)

    companion object {
        @JvmStatic
        fun positiveCases(): List<Arguments> = cases().filter { it.second != null }
            .map { (raw, proof) -> arguments(raw, proof!!) }

        @JvmStatic
        fun negativeCases(): List<Arguments> = cases().filter { it.second == null }
            .map { (raw, _) -> arguments(raw, raw.input["candidate_proof_b64"] as String) }

        private data class RawCase(val name: String, val input: Map<*, *>)

        private fun arguments(raw: RawCase, proof: String): Arguments = Arguments.of(
            Named.of(
                raw.name,
                VectorCase(
                    pin = raw.input["pin"] as String,
                    nonce = Nonce(raw.input["nonce_b64"] as String),
                    senderId = raw.input["sender_device_id"] as String,
                    proof = proof,
                ),
            ),
        )

        private fun cases(): List<Pair<RawCase, String?>> {
            val specs = System.getProperty("tvcast.specs") ?: error("system property tvcast.specs is not set")
            val root = MiniJson.parse(File(specs, "vectors/pairing_proof.json").readText(Charsets.UTF_8)) as Map<*, *>
            return (root["cases"] as List<*>).map { it as Map<*, *> }.map { case ->
                val expected = case["expected"] as Map<*, *>
                RawCase(case["name"] as String, case["input"] as Map<*, *>) to (expected["proof_b64"] as String?)
            }.also { check(it.isNotEmpty()) }
        }
    }
}
