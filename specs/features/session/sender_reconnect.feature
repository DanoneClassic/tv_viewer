Feature: Sender reconnect after a lost session
  docs/architecture.md "Resilience (T7.3)": a live session (ready or streaming) to a TV that issued
  this Mac a pairing token, and that ends for a reason the user did not cause, is retried with the
  token only (a retry never shows a PIN prompt):
    ready | streaming -lost-> reconnecting{waiting -due-> connecting -tcp ok-> handshaking} -ack ok-> ready
  Attempts come 0.5 s after the loss, then 1, 2, 4, 8 s after each failed attempt, then every 10 s,
  while they are due within 2 minutes of the loss. Times are the session clock in ms, the loss at 0.

  Rule: the attempt schedule backs off to every 10 s and ends after 2 minutes

  @resilience
  Scenario Outline: when each attempt is due if every attempt fails at once
    Given a streaming session to a paired TV was lost at 0 ms
    When every attempt fails the moment it starts
    Then attempt <attempt> is due at <dueMs> ms

    Examples: 15 attempts fit into the 2 minutes, the 16th does not
      | attempt | dueMs  |
      | 1       | 500    |
      | 2       | 1500   |
      | 3       | 3500   |
      | 4       | 7500   |
      | 5       | 15500  |
      | 6       | 25500  |
      | 7       | 35500  |
      | 8       | 45500  |
      | 9       | 55500  |
      | 10      | 65500  |
      | 11      | 75500  |
      | 12      | 85500  |
      | 13      | 95500  |
      | 14      | 105500 |
      | 15      | 115500 |
      | 16      | none   |

  @resilience
  Scenario Outline: an attempt due exactly at the end of the window still runs
    Given a retry that began at 0 ms with 9 failed attempts
    When the last attempt fails at <failedAtMs> ms
    Then the next attempt is <next>

    Examples: 120000 ms is in, 120001 ms is out
      | failedAtMs | next          |
      | 110000     | due at 120000 |
      | 110001     | none          |

  Rule: only losses nobody chose are retried; a verdict about this Mac, or the person at the TV leaving, is not

  @resilience
  Scenario Outline: which ends of a live session start a retry
    Given a live session to a paired TV
    When the session ends by <loss>
    Then a retry is started: <retried>

    Examples: the TV went away or the path changed
      | loss                       | retried |
      | heartbeat timeout          | yes     |
      | connection dropped         | yes     |
      | network change             | yes     |
      | BYE with reason timeout    | yes     |
      | BYE with reason protocol_error | yes |

    Examples: the person at the TV left the app (ADR-007: BYE user is a choice, not a loss)
      | loss                            | retried |
      | BYE with reason user            | no      |

    Examples: an answer about this Mac, or this Mac's own failure
      | loss                            | retried |
      | BYE with reason busy            | no      |
      | BYE with reason version_mismatch | no     |
      | BYE with reason pairing_failed  | no      |
      | mirroring failure               | no      |
      | malformed frame                 | no      |

  Rule: what the TV answers an attempt decides whether the retry goes on

  @resilience
  Scenario Outline: the answer to an attempt's HELLO
    Given a retry whose attempt sent HELLO with the pairing token at 500 ms
    When <answer> arrives at 1000 ms
    Then the session moves to state <nextState>
    And the effects are <effects>

    Examples: the TV takes the Mac back
      | answer                          | nextState | effects |
      | HELLO_ACK with status ok        | ready     | none    |

    Examples: a failed attempt waits for the next (busy: the TV still holds the lost session until its heartbeat ends)
      | answer                          | nextState               | effects                 |
      | BYE with reason busy            | reconnecting(waiting)   | the connection is closed |
      | BYE with reason user            | reconnecting(waiting)   | the connection is closed |
      | BYE with reason timeout         | reconnecting(waiting)   | the connection is closed |
      | BYE with reason protocol_error  | reconnecting(waiting)   | the connection is closed |
      | the connection drops            | reconnecting(waiting)   | none                    |

    Examples: the retry ends, never with a PIN prompt
      | answer                                | nextState                | effects                                        |
      | HELLO_ACK with status pairing_required | idle                    | BYE user is sent, the connection is closed      |
      | HELLO_ACK with status version_mismatch | failed(version_mismatch) | BYE version_mismatch is sent, the connection is closed, an error is shown |
      | BYE with reason version_mismatch       | failed(version_mismatch) | the connection is closed, an error is shown     |
      | BYE with reason pairing_failed         | failed(pairing_failed)   | the connection is closed, an error is shown     |

  Rule: an attempt whose connection never opens is given up after 5 s (T8.6: a Bonjour name that no longer resolves reports no error, and TCP's own timeout does not cover resolution)

  @resilience
  Scenario Outline: an attempt still opening its connection
    Given a retry whose attempt opened its connection at 500 ms
    When the connection is still not open <afterMs> ms later
    Then the session moves to state <nextState>
    And the effects are <effects>
    And the next attempt is <next>

    Examples: 5000 ms is still in time, 5001 ms is not
      | afterMs | nextState                | effects                  | next          |
      | 5000    | reconnecting(connecting) | none                     | not scheduled |
      | 5001    | reconnecting(waiting)    | the connection is closed | due at 6501   |

  Rule: sleep says BYE at once; a stream comes back after the wake

  @resilience
  Scenario Outline: sleep and wake
    Given the sender session is in state <state> with a paired TV
    When <event> occurs
    Then the session moves to state <nextState>

    Examples: going to sleep
      | state                 | event                 | nextState             |
      | streaming             | the Mac goes to sleep | reconnecting(asleep)  |
      | ready                 | the Mac goes to sleep | idle                  |
      | reconnecting(waiting) | the Mac goes to sleep | reconnecting(asleep)  |

    Examples: waking up, with a fresh 2 minute window
      | state                 | event                 | nextState             |
      | reconnecting(asleep)  | the Mac wakes up      | reconnecting(waiting) |
      | reconnecting(asleep)  | 60 s pass             | reconnecting(asleep)  |
      | streaming             | the Mac wakes up      | streaming             |

  Rule: a new network path is a change only once it has held for 1 s

  @resilience
  Scenario Outline: the path monitor's updates and the 1 s debounce
    Given the path monitor reported <paths>
    When the session checks at <checkMs> ms
    Then a network change is seen: <changed>

    # Each path is "time:interfaces" with interfaces joined by "+" in preference order, "off" when unsatisfied.
    Examples: settling
      | paths                     | checkMs | changed |
      | 0:en0                     | 5000    | no      |
      | 0:en0 100:en1             | 1099    | no      |
      | 0:en0 100:en1             | 1100    | yes     |
      | 0:en0 100:en1 500:en0     | 1100    | no      |
      | 0:en0 100:off 800:en1     | 1100    | no      |
      | 0:en0 100:off 800:en1     | 1800    | yes     |
      | 0:en0 100:en1 900:en1     | 1100    | yes     |
      | 0:en0+en1 100:en1+en0     | 1100    | yes     |
