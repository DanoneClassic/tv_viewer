Feature: Receiver app lifecycle (TV)
  docs/architecture.md "Resilience (T7.3)": the TV serves (control server, media receiver, mDNS
  advertisement) only while its app is in the foreground. Leaving the foreground ends an active
  session with BYE user (receiver_session.feature, "the receiver stops"); coming back serves again,
  so a Mac still in its retry window reconnects without a PIN. When the TV's network changes, the
  service is published again so the Mac finds it on its new address; a session that lost its path
  ends through the 3 s heartbeat.
  A network is named by its addresses ("none" = no usable network).

  Rule: the receiver serves only while the app is in the foreground

  @resilience
  Scenario Outline: coming to and leaving the foreground start and stop serving, once
    Given the receiver app is <before>
    When the app <event>
    Then <effect>

    Examples: every foreground change from every lifecycle state
      | before      | event                   | effect          |
      | not started | comes to the foreground | serving starts  |
      | serving     | leaves the foreground   | serving stops   |
      | stopped     | comes to the foreground | serving starts  |
      | serving     | comes to the foreground | nothing changes |
      | stopped     | leaves the foreground   | nothing changes |
      | not started | leaves the foreground   | nothing changes |

  Rule: while serving, a change of network publishes the service again, once per new network

  @resilience
  Scenario Outline: a network change while serving
    Given the receiver app is serving on network <advertised>
    When the network changes to <now>
    Then <effect>

    Examples: only a different, usable network is advertised again
      | advertised   | now                    | effect                          |
      | 192.168.1.20 | 10.0.0.5               | the service is advertised again |
      | 192.168.1.20 | 192.168.1.20, 10.0.0.5 | the service is advertised again |
      | 192.168.1.20 | 192.168.1.20           | nothing changes                 |
      | 192.168.1.20 | none                   | nothing changes                 |
      | none         | 10.0.0.5               | the service is advertised again |

  @resilience
  Scenario: Wi-Fi switched off and on again advertises again, even on the same address
    Given the receiver app is serving on network 192.168.1.20
    And the network changes to none
    When the network changes to 192.168.1.20
    Then the service is advertised again

  @resilience
  Scenario: the first network report after starting is the network the service was just published on
    Given the receiver app is not started
    And the app comes to the foreground
    When the network changes to 192.168.1.20
    Then nothing changes

  @resilience
  Scenario: a network change in the background is not advertised, and coming back serves on the new network
    Given the receiver app is serving on network 192.168.1.20
    And the app leaves the foreground
    When the network changes to 10.0.0.5
    Then nothing changes
    When the app comes to the foreground
    Then serving starts
    When the network changes to 10.0.0.5
    Then nothing changes
