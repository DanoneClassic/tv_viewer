Feature: Receiver session state machine
  docs/architecture.md "ReceiverSession (TV)" state diagram, driven by the control-channel flow in
  docs/protocol.md §2.3 and pairing in §2.4:
    advertising -client-> handshaking -known token-> connected -STREAM_START-> streaming
                              | -unknown-> showingPin -proof ok-> connected
                                             +- 3 bad -> advertising (BYE pairing_failed)
    any -BYE / timeout-> advertising

  Rule: each event moves the session to exactly one next state and produces one observable effect

  @protocol-2.3
  Scenario Outline: connecting and handshaking transitions
    Given the receiver session is in state <state>
    When <event> occurs
    Then the session moves to state <nextState>
    And the effect is <effect>

    Examples: a returning, already-paired sender reconnects without a PIN
      | state        | event                                      | nextState   | effect                       |
      | advertising  | a client connects                          | handshaking | waiting for HELLO             |
      | handshaking  | HELLO with a known pairingToken is received | connected  | HELLO_ACK status ok is sent   |
      | connected    | STREAM_START is received                   | streaming   | STREAM_STARTED is sent        |

    Examples: a new sender is not recognized and must be paired
      | state        | event                                          | nextState   | effect                          |
      | handshaking  | HELLO with an unknown or missing pairingToken is received | showingPin | a 4-digit PIN is shown on screen |
      | showingPin   | PAIR_CONFIRM with a correct proof is received  | connected   | PAIR_RESULT ok true is sent, pairingToken issued |

  Rule: pairing allows exactly 3 attempts per nonce; the 3rd wrong proof fails pairing and returns to advertising

  @protocol-2.4
  Scenario Outline: repeated wrong pairing proofs count down attemptsLeft, and the 3rd failure ends pairing
    Given the receiver session is in state showingPin with attemptsLeft 3
    When an incorrect PAIR_CONFIRM proof is submitted <attempts> times in a row
    Then the session state is <state>
    And attemptsLeft is <attemptsLeft>
    And the effect is <effect>

    Examples: 1st and 2nd wrong attempts stay in showingPin, the 3rd fails
      | attempts | state       | attemptsLeft | effect                                    |
      | 1        | showingPin  | 2            | PAIR_RESULT ok false is sent               |
      | 2        | showingPin  | 1            | PAIR_RESULT ok false is sent               |
      | 3        | advertising | 0            | BYE with reason pairing_failed is sent     |

  Rule: the receiver accepts one active session; a second sender is rejected as busy

  @protocol-2.3
  Scenario Outline: a second sender while one is already connected or streaming gets BYE busy
    Given the receiver session is in state <state> with sender A already connected
    When a client B connects and sends HELLO
    Then client B receives BYE with reason busy
    And the session state is still <state>

    Examples: busy while connected or streaming
      | state     |
      | connected |
      | streaming |

  Rule: any state returns to advertising on BYE or on a 3 s heartbeat timeout

  @protocol-2.3
  Scenario Outline: BYE or heartbeat timeout from any connected state returns to advertising
    Given the receiver session is in state <state>
    When <event> occurs
    Then the session moves to state advertising

    Examples: BYE from every non-idle state
      | state       | event                            |
      | connected   | BYE with reason user is received |
      | streaming   | BYE with reason user is received |
      | handshaking | BYE with reason user is received |

  Rule: no frame of any type for 3 s while connected is treated as the peer being gone (docs/protocol.md §2.3 "Keepalive")

  @protocol-2.3
  Scenario Outline: heartbeat timeout at exactly 3 s and one tick either side
    Given the receiver session is in state streaming with the last received frame at time 0 ms
    When the current time reaches <elapsedMs> ms with no frame received
    Then the session state is <state>

    Examples: 2999/3000/3001 ms boundary
      | elapsedMs | state       |
      | 2999      | streaming   |
      | 3000      | streaming   |
      | 3001      | advertising |

  Rule: the handshake must complete within 5 s of the TCP connection accepting, or the receiver closes it (docs/protocol.md §2.3 "Handshake timeout")

  @protocol-2.3
  Scenario Outline: handshake timeout at exactly 5 s and one tick either side
    Given the receiver session is in state handshaking since time 0 ms
    When the current time reaches <elapsedMs> ms with no HELLO received
    Then the session state is <state>

    Examples: 4999/5000/5001 ms boundary
      | elapsedMs | state       |
      | 4999      | handshaking |
      | 5000      | handshaking |
      | 5001      | advertising |
