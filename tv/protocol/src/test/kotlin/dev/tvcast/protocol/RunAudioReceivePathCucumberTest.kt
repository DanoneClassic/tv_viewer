package dev.tvcast.protocol

import io.cucumber.junit.platform.engine.Constants.GLUE_PROPERTY_NAME
import org.junit.platform.suite.api.ConfigurationParameter
import org.junit.platform.suite.api.IncludeEngines
import org.junit.platform.suite.api.SelectClasspathResource
import org.junit.platform.suite.api.Suite

/** T5.2: runs specs/features/receiver/audio_receive_path.feature against its own glue package. */
@Suite
@IncludeEngines("cucumber")
@SelectClasspathResource("features/receiver/audio_receive_path.feature")
@ConfigurationParameter(key = GLUE_PROPERTY_NAME, value = "dev.tvcast.protocol.steps.audiopath")
class RunAudioReceivePathCucumberTest
