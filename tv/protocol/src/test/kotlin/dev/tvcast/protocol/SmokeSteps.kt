package dev.tvcast.protocol

import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import org.assertj.core.api.Assertions.assertThat

class SmokeSteps {
    private var moduleName: String? = null

    @Given("the protocol module")
    fun theProtocolModule() {
        moduleName = ProtocolModule.NAME
    }

    @Then("its name is {string}")
    fun itsNameIs(expected: String) {
        assertThat(moduleName).isEqualTo(expected)
    }
}
