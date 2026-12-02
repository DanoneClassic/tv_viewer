package dev.tvcast.presentation

/**
 * ADR-007: the one-time permission ("Display over other apps") that lets a Mac bring this app
 * forward, and whether the person already answered the idle screen's prompt for it. The app
 * implements it with the system setting and its preferences.
 */
interface AutoStartPermission {
    fun isGranted(): Boolean

    fun wasAnswered(): Boolean

    fun markAnswered()
}
