package dev.tvcast.protocol

import io.cucumber.junit.platform.engine.Constants.GLUE_PROPERTY_NAME
import org.junit.platform.suite.api.ConfigurationParameter
import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/**
 * Runs the receiver-side video rules (docs/protocol.md §4 rules 1-5) from
 * the shared specs. Kept separate from RunCucumberTest, with glue confined
 * to its own package, so other suites in :protocol (smoke, audio jitter
 * buffer) cannot collide with these step definitions.
 */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/receiver/frame_reassembly.feature")
@SelectClasspathResource("features/receiver/loss_tracking.feature")
@SelectClasspathResource("features/receiver/keyframe_requests.feature")
@SelectClasspathResource("features/receiver/video_receive_path.feature")
@ConfigurationParameter(key = GLUE_PROPERTY_NAME, value = "dev.tvcast.protocol.steps.video")
class RunReceiverVideoCucumberTest
