package dev.tvcast.presentation

import dev.tvcast.domain.Nonce
import dev.tvcast.domain.SessionState
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

/**
 * ADR-007: the idle screen asks once for "Display over other apps", the permission that lets a Mac
 * bring this app forward. It asks only while the permission is missing and the person has not
 * answered yet; either answer (open the setting, or not now) is final.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class ReceiverViewModelAutoStartTest {
    private val session = MutableStateFlow<SessionState>(SessionState.Advertising)
    private val permission = FakeAutoStartPermission()

    private fun TestScope.viewModel() =
        ReceiverViewModel(session, deviceName = "Living Room TV", scope = backgroundScope, autoStart = permission)

    @Test
    fun `idle asks for the permission while it is missing and was never answered`() = runTest(UnconfinedTestDispatcher()) {
        assertThat(viewModel().ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = true))
    }

    @Test
    fun `idle does not ask once the permission is granted`() = runTest(UnconfinedTestDispatcher()) {
        permission.granted = true

        assertThat(viewModel().ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = false))
    }

    @Test
    fun `idle does not ask again once the person answered`() = runTest(UnconfinedTestDispatcher()) {
        permission.answered = true

        assertThat(viewModel().ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = false))
    }

    @Test
    fun `answering the prompt hides it and is remembered`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()

        vm.autoStartAnswered()

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = false))
        assertThat(permission.answered).isTrue()
    }

    /** The person may come back from Settings with the permission granted. */
    @Test
    fun `a grant found when the screen is shown again hides the prompt`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        permission.granted = true

        vm.refreshAutoStart()

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = false))
    }

    @Test
    fun `the prompt comes back with idle after a pairing`() = runTest(UnconfinedTestDispatcher()) {
        val vm = viewModel()
        session.value = SessionState.ShowingPin("mac-1", "Mac", "1234", Nonce("n"), 3, 0)
        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Pairing("1234", "Mac"))

        session.value = SessionState.Advertising

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = true))
    }

    @Test
    fun `without a permission to ask for, idle never asks`() = runTest(UnconfinedTestDispatcher()) {
        val vm = ReceiverViewModel(session, deviceName = "Living Room TV", scope = backgroundScope)

        assertThat(vm.ui.value).isEqualTo(ReceiverUiState.Idle("Living Room TV", askAutoStart = false))
    }

    private class FakeAutoStartPermission : AutoStartPermission {
        var granted = false
        var answered = false

        override fun isGranted(): Boolean = granted

        override fun wasAnswered(): Boolean = answered

        override fun markAnswered() {
            answered = true
        }
    }
}
