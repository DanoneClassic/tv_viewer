Feature: Receiver app lifecycle (TV)
  docs/architecture.md "Resilience (T7.3)" as changed by ADR-007: the TV serves (control server,
  mDNS advertisement) from a foreground service, which runs from boot, after an app update and
  whenever the app is opened, until the service itself ends. Whether the app is shown no longer
  starts or stops serving: it is reported to the receiver, which ends an active session with BYE user
  when the app is hidden and brings the app forward for a sender the user chose
  (receiver_presence.feature). When the TV's network changes, the service is published again so the
  Mac finds it on its new address; a session that lost its path ends through the 3 s heartbeat.
  A network is named by its addresses ("none" = no usable network).

  Rule: the receiver serves while its service runs, once

  @resilience @adr-007
  Scenario Outline: the service starting and stopping
    Given the receiver app is <before>
    When <event>
    Then <effect>

    Examples: every service change from every lifecycle state
      | before      | event              | effect          |
      | not started | the service starts | serving starts  |
      | serving     | the service stops  | serving stops   |
      | stopped     | the service starts | serving starts  |
      | serving     | the service starts | nothing changes |
      | stopped     | the service stops  | nothing changes |
      | not started | the service stops  | nothing changes |

  Rule: the app coming to and leaving the foreground is told to the receiver, once, and never stops serving

  @resilience @adr-007
  Scenario Outline: the app is shown or hidden
    Given the receiver app is <before>
    When <event>
    Then <effect>

    Examples: shown and hidden from every lifecycle state
      | before      | event                           | effect                                   |
      | serving     | the app comes to the foreground | the receiver is shown                    |
      | shown       | the app leaves the foreground   | the receiver is hidden                   |
      | shown       | the app comes to the foreground | nothing changes                          |
      | serving     | the app leaves the foreground   | nothing changes                          |
      | not started | the app comes to the foreground | serving starts and the receiver is shown |
      | stopped     | the app comes to the foreground | serving starts and the receiver is shown |
      | not started | the app leaves the foreground   | nothing changes                          |

  @resilience @adr-007
  Scenario: the app opened before its service reported in serves once
    Given the receiver app is not started
    And the app comes to the foreground
    When the service starts
    Then nothing changes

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
    And the service starts
    When the network changes to 192.168.1.20
    Then nothing changes

  @resilience @adr-007
  Scenario: a network change while the app is hidden is advertised too, the service still serves
    Given the receiver app is serving on network 192.168.1.20
    And the app comes to the foreground
    And the app leaves the foreground
    When the network changes to 10.0.0.5
    Then the service is advertised again

  @resilience
  Scenario: a network change while the service is stopped is not advertised, and starting again serves on the new network
    Given the receiver app is serving on network 192.168.1.20
    And the service stops
    When the network changes to 10.0.0.5
    Then nothing changes
    When the service starts
    Then serving starts
    When the network changes to 10.0.0.5
    Then nothing changes
