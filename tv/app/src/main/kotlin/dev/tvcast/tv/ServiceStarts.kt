package dev.tvcast.tv

/**
 * ADR-007: the broadcasts that start the receiver's service. After boot (`BOOT_COMPLETED`; not the
 * locked boot, before the user unlocks, when the app's storage is not readable yet) and after an
 * update of this app (`MY_PACKAGE_REPLACED`). Both may start a `connectedDevice` foreground service
 * from the background, also on Android 14 and 15, which only restrict other types after boot.
 */
object ServiceStarts {
    private const val BOOT_COMPLETED = "android.intent.action.BOOT_COMPLETED"
    private const val MY_PACKAGE_REPLACED = "android.intent.action.MY_PACKAGE_REPLACED"

    fun on(action: String?): Boolean = action == BOOT_COMPLETED || action == MY_PACKAGE_REPLACED
}
