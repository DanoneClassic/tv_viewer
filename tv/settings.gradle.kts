pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "tvcast"

include(":domain")
include(":protocol")
include(":transport")
include(":platform")
include(":presentation")
include(":app")
include(":receiver-cli")
