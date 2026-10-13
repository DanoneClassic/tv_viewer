Feature: Sender session state machine
  docs/architecture.md "SenderSession (Mac)" state diagram, driven by the control-channel flow in
  docs/protocol.md §2.3 and pairing in §2.4:
    idle -connect(tv)-> connecting -tcp ok-> handshaking -ack ok-> ready -start-> streaming
                           |                     | -ack pairing_required-> awaitingPin -pin-> pairing -ok-> ready
                           +- fail -> failed(reason)   +- version_mismatch -> failed        +- wrong -> awaitingPin(attemptsLeft) / failed
    streaming -stop / BYE / heartbeat timeout-> idle | failed(reason)          (a TV that never issued a token)
    ready | streaming -lost-> reconnecting -ack ok-> ready                     (a paired TV, see sender_reconnect.feature)

  Rule: each event moves the session to exactly one next state and produces one observable effect

  @protocol-2.3
  Scenario Outline: connecting and handshaking transitions
    Given the sender session is in state <state>
    When <event> occurs
    Then the session moves to state <nextState>
    And the effect is <effect>

    Examples: happy path from idle to streaming
      | state        | event                                          | nextState    | effect                          |
      | idle         | connect(tv) is requested                       | connecting   | TCP connect is initiated        |
      | connecting   | the TCP connection is established              | handshaking  | HELLO is sent                   |
      | handshaking  | HELLO_ACK with status ok is received            | ready        | no further action                |
      | ready        | start is requested                             | streaming    | STREAM_START is sent            |

    Examples: pairing branch out of handshaking
      | state        | event                                          | nextState    | effect                          |
      | handshaking  | HELLO_ACK with status pairing_required is received | awaitingPin | the PIN prompt is shown         |
      | awaitingPin  | the user submits a PIN                         | pairing      | PAIR_CONFIRM is sent            |
      | pairing      | PAIR_RESULT with ok true is received            | ready        | the pairing token is stored     |

    Examples: connection and handshake failures
      | state        | event                                          | nextState              | effect                     |
      | connecting   | the TCP connection fails                       | failed(connection)     | an error is shown          |
      | handshaking  | HELLO_ACK with status version_mismatch is received | failed(version_mismatch) | BYE is sent, an error is shown |
      | handshaking  | BYE with reason user is received               | failed(tv_app_not_open) | the connection is closed, an error is shown |

    Examples: streaming ends
      | state      | event                                              | nextState              | effect                  |
      | streaming  | stop is requested by the user                      | idle                    | the control connection is closed |
      | streaming  | BYE with reason user is received                   | idle                    | the control connection is closed |
      | streaming  | BYE with reason protocol_error is received         | failed(protocol_error) | the control connection is closed |

  Rule: pairing allows exactly 3 attempts per nonce; the 3rd wrong attempt fails the session

  @protocol-2.4
  Scenario Outline: repeated wrong PIN attempts count down attemptsLeft, and the 3rd failure ends pairing
    Given the sender session is in state awaitingPin with attemptsLeft 3
    When the PIN is submitted incorrectly <attempts> times in a row
    Then the session state is <state>
    And attemptsLeft is <attemptsLeft>

    Examples: 1st and 2nd wrong attempts stay in awaitingPin, the 3rd fails
      | attempts | state                   | attemptsLeft |
      | 1        | awaitingPin             | 2            |
      | 2        | awaitingPin             | 1            |
      | 3        | failed(pairing_failed)  | 0            |

  Rule: no frame of any type for 3 s while connected ends the session (docs/protocol.md §2.3 "Keepalive"); it fails for a TV that never issued a token, and is retried for a paired TV (docs/architecture.md "Resilience (T7.3)")

  @protocol-2.3
  Scenario Outline: heartbeat timeout at exactly 3 s and one tick either side
    Given the sender session is in state streaming to a <tv> TV with the last received frame at time 0 ms
    When the current time reaches <elapsedMs> ms with no frame received
    Then the session state is <state>

    Examples: 2999/3000/3001 ms boundary
      | tv       | elapsedMs | state              |
      | unpaired | 2999      | streaming          |
      | unpaired | 3000      | streaming          |
      | unpaired | 3001      | failed(timeout)    |
      | paired   | 3000      | streaming          |
      | paired   | 3001      | reconnecting       |

  Rule: the sender waits at most 5 s for HELLO_ACK after sending HELLO, then fails without retrying (docs/protocol.md §2.3 "Handshake timeout")

  @protocol-2.3
  Scenario Outline: waiting for HELLO_ACK at exactly 5 s and one tick either side
    Given the sender session is in state handshaking with HELLO sent at time 0 ms
    When the current time reaches <elapsedMs> ms with no HELLO_ACK received
    Then the session state is <state>

    Examples: 4999/5000/5001 ms boundary
      | elapsedMs | state           |
      | 4999      | handshaking     |
      | 5000      | handshaking     |
      | 5001      | failed(timeout) |
