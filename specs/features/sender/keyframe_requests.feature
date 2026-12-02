Feature: Sender keyframe request hold-off
  docs/protocol.md §5.4 "KEYFRAME_REQUEST": the next encoded frame is forced to be an IDR. The sender
  holds off a KEYFRAME_REQUEST that arrives within 600 ms after it sent an IDR and forces the keyframe
  when the hold-off ends; further requests inside the hold-off collapse into that one.
  Times are milliseconds of the sender's monotonic clock. The hold-off counts from the moment an IDR
  (forced or periodic) came out of the encoder. "forced at" is when the next frame becomes forced.

  Rule: a request inside the hold-off is deferred to its end; a request after it forces the next frame at once

  @protocol-5.4
  Scenario Outline: the 600 ms boundary decides between deferring and forcing at once
    Given the sender emitted an IDR at <idrAtMs> ms
    When a KEYFRAME_REQUEST arrives at <requestAtMs> ms
    Then the request is <outcome>
    And the next frame is forced at <forcedAtMs> ms

    Examples: 599/600 boundary
      | idrAtMs | requestAtMs | outcome  | forcedAtMs |
      | 1000    | 1000        | deferred | 1600       |
      | 1000    | 1001        | deferred | 1600       |
      | 1000    | 1599        | deferred | 1600       |
      | 1000    | 1600        | now      | 1600       |
      | 1000    | 1601        | now      | 1601       |
      | 1000    | 60000       | now      | 60000      |

  Rule: only an IDR restarts the hold-off

  @protocol-5.4
  Scenario Outline: a P-frame does not restart the hold-off, a periodic IDR does
    Given the sender emitted an IDR at 0 ms
    And the encoder emitted a <frameKind> frame at <frameAtMs> ms
    When a KEYFRAME_REQUEST arrives at <requestAtMs> ms
    Then the request is <outcome>
    And the next frame is forced at <forcedAtMs> ms

    Examples: P-frame versus periodic IDR
      | frameKind | frameAtMs | requestAtMs | outcome  | forcedAtMs |
      | P         | 500       | 700         | now      | 700        |
      | IDR       | 500       | 700         | deferred | 1100       |
      | IDR       | 500       | 1100        | now      | 1100       |

  Rule: requests inside one hold-off collapse into one forced IDR

  @protocol-5.4
  Scenario Outline: several requests inside the hold-off force exactly one IDR at its end
    Given the sender emitted an IDR at 0 ms
    When KEYFRAME_REQUESTs arrive at <requestsAtMs> ms
    Then exactly <forcedIDRs> IDR is forced, at <forcedAtMs> ms

    Examples: one, two and three requests
      | requestsAtMs  | forcedIDRs | forcedAtMs |
      | [100]         | 1          | 600        |
      | [100,300]     | 1          | 600        |
      | [100,300,599] | 1          | 600        |

  Rule: the deferred keyframe needs no new captured frame

  @protocol-5.4
  Scenario Outline: at the end of the hold-off the latest captured frame is encoded as the IDR
    Given the sender emitted frame 1 as an IDR at 0 ms
    And a KEYFRAME_REQUEST arrived at 100 ms
    When frames <capturedDuringHoldOff> are captured during the hold-off
    And the hold-off ends at 600 ms
    Then frame <forcedFrame> is encoded as the forced IDR

    Examples: a static screen and a changing one
      | capturedDuringHoldOff | forcedFrame |
      | []                    | 1           |
      | [2]                   | 2           |
      | [2,3]                 | 3           |
