Feature: Audio jitter buffer
  docs/protocol.md §4.6 "Audio jitter buffer": target depth 40 ms, playback starts once 40 ms is
  buffered; if depth > 120 ms, drop the oldest packets until back at 40 ms (catch-up); on underrun,
  play silence and re-buffer.

  Rule: playback starts once the buffered depth reaches the 40 ms target, not before

  @protocol-4.6
  Scenario Outline: playback start threshold at 40 ms
    Given an audio jitter buffer with target depth 40 ms
    When buffered depth reaches <depthMs> ms
    Then playback is <state>

    Examples: 35/40/45 ms boundary
      | depthMs | state                         |
      | 35      | not started, still buffering  |
      | 40      | started                       |
      | 45      | started                       |

  Rule: depth exceeding 120 ms triggers catch-up, dropping the oldest packets back down to 40 ms

  @protocol-4.6
  Scenario Outline: catch-up threshold at 120 ms
    Given an audio jitter buffer that is playing
    When buffered depth reaches <depthMs> ms
    Then catch-up is triggered: <triggered>
    And the resulting depth is <resultDepthMs> ms

    Examples: 115/120/125 ms boundary
      | depthMs | triggered | resultDepthMs |
      | 115     | no        | 115           |
      | 120     | no        | 120           |
      | 125     | yes       | 40            |

  Rule: an underrun plays silence and re-buffers, requiring the 40 ms threshold again before resuming

  @protocol-4.6
  Scenario Outline: after an underrun, output stays silent until the buffer reaches 40 ms again
    Given an audio jitter buffer that is playing
    And the buffer has underrun to 0 ms depth
    When buffered depth reaches <depthMs> ms
    Then audio output is <output>

    Examples: rebuffer threshold matches the initial 40 ms start threshold
      | depthMs | output   |
      | 35      | silence  |
      | 40      | resumed  |
      | 45      | resumed  |

  Rule: until playback has started, the player is given silence and the buffered packets are kept

  @protocol-4.6
  Scenario Outline: a pull before the 40 ms start threshold plays silence without draining the buffer
    Given an audio jitter buffer with target depth 40 ms
    And buffered depth reaches <depthMs> ms
    When the player pulls the next packet
    Then the player gets <result>
    And the resulting depth is <resultDepthMs> ms

    Examples: 35/40 ms boundary
      | depthMs | result   | resultDepthMs |
      | 35      | silence  | 35            |
      | 40      | a packet | 35            |
