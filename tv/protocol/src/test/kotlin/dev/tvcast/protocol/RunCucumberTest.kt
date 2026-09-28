package dev.tvcast.protocol

import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * See :domain's RunCucumberTest for why this class exists: it is the hook
 * Gradle's test-class scanner needs to hand discovery over to the Cucumber
 * engine at all.
 *
 * All of specs/features is copied onto the test classpath under "features"
 * (see build.gradle.kts). This smoke runner selects only smoke.feature; the
 * shared receiver features are selected by their own suites (for example
 * RunReceiverVideoCucumberTest).
 * Selecting the whole "features" directory with a tag filter instead would
 * report every unselected scenario as skipped, which the "no skipped tests"
 * gate forbids.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/smoke.feature")
class RunCucumberTest
