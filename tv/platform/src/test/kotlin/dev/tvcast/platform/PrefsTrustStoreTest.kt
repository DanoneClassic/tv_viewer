package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class PrefsTrustStoreTest {
    private val prefs = FakeKeyValueStore()
    private val store = PrefsTrustStore(prefs)

    @Test
    fun `unknown sender has no token`() {
        assertThat(store.get("mac-1")).isNull()
    }

    @Test
    fun `stored token is returned for that sender only`() {
        store.put("mac-1", "token-a")
        store.put("mac-2", "token-b")

        assertThat(store.get("mac-1")).isEqualTo("token-a")
        assertThat(store.get("mac-2")).isEqualTo("token-b")
        assertThat(store.get("mac-3")).isNull()
    }

    @Test
    fun `pairing again replaces the token`() {
        store.put("mac-1", "old")
        store.put("mac-1", "new")

        assertThat(store.get("mac-1")).isEqualTo("new")
    }

    @Test
    fun `tokens survive a new store over the same preferences`() {
        store.put("mac-1", "token-a")

        assertThat(PrefsTrustStore(prefs).get("mac-1")).isEqualTo("token-a")
    }

    @Test
    fun `a sender id never collides with another key in the same preferences`() {
        prefs.putString("device_id", "tv-self")

        assertThat(store.get("device_id")).isNull()
    }
}

class FakeKeyValueStore : KeyValueStore {
    private val values = mutableMapOf<String, String>()

    override fun getString(key: String): String? = values[key]

    override fun putString(key: String, value: String) {
        values[key] = value
    }
}
