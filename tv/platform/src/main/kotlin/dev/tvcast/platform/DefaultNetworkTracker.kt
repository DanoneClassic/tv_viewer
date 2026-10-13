package dev.tvcast.platform

import java.net.Inet4Address
import java.net.InetAddress

/**
 * Turns default-network callbacks (network [N]: Android's `Network`, or anything comparable in
 * tests) into reports of the network's LAN addresses, for the receiver's lifecycle
 * (docs/architecture.md "Resilience (T7.3)"); an empty report means no usable network.
 *
 * Only routable IPv4 addresses name the network: the Mac reaches the TV over IPv4 on the LAN, and
 * IPv6 privacy addresses rotate on their own, which would re-advertise for no reason. A loss is
 * reported only for the current default: when the default switches, the new one can be reported
 * before the old one is lost.
 */
class DefaultNetworkTracker<N>(private val report: (Set<String>) -> Unit) {
    private var current: N? = null

    @Synchronized
    fun onLinkProperties(network: N, addresses: List<InetAddress>) {
        current = network
        report(addresses.filter(::namesTheLan).mapNotNull(InetAddress::getHostAddress).toSet())
    }

    @Synchronized
    fun onLost(network: N) {
        if (network != current) return
        current = null
        report(emptySet())
    }

    private fun namesTheLan(address: InetAddress): Boolean =
        address is Inet4Address && !address.isLoopbackAddress && !address.isLinkLocalAddress
}
