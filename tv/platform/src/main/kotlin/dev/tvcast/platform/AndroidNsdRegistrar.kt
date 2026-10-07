package dev.tvcast.platform

import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo

/** Thin `NsdManager` binding for [NsdRegistrar]; every decision lives in [NsdAdvertiser]. */
class AndroidNsdRegistrar(private val manager: NsdManager) : NsdRegistrar {
    private var listener: NsdManager.RegistrationListener? = null

    override fun register(registration: ServiceRegistration, callback: RegistrationCallback) {
        val info = NsdServiceInfo().apply {
            serviceName = registration.name
            serviceType = registration.type
            port = registration.port
            registration.txt.forEach { (key, value) -> setAttribute(key, value) }
        }
        val registrationListener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(info: NsdServiceInfo) = callback.onRegistered(info.serviceName)

            override fun onRegistrationFailed(info: NsdServiceInfo, errorCode: Int) = callback.onFailed(errorCode)

            override fun onServiceUnregistered(info: NsdServiceInfo) = callback.onUnregistered()

            override fun onUnregistrationFailed(info: NsdServiceInfo, errorCode: Int) =
                callback.onUnregistrationFailed(errorCode)
        }
        listener = registrationListener
        manager.registerService(info, NsdManager.PROTOCOL_DNS_SD, registrationListener)
    }

    override fun unregister() {
        listener?.let(manager::unregisterService)
    }
}
