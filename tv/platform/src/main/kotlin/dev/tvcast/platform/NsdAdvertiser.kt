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

/** Advertises `_tvcast._tcp` so the Mac menu bar lists this TV. */
class NsdAdvertiser(
    private val registrar: NsdRegistrar,
    private val identity: ReceiverIdentity,
    private val model: String?,
) : RegistrationCallback {
    private val mutableState = MutableStateFlow<AdvertiserState>(AdvertiserState.Idle)
    val state: StateFlow<AdvertiserState> = mutableState.asStateFlow()

    // NSD cannot cancel a pending registration, so a stop during one is honoured when it lands.
    private var stopRequested = false

    @Synchronized
    fun start(port: Int) {
        if (mutableState.value !is AdvertiserState.Idle && mutableState.value !is AdvertiserState.Failed) return
        stopRequested = false
        mutableState.value = AdvertiserState.Registering
        val registration = ServiceRegistration(identity.deviceName, SERVICE_TYPE, port, ServiceTxtRecord.of(identity, model))
        registrar.register(registration, this)
    }

    @Synchronized
    fun stop() {
        when (mutableState.value) {
            is AdvertiserState.Registered -> unregister()
            AdvertiserState.Registering -> stopRequested = true
            else -> Unit
        }
    }

    @Synchronized
    override fun onRegistered(name: String) {
        mutableState.value = AdvertiserState.Registered(name)
        if (stopRequested) unregister()
    }

    @Synchronized
    override fun onFailed(errorCode: Int) {
        mutableState.value = AdvertiserState.Failed(errorCode)
    }

    @Synchronized
    override fun onUnregistered() {
        mutableState.value = AdvertiserState.Idle
    }

    @Synchronized
    override fun onUnregistrationFailed(errorCode: Int) {
        mutableState.value = AdvertiserState.Idle
    }

    private fun unregister() {
        mutableState.value = AdvertiserState.Stopping
        registrar.unregister()
    }

    companion object {
        const val SERVICE_TYPE = "_tvcast._tcp"
    }
}
