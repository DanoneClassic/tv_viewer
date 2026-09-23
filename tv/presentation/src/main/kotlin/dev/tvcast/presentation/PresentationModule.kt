package dev.tvcast.presentation

/**
 * Marker for the `:presentation` module. Real content (ReceiverViewModel,
 * IdleScreen, PairingScreen, StreamingScreen — see docs/architecture.md)
 * lands with the UI tasks. ViewModels depend only on :domain and are unit
 * tested; Compose-for-TV screens follow the Apple-like minimalism style
 * described in CLAUDE.md.
 */
object PresentationModule {
    const val NAME: String = "presentation"
}
