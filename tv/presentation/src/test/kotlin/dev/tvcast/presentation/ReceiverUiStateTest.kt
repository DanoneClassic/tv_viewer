package dev.tvcast.presentation

import org.assertj.core.api.Assertions.assertThat
import org.junit.jupiter.api.Test

class ReceiverUiStateTest {
    @Test
    fun `the screen stays awake while a sender is pairing`() {
        assertThat(ReceiverUiState.Pairing(pin = "4829", senderName = "Mac").keepsScreenAwake).isTrue()
    }

    @Test
    fun `the screen stays awake while a sender is connected`() {
        assertThat(ReceiverUiState.Connected.keepsScreenAwake).isTrue()
    }

    @Test
    fun `the screen stays awake while the stream plays`() {
        assertThat(ReceiverUiState.Streaming(hintVisible = false).keepsScreenAwake).isTrue()
    }

    @Test
    fun `an idle receiver lets the tv sleep as usual`() {
        assertThat(ReceiverUiState.Idle("Living Room TV").keepsScreenAwake).isFalse()
    }

    @Test
    fun `an error screen lets the tv sleep as usual`() {
        assertThat(ReceiverUiState.Error(ErrorKind.CONNECTION_LOST, retryInSeconds = null).keepsScreenAwake).isFalse()
    }
}
