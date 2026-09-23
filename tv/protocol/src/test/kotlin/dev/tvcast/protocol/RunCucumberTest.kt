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
 * (see build.gradle.kts), but only :protocol's own local smoke feature is
 * selected here. The shared receiver feature files (reassembly, loss,
 * keyframe limit, jitter buffer) belong to T1.5/T1.6, which have no step
 * definitions in this module yet; selecting the whole "features" directory
 * plus a @smoke tag filter (as this class used to) makes every one of those
 * undefined scenarios show up as "skipped" instead, which violates the
 * project's "no skipped tests" gate.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/smoke.feature")
class RunCucumberTest
