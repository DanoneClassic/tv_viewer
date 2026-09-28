// Root build file. Module builds live in each module's own build.gradle.kts.
// Plugins are declared here with `apply false` so their versions are resolved
// once (from the version catalog) and reused by every module that applies them.
plugins {
    alias(libs.plugins.android.application) apply false
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.kotlin.android) apply false
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.kotlin.serialization) apply false
    alias(libs.plugins.pitest) apply false
    alias(libs.plugins.animalsniffer) apply false
}
