package dev.tvcast.domain.support

import dev.tvcast.domain.HmacSha256
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Test-only [HmacSha256] backed by javax.crypto. The domain layer may not import
 * javax.crypto (tools/archlint/layers.toml), so the production adapter will live in
 * :transport or :platform; this one lets the golden vectors run against the domain.
 */
class JcaHmacSha256 : HmacSha256 {
    override fun mac(key: ByteArray, data: ByteArray): ByteArray =
        Mac.getInstance("HmacSHA256").run {
            init(SecretKeySpec(key, "HmacSHA256"))
            doFinal(data)
        }
}
