import org.gradle.language.jvm.tasks.ProcessResources

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
    jacoco
    alias(libs.plugins.pitest)
    alias(libs.plugins.animalsniffer)
}

group = "dev.tvcast"

kotlin {
    jvmToolchain(17)
}

// See :domain/build.gradle.kts for why this folds the repo-level specs dir
// into the "features" classpath resource directory at build time.
val sharedSpecsFeatures = rootProject.projectDir.resolve("../specs/features")

tasks.named<ProcessResources>("processTestResources") {
    if (sharedSpecsFeatures.exists()) {
        from(sharedSpecsFeatures) {
            into("features")
        }
    }
}

dependencies {
    // ADR-005: control payloads are untrusted network input, so the
    // control-channel JSON codec uses kotlinx-serialization-json rather
    // than a hand-rolled parser. tools/archlint/layers.toml's protocol
    // layer rule allows kotlinx.serialization.* for exactly this reason.
    implementation(libs.kotlinx.serialization.json)

    testImplementation(libs.junit.jupiter.api)
    testImplementation(libs.junit.jupiter.params)
    testRuntimeOnly(libs.junit.jupiter.engine)
    testImplementation(libs.assertj.core)
    testImplementation(libs.kotlinx.coroutines.test)

    testImplementation(libs.cucumber.java)
    testImplementation(libs.cucumber.junit.platform.engine)
    testImplementation(libs.junit.platform.suite)
    testRuntimeOnly(libs.junit.platform.suite.engine)
    testRuntimeOnly(libs.junit.platform.launcher)
}

// Golden wire vectors live once at the repo root and are shared with mac/.
// Rather than copying them into test resources, point tests at the
// directory directly via a system property (see specs/README.md).
val sharedSpecsDir = rootProject.projectDir.resolve("../specs")

tasks.test {
    useJUnitPlatform()
    systemProperty("tvcast.specs", sharedSpecsDir.absolutePath)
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
    targetClasses.set(providers.gradleProperty("pitTargetClasses").map { it.split(',').toSet() }.orElse(setOf("dev.tvcast.protocol.*")))
    targetTests.set(setOf("dev.tvcast.protocol.*"))
    // kotlinx-serialization generates a `$$serializer` class per
    // @Serializable class (the encode/decode loop over kotlinx's own
    // Encoder/Decoder API). It is compiler codegen, not logic we wrote, so
    // mutating it does not test anything of ours; excluded to keep the PIT
    // score meaningful (skill mutation-hardening: design equivalent
    // mutants away rather than chase them).
    //
    // NOT excluded: `*$Companion`. A blanket companion-object exclusion
    // was tried and reverted — MediaPacket's companion holds `decode`,
    // `encodedFlags` and `streamFor`, hand-written decoding logic, not
    // codegen. Excluding `$Companion` wholesale hid those from mutation
    // entirely. `ControlFrameDecoder`'s own decoding logic (`decodeMessage`/
    // `payloadDecoders`/`buildJson`) does not live in a companion at all any
    // more — it moved to the top-level `internal object
    // ControlPayloadDecoding` precisely so it could never again hide behind
    // a companion exclusion. The only generated per-DTO companion member is
    // the thin `serializer()` accessor kotlinx adds to each ControlWireDto's
    // existing companion (it already declares `from()`); that accessor is
    // exercised (and killable) via every encode/decode path, so no separate
    // exclusion is needed for it.
    excludedClasses.set(setOf("dev.tvcast.protocol.*\$\$serializer"))
    outputFormats.set(setOf("XML", "HTML"))
    timestampedReports.set(false)
    mutators.set(setOf("STRONGER"))
    mutationThreshold.set(85)
    failWhenNoMutations.set(false)
    // PIT launches its own JVM for coverage/mutation runs, so the vector
    // tests need the same tvcast.specs system property tasks.test sets up.
    jvmArgs.set(listOf("-Dtvcast.specs=${sharedSpecsDir.absolutePath}"))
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
