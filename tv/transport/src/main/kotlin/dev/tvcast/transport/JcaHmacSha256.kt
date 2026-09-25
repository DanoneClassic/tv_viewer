package dev.tvcast.transport

import dev.tvcast.domain.HmacSha256
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/** Production [HmacSha256] on the JCA provider; the domain may not import javax.crypto itself. */
class JcaHmacSha256 : HmacSha256 {
    override fun mac(key: ByteArray, data: ByteArray): ByteArray {
        val mac = Mac.getInstance(ALGORITHM)
        mac.init(SecretKeySpec(key, ALGORITHM))
        return mac.doFinal(data)
    }

    private companion object {
        const val ALGORITHM = "HmacSHA256"
    }
}
