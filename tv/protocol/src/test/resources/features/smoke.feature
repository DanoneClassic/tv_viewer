@smoke
Feature: Protocol module wiring smoke test
  A placeholder scenario proving Cucumber-JVM 7 is wired into :protocol
  before the real wire-format features (media header, control framing,
  reassembly, loss, keyframe limit, jitter buffer) land in M1 (T1.1/T1.4).

  Scenario: The protocol module reports its own name
    Given the protocol module
    Then its name is "protocol"
