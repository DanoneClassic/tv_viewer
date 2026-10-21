Feature: Frame reassembly
  docs/protocol.md §4.1 "Reassembly", §4.2 "Freshness beats completeness", §4.5 "Stale limit"

  Rule: a frame is delivered only when all of its fragments have arrived, duplicates are ignored

  @protocol-4.1
  Scenario Outline: fragments completing a frame regardless of arrival order or duplicates
    Given a reassembler for the video stream
    When fragments <arrivals> of frame 10 with fragmentCount <count> arrive
    Then completed frames are <completed>

    Examples: order and duplicates
      | arrivals | count | completed |
      | 0        | 1     | [10]      |
      | 0,1,2    | 3     | [10]      |
      | 2,0,1    | 3     | [10]      |
      | 0,2      | 3     | []        |
      | 0,0,1    | 2     | [10]      |
      | 0,1,1    | 2     | [10]      |

  Rule: when a frame completes, every incomplete frame older than it is discarded and counted as lateFrames

  @protocol-4.2
  Scenario Outline: a newer frame completing discards older incomplete frames as late
    Given a reassembler for the video stream
    And fragments <olderArrivals> of frame <olderFrame> with fragmentCount <olderCount> have arrived
    When fragments <newerArrivals> of frame <newerFrame> with fragmentCount <newerCount> arrive
    Then completed frames are <completed>
    And lateFrames count is <lateFrames>

    Examples: freshness over completeness
      | olderFrame | olderCount | olderArrivals | newerFrame | newerCount | newerArrivals | completed | lateFrames |
      | 10         | 3          | 0             | 11         | 1          | 0             | [11]      | 1          |
      | 10         | 2          | 0,1           | 11         | 1          | 0             | [10,11]   | 0          |
      | 10         | 3          | 0,1           | 12         | 1          | 0             | [12]      | 1          |
      | 10         | 4          | 0,1,2         | 11         | 1          | 0             | [11]      | 1          |

  Rule: a frame is never held back to wait for an older, still-incomplete frame

  @protocol-4.2
  Scenario Outline: a frame is delivered as soon as it completes even while an older frame is still incomplete
    Given a reassembler for the video stream
    And fragments <olderArrivals> of frame 20 with fragmentCount 3 have arrived
    When fragments <newerArrivals> of frame 21 with fragmentCount 2 arrive
    Then completed frames are <completed>

    Examples: no head-of-line blocking
      | olderArrivals | newerArrivals | completed |
      | 0             | 0,1           | [21]      |
      | 0,1           | 0,1           | [21]      |

  Rule: frameId comparisons wrap at 2^32; a frame right after the wrap is newer than the last frame before it

  @protocol-4.2
  Scenario Outline: frameId wrap-around is treated as newer, not smaller
    Given a reassembler for the video stream
    And fragments <olderArrivals> of frame <olderFrame> with fragmentCount <olderCount> have arrived
    When fragments <newerArrivals> of frame <newerFrame> with fragmentCount <newerCount> arrive
    Then completed frames are <completed>
    And lateFrames count is <lateFrames>

    Examples: frameId wrap
      | olderFrame | olderCount | olderArrivals | newerFrame | newerCount | newerArrivals | completed | lateFrames |
      | 4294967295 | 2          | 0             | 0          | 1          | 0             | [0]       | 1          |
      | 4294967294 | 1          | 0             | 4294967295 | 1          | 0             | [4294967294,4294967295] | 0 |

  Rule: an incomplete frame that received no fragment for 100 ms (measured from its last received fragment) is discarded as stale

  @protocol-4.5
  Scenario Outline: stale-frame expiry at exactly 100 ms and one tick past it
    Given a reassembler for the video stream
    And fragment 0 of frame 5 with fragmentCount 2 arrives at time 0 ms
    When time advances to <elapsedMs> ms with no other fragments arriving
    Then frame 5 is <state>

    Examples: stale boundary 99/100/101 ms
      | elapsedMs | state                               |
      | 99        | still incomplete and not discarded  |
      | 100       | still incomplete and not discarded  |
      | 101       | discarded as stale                  |

  @protocol-4.5
  Scenario Outline: the stale clock restarts at every received fragment
    Given a reassembler for the video stream
    And fragment 0 of frame 5 with fragmentCount 3 arrives at time 0 ms
    And fragment 1 of frame 5 with fragmentCount 3 arrives at time 90 ms
    When time advances to <elapsedMs> ms with no other fragments arriving
    Then frame 5 is <state>

    Examples: 99/100/101 ms after the last fragment, 189-191 ms after the first
      | elapsedMs | state                               |
      | 189       | still incomplete and not discarded  |
      | 190       | still incomplete and not discarded  |
      | 191       | discarded as stale                  |

  @protocol-4.5
  Scenario: a large frame whose fragments keep arriving for longer than 100 ms completes
    Given a reassembler for the video stream
    When fragments of frame 5 with fragmentCount 300 arrive one per millisecond from time 0 ms
    Then completed frames are [5]

  @protocol-4.5
  Scenario Outline: a stale-discarded frame is not later completed by a late fragment
    Given a reassembler for the video stream
    And fragment 0 of frame 5 with fragmentCount 2 arrives at time 0 ms
    And time advances to 101 ms with no other fragments arriving
    When fragment 1 of frame 5 arrives at time <lateArrivalMs> ms
    Then completed frames are <completed>

    Examples: fragment after stale discard
      | lateArrivalMs | completed |
      | 150           | []        |
