package dev.tvcast.protocol

import io.cucumber.junit.platform.engine.Constants.GLUE_PROPERTY_NAME
import org.junit.platform.suite.api.ConfigurationParameter
import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * T1.6: runs specs/features/receiver/audio_jitter_buffer.feature (copied
 * onto the test classpath under "features", see build.gradle.kts) against
 * the step definitions in dev.tvcast.protocol.steps.audio. Kept as its own
 * Suite class, separate from RunCucumberTest, so it does not collide with
 * T1.5's FrameReassembler work landing in :protocol at the same time on a
 * different branch. The glue is pinned explicitly to this suite's own
 * package (rather than left to Cucumber's default, which would be
 * "dev.tvcast.protocol" — the RunCucumberTest smoke suite's package, and
 * the parent of every other suite's glue package too) so this suite never
 * picks up another task's step definitions, and never offers its own to
 * theirs.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/receiver/audio_jitter_buffer.feature")
@ConfigurationParameter(key = GLUE_PROPERTY_NAME, value = "dev.tvcast.protocol.steps.audio")
class RunAudioJitterCucumberTest
