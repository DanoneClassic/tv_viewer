Feature: Receiver presence (TV): the TV app starts itself when the Mac connects
  docs/adr/007-tv-wake-to-mirror.md. The receiver keeps serving (control port open, service
  advertised) while its app is not shown, but holds no decoder, no audio track and no media port
  then. A HELLO with intent "user" (the person picked this TV on the Mac; a missing intent counts as
  "user", docs/protocol.md §2.2) brings the app to the foreground, and the handshake goes on as
  usual once the app is shown. A HELLO with intent "reconnect" (an automatic retry) never does: while
  the app is not shown it hears BYE user, like a sender that cannot be served now.

  Rule: what a HELLO gets depends on whether the TV app is shown and on why the sender connects

  @adr-007
  Scenario Outline: a HELLO while the app is shown or not shown
    Given the TV app is <presence>
    And a <sender> sender connects to the TV
    When it says HELLO with intent <intent>
    Then the receiver <outcome>

    Examples: shown, every HELLO is answered as before, whatever its intent
      | presence  | sender   | intent    | outcome                                    |
      | shown     | paired   | user      | answers HELLO_ACK ok                       |
      | shown     | paired   | reconnect | answers HELLO_ACK ok                       |
      | shown     | paired   | missing   | answers HELLO_ACK ok                       |
      | shown     | unpaired | reconnect | shows a PIN                                |

    Examples: not shown, only a connect the person asked for brings the app forward
      | presence  | sender   | intent    | outcome                                    |
      | not shown | paired   | user      | brings the app to the foreground and waits |
      | not shown | paired   | missing   | brings the app to the foreground and waits |
      | not shown | unpaired | user      | brings the app to the foreground and waits |
      | not shown | paired   | reconnect | says BYE user and hangs up                 |
      | not shown | unpaired | reconnect | says BYE user and hangs up                 |

  Rule: a sender waiting for the app is answered as usual once the app is shown, if that takes at most 3 s

  @adr-007
  Scenario Outline: the app is shown while the sender waits
    Given the TV app is not shown
    And a <sender> sender said HELLO with intent user at time 0 ms
    When the app is shown at time <at> ms
    Then the receiver <outcome>

    Examples: the handshake goes on as usual, up to and at the 3 s limit
      | sender   | at   | outcome              |
      | paired   | 100  | answers HELLO_ACK ok |
      | paired   | 3000 | answers HELLO_ACK ok |
      | unpaired | 100  | shows a PIN          |

  @adr-007
  Scenario Outline: the app does not come to the foreground in time
    Given the TV app is not shown
    And a paired sender said HELLO with intent user at time 0 ms
    When the time reaches <at> ms and the app is still not shown
    Then the receiver <outcome>

    Examples: exactly at the limit is still in time
      | at   | outcome                    |
      | 3000 | keeps waiting              |
      | 3001 | says BYE user and hangs up |

  @adr-007
  Scenario: the app cannot be brought to the foreground ("Display over other apps" not granted)
    Given the TV app is not shown
    And the TV may not start its app from the background
    And a paired sender connects to the TV
    When it says HELLO with intent user
    Then the receiver tries to bring the app forward, says BYE user and hangs up

  @adr-007
  Scenario: a sender waiting for the app that goes away leaves the TV idle
    Given the TV app is not shown
    And a paired sender said HELLO with intent user at time 0 ms
    When that sender disconnects
    Then the TV is idle
    When the app is shown at time 100 ms
    Then the receiver does nothing

  @adr-007
  Scenario: no media starts while the app is not shown
    Given the TV app is not shown
    And a paired sender said HELLO with intent user at time 0 ms
    When STREAM_START arrives before the HELLO_ACK
    Then no media is started

  Rule: hiding the app (Home, another app) ends a live session with BYE user; the receiver keeps serving

  @adr-007 @resilience
  Scenario Outline: the app is hidden during a session
    Given the TV app is shown with a session in state <state>
    When the app is hidden
    Then the receiver <outcome>

    Examples: every session state that can exist while shown
      | state       | outcome                                      |
      | advertising | does nothing                                 |
      | handshaking | does nothing                                 |
      | showingPin  | says BYE user, hides the PIN and hangs up    |
      | connected   | says BYE user and hangs up                   |
      | streaming   | says BYE user, stops the media and hangs up  |

  @adr-007 @resilience
  Scenario: after the app is hidden, the Mac's automatic retry is turned away and its user's connect is not
    Given the TV app is shown with a session in state streaming
    And the app is hidden
    When a paired sender connects to the TV
    And it says HELLO with intent reconnect
    Then the receiver says BYE user and hangs up
    When a paired sender connects to the TV
    And it says HELLO with intent user
    Then the receiver brings the app to the foreground and waits

  @adr-007 @resilience
  Scenario: a sender that connected while the app was shown says HELLO after the app is hidden
    Given the TV app is shown with a session in state handshaking
    When the app is hidden
    And it says HELLO with intent reconnect
    Then the receiver says BYE user and hangs up
