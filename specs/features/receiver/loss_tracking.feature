Feature: Loss tracking
  docs/protocol.md §4.4 "Loss accounting": sequence gaps are computed modulo 2^16 per stream;
  a packet more than 32768 behind the highest sequence seen is treated as a wrap-around, not a reordered packet.

  Rule: lost is the count of sequence numbers skipped as the highest sequence seen advances

  @protocol-4.4
  Scenario Outline: sequence gaps accumulate lost packets, including across the u16 wrap
    Given a loss tracker for the video stream
    When packets with sequence <sequences> arrive in order
    Then lost count is <lost>
    And received count is <received>

    Examples: contiguous and gapped sequences
      | sequences              | lost | received |
      | 0,1,2                  | 0    | 3        |
      | 0,2                    | 1    | 2        |
      | 0,1,2,3,4              | 0    | 5        |

    Examples: sequence wraps from 65535 to 0
      | sequences              | lost | received |
      | 65534,65535,0,1        | 0    | 4        |
      | 65535,0                | 0    | 2        |
      | 65534,0                | 1    | 2        |

  Rule: a reordered packet that arrives within the window is received, not treated as a second loss event

  @protocol-4.4
  Scenario Outline: a reordered packet fills part of an already-counted gap without double counting
    Given a loss tracker for the video stream
    And packets with sequence 0,2 have arrived in that order
    When a packet with sequence <sequence> arrives
    Then lost count is <lost>
    And received count is <received>

    Examples: late arrival of the skipped sequence number
      | sequence | lost | received |
      | 1        | 1    | 3        |
      | 5        | 3    | 3        |

  Rule: a packet more than 32768 behind the highest sequence seen is a wrap-around, not a reorder

  @protocol-4.4
  Scenario Outline: the 32768 boundary decides wrap-around vs. in-window reorder
    Given a loss tracker for the video stream
    And a packet with sequence 40000 has arrived
    When a packet with sequence <sequence> arrives
    Then the highest sequence seen is <highestAfter>

    Examples: 32768/32769 behind boundary
      | sequence | highestAfter | reason                                            |
      | 7231     | 7231         | 32769 behind: more than 32768, treated as wrap-around, becomes the new highest |
      | 7232     | 40000        | exactly 32768 behind: not more than 32768, treated as an in-window reorder     |
      | 7233     | 40000        | 32767 behind: in-window reorder                                               |

  Rule: a duplicate of a packet already received is not counted as received again

  @protocol-4.4
  Scenario Outline: duplicates are ignored, whether they repeat the newest or an older packet
    Given a loss tracker for the video stream
    When packets with sequence <sequences> arrive in order
    Then received count is <received>
    And lost count is <lost>

    Examples: repeated sequence numbers inside the reorder window
      | sequences            | received | lost | note                                                  |
      | 0,0                  | 1        | 0    | repeat of the newest packet                           |
      | 0,1,1,2              | 3        | 0    | repeat in the middle of a contiguous run              |
      | 0,2,0                | 2        | 1    | repeat of an older packet                             |
      | 0,2,1,1              | 3        | 1    | a gap filled late, then repeated                      |
      | 65535,0,65535        | 2        | 0    | repeat across the u16 wrap                            |

    Examples: a sequence number reused one full lap later is a new packet
      | sequences                 | received | lost  | note                                                        |
      | 0,30000,60000,0           | 4        | 65533 | 0 again after the ring went round is fresh, not a repeat    |
      | 100,30000,60000,200,100   | 5        | 65633 | 100 was skipped in the latest lap, so its late arrival is fresh |

  Rule: each RECEIVER_REPORT counts only what arrived since the previous report

  @protocol-2.2
  Scenario Outline: taking a report starts the next one from zero but keeps the sequence history
    Given a loss tracker for the video stream
    And packets with sequence <before> have arrived in that order
    When a receiver report is taken
    And packets with sequence <after> arrive in order
    Then the report has received <firstReceived> and lost <firstLost>
    And the next report has received <received> and lost <lost>

    Examples: counts restart at every report
      | before | after | firstReceived | firstLost | received | lost | note                                                       |
      | 0,1,2  | 3,4   | 3             | 0         | 2        | 0    | received restarts from zero                                |
      | 0,2    | 3     | 2             | 1         | 1        | 0    | lost restarts from zero                                    |
      | 0,1,2  | 4     | 3             | 0         | 1        | 1    | a gap across the boundary is counted once, in the new report |
      | 0,2    | 1     | 2             | 1         | 1        | 0    | a late fill is received now; its loss stays in the old one |
      | 0,1    | 1     | 2             | 0         | 0        | 0    | a duplicate across the boundary is still a duplicate       |
      | 0,1    |       | 2             | 0         | 0        | 0    | an idle interval reports nothing                           |
