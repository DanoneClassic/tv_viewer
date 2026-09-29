import org.gradle.language.jvm.tasks.ProcessResources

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

// The local smoke feature always lives at src/test/resources/features. When
// the shared spec repo grows a `specs/features` directory (owned by
// spec-writer, see T1.1/T1.4), its *.feature files are copied into that same
// "features" classpath resource directory at build time, so RunCucumberTest's
// single @SelectClasspathResource("features") picks up both without any
// wiring change here. (We fold the two directories together at the resources
// stage, rather than adding specs/features as a second resources srcDir,
// because that would place its files at the classpath *root* instead of
// under "features" and Cucumber would not find them via the same selector.)
val sharedSpecsFeatures = rootProject.projectDir.resolve("../specs/features")

tasks.named<ProcessResources>("processTestResources") {
    if (sharedSpecsFeatures.exists()) {
        from(sharedSpecsFeatures) {
            into("features")
        }
    }
}

dependencies {
    implementation(libs.kotlinx.coroutines.core)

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

// Golden vectors (specs/vectors/*.json) are read in place from the repo-root specs/
// directory, so both platforms test against the very same files.
val sharedSpecsDir = rootProject.projectDir.resolve("../specs").canonicalPath

tasks.test {
    useJUnitPlatform()
    systemProperty("tvcast.specs", sharedSpecsDir)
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
    targetClasses.set(providers.gradleProperty("pitTargetClasses").map { it.split(',').toSet() }.orElse(setOf("dev.tvcast.domain.*")))
    targetTests.set(setOf("dev.tvcast.domain.*"))
    outputFormats.set(setOf("XML", "HTML"))
    timestampedReports.set(false)
    mutators.set(setOf("STRONGER"))
    mutationThreshold.set(85)
    jvmArgs.set(listOf("-Dtvcast.specs=$sharedSpecsDir"))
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
