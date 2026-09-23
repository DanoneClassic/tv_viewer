package dev.tvcast.domain

import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * Entry point that makes Gradle's default test-class scanner (which only
 * looks for classes named `*Test`/`*Tests`) discover the Cucumber engine:
 * Cucumber's own glue classes (e.g. SmokeSteps) have no such name and would
 * otherwise never be handed to the JUnit Platform launcher. This suite picks
 * up every `.feature` file under the "features" classpath resource
 * directory, which src/test/resources/features/smoke.feature is copied
 * into, and — once it exists — the repo-level specs/features directory too
 * (see the build.gradle.kts comment on `sharedSpecsFeatures`).
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features")
class RunCucumberTest
