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

    # docs/protocol.md §2.3: "protocolVersion mismatch -> HELLO_ACK{status:"version_mismatch"}, then BYE."
    Examples: a sender speaking a different protocol version is refused
      | state       | event                                                  | nextState   | effect                                        |
      | handshaking | HELLO with a mismatched protocol version is received   | advertising | HELLO_ACK version_mismatch and BYE are sent   |

  Rule: a malformed frame (docs/protocol.md §2.1: oversize length, invalid JSON, missing required fields) is a protocol error in any active state

  @protocol-2.1
  Scenario Outline: a malformed frame ends the session with BYE protocol_error, undoing whatever that state started
    Given the receiver session is in state <state>
    When a malformed frame is received occurs
    Then the session moves to state advertising
    And the effect is <effect>

    Examples: framing errors close the session from the handshake through streaming
      | state              | effect                                                |
      | handshaking        | BYE with reason protocol_error is sent                |
      | awaitingForeground | BYE with reason protocol_error is sent                |
      | showingPin  | BYE with reason protocol_error is sent, PIN is hidden |
      | connected   | BYE with reason protocol_error is sent                |
      | streaming   | BYE with reason protocol_error is sent, media stopped |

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

  Rule: PAIR_RESULT on success reports the attempts that were never used up (docs/protocol.md §2.2 "attemptsLeft")

  @protocol-2.4
  Scenario Outline: attemptsLeft on a successful PAIR_CONFIRM reflects the wrong attempts already spent
    Given the receiver session is in state showingPin with attemptsLeft 3
    When an incorrect PAIR_CONFIRM proof is submitted <priorWrongAttempts> times in a row
    And PAIR_CONFIRM with a correct proof is received occurs
    Then the session moves to state connected
    And attemptsLeft is <attemptsLeft>

    Examples: succeeding on the first try vs. after one wrong PIN
      | priorWrongAttempts | attemptsLeft |
      | 0                   | 3            |
      | 1                   | 2            |

  Rule: repeated failed pairing windows lock pairing receiver-wide (docs/protocol.md §2.4 "Back-off", ADR-006).
    Wrong proofs are counted receiver-wide: a window that ends early (PIN timeout, BYE, disconnect, protocol
    error) keeps its wrong proofs, and the next window starts with only the attempts that are left. Every 3rd
    wrong proof is a failure (BYE pairing_failed, the carried count goes back to 0). After the n-th consecutive
    failure no new pairing window opens for min(30 s · 2^(n−1), 15 min) from that failure, and exactly at the
    end of the lock it is still locked. While locked, an untrusted HELLO gets BYE pairing_failed and is closed:
    no HELLO_ACK, no PIN. A HELLO with a valid pairing token is never affected. Both counts reset on a
    successful pairing and when the last wrong proof is more than 1 h old.

  # The earlier windows fail 20 minutes apart: longer than the 15 min cap, so each of them can open, and
  # shorter than 1 h, so the count never resets on its own. Every HELLO comes on a fresh connection.
  @protocol-2.4
  Scenario Outline: the n-th consecutive failed window locks pairing for min(30 s · 2^(n−1), 15 min)
    Given <failures> pairing windows have failed in a row, 20 minutes apart
    When an unpaired sender says HELLO <elapsed> ms after the last failure
    Then pairing is <outcome>

    Examples: 30 s, doubling with every further failure; exactly at the end of the lock is still locked
      | failures | elapsed | outcome |
      | 1        | 0       | refused |
      | 1        | 29999   | refused |
      | 1        | 30000   | refused |
      | 1        | 30001   | offered |
      | 2        | 30001   | refused |
      | 2        | 60000   | refused |
      | 2        | 60001   | offered |
      | 3        | 120000  | refused |
      | 3        | 120001  | offered |
      | 4        | 240000  | refused |
      | 4        | 240001  | offered |
      | 5        | 480000  | refused |
      | 5        | 480001  | offered |

    Examples: capped at 15 min from the 6th failure on (30 s · 2^5 would be 16 min)
      | failures | elapsed | outcome |
      | 6        | 900000  | refused |
      | 6        | 900001  | offered |
      | 7        | 900000  | refused |
      | 7        | 900001  | offered |

  @protocol-2.4
  Scenario: a HELLO refused during the lock neither counts as a failure nor extends the lock
    Given 1 pairing window has failed in a row, 20 minutes apart
    When an unpaired sender says HELLO 10000 ms after the last failure
    Then pairing is refused
    When an unpaired sender says HELLO 30001 ms after the last failure
    Then pairing is offered
    When that pairing window fails as well
    Then pairing stays locked for 60000 ms after the last failure

  @protocol-2.4
  Scenario Outline: a pairing window that ends early with no wrong proof is not a failure
    Given 1 pairing window has failed in a row, 20 minutes apart
    And an unpaired sender says HELLO 30001 ms after the last failure
    When that pairing window ends because <ending>
    And an unpaired sender says HELLO right away
    Then pairing is offered
    When that pairing window fails as well
    Then pairing stays locked for 60000 ms after the last failure

    Examples: timeout, goodbye, a dropped connection and a protocol error
      | ending                             |
      | the PIN wait times out             |
      | the sender says BYE                |
      | the sender disconnects             |
      | the sender sends a malformed frame |

  # ADR-006 amendment: 2 wrong proofs, hang up, reconnect, repeat must not give unlimited guesses.
  @protocol-2.4
  Scenario Outline: wrong proofs of a window that ends early carry over, so the 3rd one fails and locks
    Given an unpaired sender says HELLO at time 0 ms
    And it enters 2 wrong PINs
    And that pairing window ends because <ending>
    When an unpaired sender says HELLO right away
    Then pairing is offered
    When it enters 1 wrong PIN
    Then pairing fails with attemptsLeft 0
    And pairing stays locked for 30000 ms after the last failure

    Examples: every way a window can end early keeps its wrong proofs
      | ending                             |
      | the PIN wait times out             |
      | the sender says BYE                |
      | the sender disconnects             |
      | the sender sends a malformed frame |

  @protocol-2.4
  Scenario Outline: the next window starts with only the attempts that are left
    Given an unpaired sender says HELLO at time 0 ms
    And it enters <before> wrong PINs
    And that pairing window ends because the sender disconnects
    When an unpaired sender says HELLO right away
    And it enters 1 wrong PIN
    Then PAIR_RESULT ok false reports attemptsLeft <left>

    Examples: a window with no wrong proof costs nothing; 1 wrong proof costs one attempt of the next window
      | before | left |
      | 0      | 2    |
      | 1      | 1    |

  @protocol-2.4
  Scenario: one wrong proof in each of three windows is a failure
    Given an unpaired sender says HELLO at time 0 ms
    And it enters 1 wrong PIN
    And that pairing window ends because the sender disconnects
    And an unpaired sender says HELLO right away
    And it enters 1 wrong PIN
    And that pairing window ends because the sender says BYE
    When an unpaired sender says HELLO right away
    And it enters 1 wrong PIN
    Then pairing fails with attemptsLeft 0
    And pairing stays locked for 30000 ms after the last failure

  @protocol-2.4
  Scenario: a successful pairing reports the carried attempts and clears the carried wrong proofs
    Given an unpaired sender says HELLO at time 0 ms
    And it enters 1 wrong PIN
    And that pairing window ends because the sender disconnects
    And an unpaired sender says HELLO right away
    When PAIR_CONFIRM with a correct proof is received occurs
    Then attemptsLeft is 2
    When BYE with reason user is received occurs
    And an unpaired sender says HELLO right away
    And it enters 2 wrong PINs
    Then PAIR_RESULT ok false reports attemptsLeft 1

  @protocol-2.4
  Scenario Outline: carried wrong proofs are forgotten when the last one is more than 1 h old
    Given an unpaired sender says HELLO at time 0 ms
    And it enters 2 wrong PINs
    And that pairing window ends because the sender disconnects
    When an unpaired sender says HELLO at time <at> ms
    And it enters 1 wrong PIN
    Then <outcome>

    Examples: exactly 1 h still counts
      | at      | outcome                                   |
      | 3600000 | pairing fails with attemptsLeft 0         |
      | 3600001 | PAIR_RESULT ok false reports attemptsLeft 2 |

  # The 1 h is counted from the last wrong proof, not from the last failure.
  @protocol-2.4
  Scenario Outline: a wrong proof after a failure keeps the failure count alive for another hour
    Given 1 pairing window has failed in a row, 20 minutes apart
    And an unpaired sender says HELLO 3000000 ms after the last failure
    And it enters 1 wrong PIN
    And that pairing window ends because the sender disconnects
    When an unpaired sender says HELLO <at> ms after the last failure
    And that pairing window fails as well
    Then pairing stays locked for <lock> ms after the last failure

    Examples: 2nd failure (1 min) while the last wrong proof is at most 1 h old; afterwards both counts start over
      | at      | lock  |
      | 6600000 | 60000 |
      | 6600001 | 30000 |

  @protocol-2.4
  Scenario Outline: a successful pairing resets the count
    Given <failures> pairing windows have failed in a row, 20 minutes apart
    And an unpaired sender says HELLO 1200000 ms after the last failure
    When it pairs with the correct PIN after <wrong> wrong PINs
    And BYE with reason user is received occurs
    And an unpaired sender says HELLO right away
    And that pairing window fails as well
    Then pairing stays locked for 30000 ms after the last failure

    Examples: success on the first try, and after 2 wrong PINs in the same window
      | failures | wrong |
      | 1        | 0     |
      | 3        | 2     |

  @protocol-2.4
  Scenario Outline: the count resets when the last failure is more than 1 h old
    Given 2 pairing windows have failed in a row, 20 minutes apart
    When an unpaired sender says HELLO <gap> ms after the last failure
    And that pairing window fails as well
    Then pairing stays locked for <lock> ms after the last failure

    Examples: exactly 1 h still counts (3rd failure: 2 min); 1 ms later the count starts over (30 s)
      | gap     | lock   |
      | 3600000 | 120000 |
      | 3600001 | 30000  |

  @protocol-2.4
  Scenario Outline: a HELLO with a valid pairing token is never locked out
    Given 1 pairing window has failed in a row, 20 minutes apart
    When <sender> says HELLO <elapsed> ms after the last failure
    Then <outcome>

    Examples: only a token the receiver issued gets past the lock
      | sender                                      | elapsed | outcome                            |
      | a paired sender with its valid pairingToken | 0       | the sender is connected without a PIN |
      | a paired sender with its valid pairingToken | 30000   | the sender is connected without a PIN |
      | a paired sender with a wrong pairingToken   | 0       | pairing is refused                 |
      | a paired sender with a wrong pairingToken   | 30001   | pairing is offered                 |
      | a sender speaking another protocol version  | 0       | the effect is HELLO_ACK version_mismatch and BYE are sent |

  @protocol-2.4
  Scenario: a paired sender connecting during the lock does not lift it
    Given 1 pairing window has failed in a row, 20 minutes apart
    When a paired sender with its valid pairingToken says HELLO 0 ms after the last failure
    And BYE with reason user is received occurs
    Then pairing stays locked for 30000 ms after the last failure

  Rule: the receiver accepts one active session; a sender that connects while another is active waits up to
    500 ms (the reconnect grace) for the active one to leave, and only then is turned away as busy
    (docs/protocol.md §2.3). A Mac that hangs up and reconnects at once sends its BYE (or FIN) first, but the
    receiver can see the new connection before it has read that goodbye; event ordering alone must not make
    the returning sender hear BYE busy.

  # The newcomer is held from the moment its TCP connection is accepted (SecondClientConnected). The receiver
  # does not read from it while it waits, so nothing it sends can reach the session until it is let in; at
  # most one sender waits at a time.
  @protocol-2.3
  Scenario Outline: a second sender still waiting when the grace has passed gets BYE busy
    Given the receiver session is in state <state> with sender A already connected
    And a client B connects at time <connectedAt> ms
    When the current time reaches <now> ms with no frame received
    Then client B <outcome>
    And the session state is still <state>

    Examples: 500 ms grace, counted from B's connection; exactly 500 ms is still in time
      | state     | connectedAt | now  | outcome                         |
      | connected | 0           | 499  | is still waiting                |
      | connected | 0           | 500  | is still waiting                |
      | connected | 0           | 501  | receives BYE with reason busy   |
      | streaming | 1000        | 1500 | is still waiting                |
      | streaming | 1000        | 1501 | receives BYE with reason busy   |
      | showingPin | 0           | 499  | is still waiting |
      | showingPin | 0           | 500  | is still waiting |
      | showingPin | 0           | 501  | receives BYE with reason busy |
      | handshaking | 0           | 499  | is still waiting |
      | handshaking | 0           | 500  | is still waiting |
      | handshaking | 0           | 501  | receives BYE with reason busy |

  @protocol-2.3
  Scenario Outline: a sender that reconnects while its previous session is ending is let in once it has ended
    Given the receiver session is in state <state> with sender A already connected
    And a client B connects at time 100 ms
    When <ending> at time <endedAt> ms
    Then client B is let in
    And the session moves to state handshaking
    When HELLO with a known pairingToken is received occurs
    Then the session moves to state connected
    And the effect is HELLO_ACK status ok is sent

    Examples: BYE or a dropped connection from A within the grace
      | state       | ending                      | endedAt |
      | connected   | sender A says BYE           | 200     |
      | streaming   | sender A says BYE           | 600     |
      | showingPin  | sender A says BYE           | 600     |
      | handshaking | sender A says BYE           | 600     |
      | connected   | sender A's connection drops | 600     |
      | streaming   | sender A's connection drops | 200     |

  @protocol-2.3
  Scenario Outline: only one sender waits; a third one is turned away at once
    Given the receiver session is in state <state> with sender A already connected
    And a client B connects at time 0 ms
    When a client C connects
    Then client C receives BYE with reason busy
    And client B is still waiting
    And the session state is still <state>

    Examples: a third sender in any active state
      | state       |
      | handshaking |
      | showingPin  |
      | connected   |
      | streaming   |

  @protocol-2.3
  Scenario: nothing reaches a waiting sender while sender A is still served
    Given the receiver session is in state connected with sender A already connected
    And a client B connects at time 0 ms
    When PING with t 77 is received
    Then PONG with t 77 is sent
    And client B is still waiting
    And the session still serves sender A

  @protocol-2.3
  Scenario Outline: the active sender's heartbeat is still enforced while a newcomer waits
    Given the receiver session is in state streaming with the last received frame at time 0 ms
    And a client B connects at time <connectedAt> ms
    When the current time reaches <now> ms with no frame received
    Then the session state is <state>
    And client B <outcome>

    Examples: A goes silent for more than 3 s while B is waiting
      | connectedAt | now  | state       | outcome          |
      | 2600        | 3000 | streaming   | is still waiting |
      | 2600        | 3001 | handshaking | is let in        |

  # T8.8, docs/protocol.md §2.3 "Same sender back": the receiver reads the waiting sender's first frame only.
  # A HELLO from the very sender the active session serves means that session is the same Mac's dead
  # connection (it came back after a network change or a sleep before the 3 s heartbeat noticed).
  @protocol-2.3
  Scenario Outline: the same sender back replaces its dead session at once
    Given the receiver session is in state <state> with sender A already connected
    And a client B connects at time 100 ms
    When client B's first frame is HELLO from the active sender at time 200 ms
    Then the old session ends without a BYE: <undone>
    And client B is let in
    And the session moves to state handshaking
    And no error is shown

    Examples: whatever the dead session was doing, it is undone and its connection closed
      | state              | undone                                         |
      | connected          | its connection is closed                       |
      | streaming          | its media is stopped and its connection closed |
      | showingPin         | its PIN is hidden and its connection closed    |
      | awaitingForeground | its connection is closed                       |

  @protocol-2.3
  Scenario Outline: the same sender back is served like any new connection
    Given the receiver session is in state <state> with sender A already connected
    And a client B connects at time 100 ms
    When client B's first frame is HELLO from the active sender at time 200 ms
    And HELLO with a known pairingToken is received occurs
    Then the session moves to state connected
    And the effect is HELLO_ACK status ok is sent

    Examples: the HELLO that was read while B waited is answered normally
      | state     |
      | connected |
      | streaming |

  @protocol-2.3
  Scenario Outline: any other first frame keeps the grace rules
    Given the receiver session is in state <state> with sender A already connected
    And a client B connects at time 100 ms
    When client B's first frame is HELLO from <who> at time 200 ms
    Then client B is still waiting
    And the session state is still <state>
    And no effect is produced
    When the current time reaches 601 ms with no frame received
    Then client B receives BYE with reason busy

    Examples: another sender, or an active session that has no sender yet
      | state       | who                 |
      | connected   | another sender      |
      | streaming   | another sender      |
      | showingPin  | another sender      |
      | handshaking | the active sender   |

  @protocol-2.3
  Scenario: a HELLO read with nobody waiting changes nothing
    Given the receiver session is in state streaming with sender A already connected
    When client B's first frame is HELLO from the active sender at time 200 ms
    Then the session state is still streaming
    And no effect is produced

  @protocol-2.3
  Scenario: a waiting sender is hung up on when the receiver stops
    Given the receiver session is in state streaming with sender A already connected
    And a client B connects at time 0 ms
    When the receiver stops
    Then the session moves to state advertising
    And client B is hung up on without a reply

  # ADR-007: leaving the app ends the active session with BYE user (receiver_presence.feature), and like
  # any end of a session it lets a waiting sender in; that sender's HELLO then meets the app hidden.
  @adr-007 @protocol-2.3
  Scenario: a waiting sender is let in when the person leaves the TV app
    Given the receiver session is in state streaming with sender A already connected
    And a client B connects at time 0 ms
    When the person leaves the TV app
    Then the effect is BYE with reason user is sent, media stopped, a waiting sender let in
    And client B is let in
    And the session moves to state handshaking
    And no error is shown

  Rule: the receiver stopping (its service ends, ADR-007; leaving the app is receiver_presence.feature)
    says goodbye to the active sender with BYE user, so it stops at once instead of waiting out the heartbeat

  @resilience
  Scenario Outline: the receiver stopping ends an active session with BYE user, undoing whatever that state started
    Given the receiver session is in state <state>
    When the receiver stops
    Then the session moves to state advertising
    And the effect is <effect>

    Examples: stopping from the handshake through streaming
      | state              | effect                                      |
      | handshaking        | BYE with reason user is sent                |
      | awaitingForeground | BYE with reason user is sent                |
      | showingPin  | BYE with reason user is sent, PIN is hidden |
      | connected   | BYE with reason user is sent                |
      | streaming   | BYE with reason user is sent, media stopped |

  Rule: any state other than showingPin returns to advertising on BYE or on a 3 s heartbeat timeout;
    the PIN wait (showingPin) is exempt from the 3 s heartbeat and instead uses its own 120 s timeout
    (docs/protocol.md §2.3 "Handshake timeout": "The wait for the PIN is exempt from timeouts.")

  @protocol-2.3
  Scenario Outline: BYE or heartbeat timeout from any connected state returns to advertising
    Given the receiver session is in state <state>
    When <event> occurs
    Then the session moves to state advertising

    Examples: BYE from every non-idle state, including while the PIN is shown
      | state              | event                            |
      | connected          | BYE with reason user is received |
      | streaming          | BYE with reason user is received |
      | handshaking        | BYE with reason user is received |
      | showingPin         | BYE with reason user is received |
      | awaitingForeground | BYE with reason user is received |

  Rule: the control connection dropping (not a BYE) also returns any active state to advertising, without sending BYE

  @protocol-2.3
  Scenario Outline: the sender disconnecting from any active state returns to advertising
    Given the receiver session is in state <state>
    When the sender disconnects
    Then the session moves to state advertising

    Examples: disconnect while connected, streaming, showing the PIN, or waiting for the app to come forward
      | state              |
      | connected          |
      | streaming          |
      | showingPin         |
      | awaitingForeground |

  Rule: STREAM_STOP ends streaming and releases the media pipeline, without ending the session

  @protocol-2.2
  Scenario: STREAM_STOP while streaming returns to connected and stops the media pipeline
    Given the receiver session is in state streaming
    When STREAM_STOP is received
    Then the session moves to state connected
    And the effect is media is stopped

  Rule: an unknown message type (docs/protocol.md §2.2) is a protocol error during the handshake but otherwise ignored

  @protocol-2.2
  Scenario Outline: an unknown message type before pairing completes ends the session with BYE protocol_error
    Given the receiver session is in state <state>
    When an unknown message type is received occurs
    Then the session moves to state advertising
    And the effect is <effect>

    Examples: unknown types are not forward-compatible before HELLO/PAIR_CONFIRM finish
      | state              | effect                                                |
      | handshaking        | BYE with reason protocol_error is sent                |
      | awaitingForeground | BYE with reason protocol_error is sent                |
      | showingPin  | BYE with reason protocol_error is sent, PIN is hidden |

  @protocol-2.2
  Scenario: an unknown message type once connected counts as heartbeat activity but has no other effect
    Given the receiver session is in state streaming with the last received frame at time 0 ms
    When an unknown message type is received at time 2500 ms
    Then the session state is streaming
    And no effect is produced
    When the current time reaches 5500 ms with no frame received
    Then the session state is streaming

  Rule: STREAM_RECONFIGURE while streaming changes the video settings in place, without leaving streaming

  @protocol-2.2
  Scenario: STREAM_RECONFIGURE while streaming updates the video settings and keeps the same audio
    Given the receiver session is in state streaming
    When STREAM_RECONFIGURE with new video settings is received
    Then the session state is streaming
    And the streamed video settings are updated
    And the streamed audio settings are unchanged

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

  Rule: each side sends PING every 1 s while connected or streaming, measured from its own last PING (docs/protocol.md §2.3 "Keepalive")

  @protocol-2.3
  Scenario Outline: the receiver sends PING once a second while the session is live
    Given the receiver session is in state streaming with the last received frame at time 0 ms
    When the current time reaches <elapsedMs> ms with no frame received
    Then <outcome>

    Examples: 999/1000/1001 ms since the last PING
      | elapsedMs | outcome            |
      | 999       | no PING is sent    |
      | 1000      | a PING is sent     |
      | 1001      | a PING is sent     |

  Rule: while streaming the receiver sends RECEIVER_REPORT once a second, measured from the stream start (docs/protocol.md §4.8)

  @protocol-2.2
  Scenario Outline: a report is due one second after the stream started
    Given the receiver session is in state streaming with the last received frame at time 0 ms
    When the current time reaches <elapsedMs> ms with no frame received
    Then <outcome>

    Examples: 999/1000/1001 ms since the stream started
      | elapsedMs | outcome                       |
      | 999       | no RECEIVER_REPORT is sent    |
      | 1000      | a RECEIVER_REPORT is sent     |
      | 1001      | a RECEIVER_REPORT is sent     |

  @protocol-2.2
  Scenario: no report is sent outside a stream
    Given the receiver session is in state connected
    When the current time reaches 1000 ms with no frame received
    Then no RECEIVER_REPORT is sent

  Rule: the video path's keyframe requests reach the sender only while streaming (docs/protocol.md §4.3, §4.9)

  @protocol-4.3
  Scenario Outline: the video path asks for a keyframe
    Given the receiver session is in state <state>
    When the video path asks for a keyframe occurs
    Then <outcome>

    Examples: a request outside a stream has nothing to ask of
      | state     | outcome                     |
      | streaming | a KEYFRAME_REQUEST is sent  |
      | connected | no effect is produced       |

  Rule: a PING from the sender is answered by a PONG echoing the same t, in every active state (docs/protocol.md §2.3 "Keepalive")

  @protocol-2.3
  Scenario Outline: PING is answered with PONG in every active state, including while the PIN is shown
    Given the receiver session is in state <state>
    When PING with t <t> is received
    Then PONG with t <t> is sent

    Examples: handshaking, showingPin, connected and streaming all answer PING
      | state       | t     |
      | handshaking | 12345 |
      | showingPin  | 12345 |
      | connected   | 12345 |
      | streaming   | 12345 |

  Rule: a PING received before HELLO does not extend the 5 s handshake deadline (docs/protocol.md §2.3 "Handshake timeout")

  @protocol-2.3
  Scenario: a PING before HELLO does not push back the handshake deadline
    Given the receiver session is in state handshaking since time 0 ms
    When PING with t 4000 is received at time 4000 ms
    And the current time reaches 5001 ms with no HELLO received
    Then the session state is advertising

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

  Rule: the PIN wait is exempt from the 3 s heartbeat and 5 s handshake timeouts but still ends after 120 s
    (docs/protocol.md §2.3 "Handshake timeout": "The wait for the PIN is exempt from timeouts. It lasts up to 120 s.")

  @protocol-2.3
  Scenario Outline: PIN wait timeout at exactly 120 s and one tick either side
    Given the receiver session is in state showingPin with attemptsLeft 3
    When the current time reaches <elapsedMs> ms with no frame received
    Then the session state is <state>

    Examples: 119999/120000/120001 ms boundary
      | elapsedMs | state       |
      | 119999    | showingPin  |
      | 120000    | showingPin  |
      | 120001    | advertising |

  @protocol-2.3
  Scenario: the PIN wait timeout hides the PIN and sends BYE timeout
    Given the receiver session is in state showingPin with attemptsLeft 3
    When the current time reaches 120001 ms with no frame received
    Then the effect is BYE with reason timeout is sent
    And the PIN is hidden
