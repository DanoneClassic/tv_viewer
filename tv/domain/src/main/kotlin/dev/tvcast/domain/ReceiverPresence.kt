package dev.tvcast.domain

/** Why a sender connects (HELLO `intent`, docs/protocol.md §2.2, ADR-007). */
enum class HelloIntent {
    /** The person picked this TV on the Mac (also what a HELLO without `intent` means). */
    USER,

    /** The Mac retries on its own after a loss nobody chose (T7.3). */
    RECONNECT,
}

/**
 * Whether the TV app's screen is shown (ADR-007). The receiver serves either way, but only a shown
 * app holds a decoder, an audio track and a media port, so only a shown app answers a HELLO.
 */
enum class ReceiverPresence {
    SHOWN,
    NOT_SHOWN,
    ;

    /** This presence after [event]: the app reports itself shown or hidden; nothing else changes it. */
    fun after(event: SessionEvent): ReceiverPresence = when (event) {
        SessionEvent.ReceiverShown -> SHOWN
        SessionEvent.ReceiverHidden -> NOT_SHOWN
        else -> this
    }

    /** What a HELLO with [intent] gets now. */
    fun answer(intent: HelloIntent): HelloAnswer = when {
        this == SHOWN -> HelloAnswer.HANDSHAKE
        intent == HelloIntent.USER -> HelloAnswer.BRING_TO_FOREGROUND
        else -> HelloAnswer.NOT_NOW
    }
}

/** What [ReceiverPresence.answer] decides for a HELLO. */
enum class HelloAnswer {
    /** Answer it as usual (PIN for an unknown sender, ok for a trusted one). */
    HANDSHAKE,

    /** Bring the app to the foreground first, then answer it once the app is shown. */
    BRING_TO_FOREGROUND,

    /** BYE user: an automatic retry never starts the app. */
    NOT_NOW,
}
