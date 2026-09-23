@smoke
Feature: Domain module wiring smoke test
  A placeholder scenario proving Cucumber-JVM 7 is wired into :domain
  (feature discovery, step definitions, JUnit Platform reporting) before
  the real domain features land in M2 (ReceiverSession, pairing, policies).

  Scenario: The domain module reports its own name
    Given the domain module
    Then its name is "domain"
