import org.gradle.language.jvm.tasks.ProcessResources

plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
    jacoco
    alias(libs.plugins.pitest)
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
    targetClasses.set(setOf("dev.tvcast.protocol.*"))
    targetTests.set(setOf("dev.tvcast.protocol.*"))
    // kotlinx-serialization generates a $$serializer companion per
    // @Serializable class (encode/decode loops over kotlinx's own Encoder/
    // Decoder API). It is compiler-generated plumbing, not hand-written
    // logic, so mutating it does not test anything we wrote; excluded to
    // keep the score meaningful (skill mutation-hardening: equivalent
    // mutants should be designed away, not chased).
    //
    // The *Dto classes (ControlWireDto.kt) are plain JSON-shape carriers
    // for kotlinx-serialization. Every read of their properties compiles
    // to a same-class GETFIELD (never their public getter) from their own
    // toMessage()/from() bodies, so PIT's per-getter return-value mutants
    // there are unreachable through this program's compiled bytecode, not
    // an untested behaviour (see reports/mutation/equivalent.md).
    excludedClasses.set(setOf("dev.tvcast.protocol.*\$\$serializer", "dev.tvcast.protocol.*Dto"))
    outputFormats.set(setOf("XML", "HTML"))
    timestampedReports.set(false)
    mutators.set(setOf("STRONGER"))
    mutationThreshold.set(85)
    failWhenNoMutations.set(false)
    // PIT launches its own JVM for coverage/mutation runs, so the vector
    // tests need the same tvcast.specs system property tasks.test sets up.
    jvmArgs.set(listOf("-Dtvcast.specs=${sharedSpecsDir.absolutePath}"))
}
