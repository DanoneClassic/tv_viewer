package dev.tvcast.platform

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test
import java.net.InetAddress

/** docs/architecture.md "Resilience (T7.3)": what the TV's default network is, as the receiver's lifecycle hears it. */
class DefaultNetworkTrackerTest {

    private val reports = mutableListOf<Set<String>>()
    private val tracker = DefaultNetworkTracker<String> { reports += it }

    @Test
    fun `the default network is reported by its LAN addresses`() {
        tracker.onLinkProperties("wifi", addresses("192.168.1.20"))

        assertThat(reports).containsExactly(setOf("192.168.1.20"))
    }

    /**
     * The Mac reaches the TV over IPv4 on the LAN. Link-local and loopback addresses say nothing
     * about which LAN the TV is on, and IPv6 privacy addresses rotate on their own, which would
     * re-advertise the service for no reason.
     */
    @Test
    fun `only routable IPv4 addresses name the network`() {
        tracker.onLinkProperties("wifi", addresses("127.0.0.1", "169.254.10.1", "fe80::1", "2001:db8::5", "10.0.0.5"))

        assertThat(reports).containsExactly(setOf("10.0.0.5"))
    }

    @Test
    fun `losing the default network reports that there is none`() {
        tracker.onLinkProperties("wifi", addresses("192.168.1.20"))

        tracker.onLost("wifi")

        assertThat(reports.last()).isEmpty()
    }

    /** Switching (Wi-Fi to Ethernet, say) can report the new default before the old one is lost. */
    @Test
    fun `losing a network that is no longer the default reports nothing`() {
        tracker.onLinkProperties("wifi", addresses("192.168.1.20"))
        tracker.onLinkProperties("ethernet", addresses("192.168.1.30"))

        tracker.onLost("wifi")

        assertThat(reports).containsExactly(setOf("192.168.1.20"), setOf("192.168.1.30"))
    }

    private fun addresses(vararg literals: String): List<InetAddress> = literals.map(InetAddress::getByName)
}
