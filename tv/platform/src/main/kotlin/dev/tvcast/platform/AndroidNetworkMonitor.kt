package dev.tvcast.platform

import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network

/**
 * Thin `ConnectivityManager` binding: the default network's addresses, as [DefaultNetworkTracker]
 * names them, go to [onNetwork] (on the connectivity thread). Every decision lives in the tracker
 * and in the receiver's lifecycle.
 */
class AndroidNetworkMonitor(
    private val manager: ConnectivityManager,
    onNetwork: (Set<String>) -> Unit,
) {
    private val tracker = DefaultNetworkTracker<Network>(onNetwork)

    private val callback = object : ConnectivityManager.NetworkCallback() {
        // Also called right after registering, and whenever the default network's addresses change.
        override fun onLinkPropertiesChanged(network: Network, linkProperties: LinkProperties) =
            tracker.onLinkProperties(network, linkProperties.linkAddresses.map { it.address })

        override fun onLost(network: Network) = tracker.onLost(network)
    }

    fun start() = manager.registerDefaultNetworkCallback(callback)

    fun stop() = manager.unregisterNetworkCallback(callback)
}
