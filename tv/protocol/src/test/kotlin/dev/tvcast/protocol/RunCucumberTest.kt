package dev.tvcast.protocol

import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * See :domain's RunCucumberTest for why this class exists: it is the hook
 * Gradle's test-class scanner needs to hand discovery over to the Cucumber
 * engine at all.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features")
class RunCucumberTest
