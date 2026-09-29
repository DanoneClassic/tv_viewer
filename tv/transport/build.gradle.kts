plugins {
    alias(libs.plugins.kotlin.jvm)
    jacoco
    alias(libs.plugins.pitest)
    alias(libs.plugins.animalsniffer)
}

group = "dev.tvcast"

kotlin {
    jvmToolchain(17)
}

dependencies {
    implementation(project(":domain"))
    implementation(project(":protocol"))
    implementation(libs.kotlinx.coroutines.core)

    testImplementation(libs.junit.jupiter.api)
    testImplementation(libs.junit.jupiter.params)
    testRuntimeOnly(libs.junit.jupiter.engine)
    testImplementation(libs.assertj.core)
    testImplementation(libs.kotlinx.coroutines.test)
    // Only to read the golden vectors in specs/vectors/ (pairing_proof.json).
    testImplementation(libs.kotlinx.serialization.json)
}

// Golden vectors (specs/vectors/*.json) are read in place from the repo-root specs/ directory.
val sharedSpecsDir = rootProject.projectDir.resolve("../specs").canonicalPath

tasks.test {
    useJUnitPlatform()
    systemProperty("tvcast.specs", sharedSpecsDir)
    // Socket tests block real threads; a hung one must fail, not stall the build.
    systemProperty("junit.jupiter.execution.timeout.default", "30 s")
    systemProperty("junit.jupiter.execution.timeout.thread.mode.default", "SEPARATE_THREAD")
    finalizedBy(tasks.jacocoTestReport)
}

jacoco {
    toolVersion = "0.8.12"
}

tasks.jacocoTestReport {
    dependsOn(tasks.test)
    reports {
        xml.required.set(true)
        html.required.set(true)
    }
}

pitest {
    junit5PluginVersion.set(libs.versions.pitestJunit5.get())
    pitestVersion.set(libs.versions.pitest.get())
    // -PpitTargetClasses=a.B*,c.D* narrows mutation to changed classes (make gate-changed).
    targetClasses.set(providers.gradleProperty("pitTargetClasses").map { it.split(',').toSet() }.orElse(setOf("dev.tvcast.transport.*")))
    targetTests.set(setOf("dev.tvcast.transport.*"))
    outputFormats.set(setOf("XML", "HTML"))
    timestampedReports.set(false)
    mutators.set(setOf("STRONGER"))
    mutationThreshold.set(70)
    jvmArgs.set(listOf("-Dtvcast.specs=$sharedSpecsDir"))
    // The skeleton module has no branching logic yet (just a module-name
    // constant), so PIT finds zero mutations. Don't fail the build over that;
    // real adapters land in T1.x and will bring real mutants with them.
    failWhenNoMutations.set(false)
}

// These JVM modules run on Android (minSdk 28, no core-library desugaring): fail the build if
// main code calls a JDK API that Android 9 does not have (e.g. CompletableFuture.delayedExecutor).
animalsniffer {
    sourceSets = listOf(project.sourceSets["main"])
}

dependencies {
    signature("${libs.android.signature.api28.get()}@signature")
}

tasks.test {
    dependsOn(tasks.named("animalsnifferMain"))
}
