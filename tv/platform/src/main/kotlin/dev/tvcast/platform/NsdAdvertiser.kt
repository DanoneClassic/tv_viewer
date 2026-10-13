package dev.tvcast.platform

import dev.tvcast.domain.ReceiverIdentity
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** What the OS is asked to publish (docs/protocol.md §1). */
data class ServiceRegistration(
    val name: String,
    val type: String,
    val port: Int,
    val txt: Map<String, String>,
)

/** Results of a registration, as the OS reports them (on any thread). */
interface RegistrationCallback {
    /** [name] is what the network finally assigned; NSD renames on conflicts. */
    fun onRegistered(name: String)

    fun onFailed(errorCode: Int)

    fun onUnregistered()

    fun onUnregistrationFailed(errorCode: Int)
}

/** Seam over `NsdManager`, so the advertiser's decisions run on the plain JVM. */
interface NsdRegistrar {
    fun register(registration: ServiceRegistration, callback: RegistrationCallback)

    fun unregister()
}

sealed interface AdvertiserState {
    data object Idle : AdvertiserState

    data object Registering : AdvertiserState

    data class Registered(val name: String) : AdvertiserState

    data class Failed(val errorCode: Int) : AdvertiserState

    data object Stopping : AdvertiserState
}

/**
 * Advertises `_tvcast._tcp` so the Mac menu bar lists this TV.
 *
 * NSD answers every request later, on its own thread, and cannot cancel one in flight, so the
 * advertiser keeps what is wanted ([start]: this port; [stop]: nothing; [refresh]: the same again,
 * freshly published) apart from what NSD is doing, and each time NSD settles it takes the next
 * step towards what is wanted. However fast the app stops, starts and refreshes, NSD sees one
 * request at a time and ends up with what was asked last.
 */
class NsdAdvertiser(
    private val registrar: NsdRegistrar,
    private val identity: ReceiverIdentity,
    private val model: String?,
) : RegistrationCallback {
    private val mutableState = MutableStateFlow<AdvertiserState>(AdvertiserState.Idle)
    val state: StateFlow<AdvertiserState> = mutableState.asStateFlow()

    /** The control port to publish, or null when nothing should be. */
    private var wantedPort: Int? = null

    /** The port of the registration that is pending or in place. */
    private var publishedPort: Int? = null

    /** The registration in place must be replaced by a fresh one (the network changed). */
    private var refreshWanted = false

    @Synchronized
    fun start(port: Int) {
        wantedPort = port
        if (mutableState.value is AdvertiserState.Failed) mutableState.value = AdvertiserState.Idle
        settle()
    }

    @Synchronized
    fun stop() {
        wantedPort = null
        refreshWanted = false
        settle()
    }

    /**
     * Publishes the service again (docs/architecture.md "Resilience (T7.3)": after a network change,
     * so it is announced on the new address). Does nothing unless the advertiser is started.
     */
    @Synchronized
    fun refresh() {
        if (wantedPort == null) return
        refreshWanted = true
        if (mutableState.value is AdvertiserState.Failed) mutableState.value = AdvertiserState.Idle
        settle()
    }

    @Synchronized
    override fun onRegistered(name: String) {
        mutableState.value = AdvertiserState.Registered(name)
        settle()
    }

    /** Not retried on its own: a registration NSD refused is tried again on the next start or refresh. */
    @Synchronized
    override fun onFailed(errorCode: Int) {
        publishedPort = null
        mutableState.value = AdvertiserState.Failed(errorCode)
    }

    @Synchronized
    override fun onUnregistered() = unregistered()

    /**
     * Treated as gone, so a start or refresh still wanted registers again. If NSD in fact kept the
     * old registration, the new one is renamed on the conflict (e.g. "Living Room TV (2)", shown in
     * [state]) rather than leaving the TV unadvertised; the Mac finds it either way.
     */
    @Synchronized
    override fun onUnregistrationFailed(errorCode: Int) = unregistered()

    private fun unregistered() {
        publishedPort = null
        mutableState.value = AdvertiserState.Idle
        settle()
    }

    /** One step towards what is wanted, unless NSD is still busy with the previous one. */
    private fun settle() {
        when (mutableState.value) {
            AdvertiserState.Idle -> wantedPort?.let(::register)
            is AdvertiserState.Registered -> if (refreshWanted || wantedPort != publishedPort) unregister()
            else -> Unit
        }
    }

    private fun register(port: Int) {
        refreshWanted = false
        publishedPort = port
        mutableState.value = AdvertiserState.Registering
        registrar.register(ServiceRegistration(identity.deviceName, SERVICE_TYPE, port, ServiceTxtRecord.of(identity, model)), this)
    }

    private fun unregister() {
        mutableState.value = AdvertiserState.Stopping
        registrar.unregister()
    }

    companion object {
        const val SERVICE_TYPE = "_tvcast._tcp"
    }
}
