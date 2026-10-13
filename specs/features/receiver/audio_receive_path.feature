Feature: Audio receive path
  The receiver's audio from one UDP datagram to the speaker (docs/protocol.md §3.1, §3.3, §4.6).
  Only well-formed audio packets reach the jitter buffer. The timestamp (the sample index, 240
  samples per 5 ms packet) keeps them in order: a duplicate or late packet is dropped, and a short
  gap is filled with silence so the audio after it still plays at its own time instead of early.
  A jump of more than 40 ms either way is a discontinuity (the sender paused or restarted its
  clock): the packet is queued as it is and the order starts over from it.

  Rule: only single-fragment audio packets carrying exactly 5 ms of PCM (960 bytes) are queued

  @protocol-3.3
  Scenario Outline: which datagrams reach the jitter buffer
    Given an audio receive path
    When a datagram arrives that is <datagram>
    Then the buffered audio depth is <depthMs> ms

    Examples:
      | datagram                                 | depthMs |
      | an audio packet with 960 bytes of PCM    | 5       |
      | an audio packet with 956 bytes of PCM    | 0       |
      | an audio packet with 964 bytes of PCM    | 0       |
      | a video packet with 960 bytes of payload | 0       |
      | an audio packet that is fragment 1 of 2  | 0       |
      | 15 bytes long                            | 0       |

  Rule: the sample index orders the audio; a gap of up to 40 ms is filled with silence

  @protocol-3.1 @protocol-4.6
  Scenario Outline: what is played after packet A and then packet B arrive
    Given an audio receive path that starts playback at once
    And audio packet A with timestamp <first> has arrived
    When audio packet B with timestamp <second> arrives
    Then the player plays <played>

    Examples: in order, duplicate, late, gaps, jumps and the u32 wrap-around
      | first      | second | played            |
      | 0          | 240    | A, B              |
      | 0          | 0      | A                 |
      | 480        | 240    | A                 |
      | 1920       | 0      | A                 |
      | 2160       | 0      | A, B              |
      | 0          | 480    | A, silence, B     |
      | 0          | 2160   | A, 8 × silence, B |
      | 0          | 2400   | A, B              |
      | 4294967056 | 0      | A, B              |
      | 4294967056 | 240    | A, silence, B     |
      | 0          | 4294967056 | A             |

  Rule: the player always gets 5 ms of PCM, silence while there is nothing to play

  @protocol-4.6
  Scenario: an empty receive path plays 5 ms of silence
    Given an audio receive path
    When the player takes the next chunk
    Then it gets 960 bytes of silence

  Rule: a dropped duplicate or late packet does not move the order; the next one is placed against the last queued packet

  @protocol-3.1 @protocol-4.6
  Scenario Outline: what is played after packets A, B and C arrive when B is dropped
    Given an audio receive path that starts playback at once
    And audio packet A with timestamp <first> has arrived
    And audio packet B with timestamp <second> has arrived
    When audio packet C with timestamp <third> arrives
    Then the player plays <played>

    Examples: B late or duplicate, C placed after A
      | first | second | third | played           |
      | 480   | 240    | 720   | A, C             |
      | 1920  | 0      | 2400  | A, silence, C    |
      | 240   | 240    | 480   | A, C             |
