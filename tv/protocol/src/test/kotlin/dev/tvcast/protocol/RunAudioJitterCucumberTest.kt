package dev.tvcast.protocol

import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * T1.6: runs specs/features/receiver/audio_jitter_buffer.feature (copied
 * onto the test classpath under "features", see build.gradle.kts) against
 * the step definitions in dev.tvcast.protocol.steps.audio. Kept as its own
 * Suite class, separate from RunCucumberTest, so it does not collide with
 * T1.5's FrameReassembler work landing in :protocol at the same time on a
 * different branch.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/receiver/audio_jitter_buffer.feature")
class RunAudioJitterCucumberTest
