package dev.tvcast.platform

import dev.tvcast.domain.DisplayMode
import dev.tvcast.domain.ReceiverIdentity
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class NsdAdvertiserTest {
    private val identity = ReceiverIdentity(
        protocolVersion = 1,
        deviceId = "8c7e0000-0000-4000-8000-000000000001",
        deviceName = "Living Room TV",
        display = DisplayMode(1920, 1080, 60),
        videoCodecs = listOf("h264"),
        audioCodecs = listOf("pcm"),
    )
    private val registrar = FakeRegistrar()
    private val advertiser = NsdAdvertiser(registrar, identity, model = "Sony BRAVIA")

    @Test
    fun `starting registers the tvcast service on the control port with the TXT record`() {
        advertiser.start(47800)

        val registration = registrar.registered.single()
        assertThat(registration.name).isEqualTo("Living Room TV")
        assertThat(registration.type).isEqualTo("_tvcast._tcp")
        assertThat(registration.port).isEqualTo(47800)
        assertThat(registration.txt).isEqualTo(ServiceTxtRecord.of(identity, "Sony BRAVIA"))
        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Registering)
    }

    @Test
    fun `state shows the name the network finally gave after a conflict rename`() {
        advertiser.start(47800)

        registrar.callback.onRegistered("Living Room TV (2)")

        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Registered("Living Room TV (2)"))
    }

    @Test
    fun `registration failure is reported with its code and can be retried`() {
        advertiser.start(47800)
        registrar.callback.onFailed(3)
        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Failed(3))

        advertiser.start(47800)

        assertThat(registrar.registered).hasSize(2)
        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Registering)
    }

    @Test
    fun `starting twice does not register twice`() {
        advertiser.start(47800)
        advertiser.start(47800)
        registrar.callback.onRegistered("Living Room TV")
        advertiser.start(47800)

        assertThat(registrar.registered).hasSize(1)
    }

    @Test
    fun `stopping unregisters and ends idle`() {
        advertiser.start(47800)
        registrar.callback.onRegistered("Living Room TV")

        advertiser.stop()
        assertThat(registrar.unregisterCalls).isEqualTo(1)
        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Stopping)

        registrar.callback.onUnregistered()
        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Idle)
    }

    @Test
    fun `stopping while registration is pending unregisters as soon as it completes`() {
        advertiser.start(47800)

        advertiser.stop()
        assertThat(registrar.unregisterCalls).isEqualTo(0)

        registrar.callback.onRegistered("Living Room TV")
        assertThat(registrar.unregisterCalls).isEqualTo(1)
    }

    @Test
    fun `stopping when nothing is registered does nothing`() {
        advertiser.stop()

        assertThat(registrar.unregisterCalls).isEqualTo(0)
        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Idle)
    }

    @Test
    fun `a failed unregistration still ends idle`() {
        advertiser.start(47800)
        registrar.callback.onRegistered("Living Room TV")
        advertiser.stop()

        registrar.callback.onUnregistrationFailed(0)

        assertThat(advertiser.state.value).isEqualTo(AdvertiserState.Idle)
    }

    @Test
    fun `can start again after stopping`() {
        advertiser.start(47800)
        registrar.callback.onRegistered("Living Room TV")
        advertiser.stop()
        registrar.callback.onUnregistered()

        advertiser.start(47801)

        assertThat(registrar.registered.last().port).isEqualTo(47801)
    }

    private class FakeRegistrar : NsdRegistrar {
        val registered = mutableListOf<ServiceRegistration>()
        var unregisterCalls = 0
        lateinit var callback: RegistrationCallback

        override fun register(registration: ServiceRegistration, callback: RegistrationCallback) {
            registered += registration
            this.callback = callback
        }

        override fun unregister() {
            unregisterCalls++
        }
    }
}
