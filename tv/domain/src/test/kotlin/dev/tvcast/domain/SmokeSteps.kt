package dev.tvcast.domain

import io.cucumber.java.en.Given
import io.cucumber.java.en.Then
import org.assertj.core.api.Assertions.assertThat

class SmokeSteps {
    private var moduleName: String? = null

    @Given("the domain module")
    fun theDomainModule() {
        moduleName = DomainModule.NAME
    }

    @Then("its name is {string}")
    fun itsNameIs(expected: String) {
        assertThat(moduleName).isEqualTo(expected)
    }
}
