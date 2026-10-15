package dev.tvcast.domain

import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * Entry point that makes Gradle's default test-class scanner (which only
 * looks for classes named `*Test`/`*Tests`) discover the Cucumber engine.
 *
 * All of specs/features is copied onto the test classpath under "features"
 * (see build.gradle.kts), but only the feature files that :domain owns are
 * selected here. The other features belong to other modules (:protocol, the
 * Mac side) and have no step definitions in this module, so selecting them
 * would fail as undefined — or, with a tag filter, show up as skipped.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/smoke.feature")
@SelectClasspathResource("features/session/receiver_session.feature")
@SelectClasspathResource("features/session/receiver_lifecycle.feature")
@SelectClasspathResource("features/session/receiver_presence.feature")
class RunCucumberTest
