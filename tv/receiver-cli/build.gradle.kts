plugins {
    alias(libs.plugins.kotlin.jvm)
    application
    jacoco
}

group = "dev.tvcast"

kotlin {
    jvmToolchain(17)
}

application {
    mainClass.set("dev.tvcast.receivercli.MainKt")
}

dependencies {
    implementation(project(":domain"))
    implementation(project(":protocol"))
    implementation(project(":transport"))
    implementation(libs.kotlinx.coroutines.core)

    testImplementation(libs.junit.jupiter.api)
    testImplementation(libs.junit.jupiter.params)
    testRuntimeOnly(libs.junit.jupiter.engine)
    testImplementation(libs.assertj.core)
}

tasks.test {
    useJUnitPlatform()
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
