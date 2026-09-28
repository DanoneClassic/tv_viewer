Feature: Decodability gate and keyframe requests
  docs/protocol.md §4.3 "Decodability": after a discarded or lost frame, P-frames are not decodable.
  The receiver drops frames until the next KEYFRAME and sends KEYFRAME_REQUEST, at most one request per 250 ms.

  Rule: after a loss, frames are dropped until a keyframe arrives; the keyframe and everything after it are decoded

  @protocol-4.3
  Scenario Outline: the gate stays closed until the next keyframe
    Given a decodability gate for the video stream
    And frame 10 was lost
    When frame <frameId> arrives with keyframe <isKeyframe>
    Then the frame is <decision>

    Examples: dropped while closed, decoded once a keyframe opens the gate
      | frameId | isKeyframe | decision |
      | 11      | false      | dropped  |
      | 12      | false      | dropped  |
      | 13      | true       | decoded  |
      | 14      | false      | dropped  |

  @protocol-4.3
  Scenario Outline: a keyframe reopens the gate for the frames after it
    Given a decodability gate for the video stream
    And frame 10 was lost
    And keyframe 13 has been decoded
    When frame <frameId> arrives with keyframe <isKeyframe>
    Then the frame is <decision>

    Examples: decoded once the gate has reopened
      | frameId | isKeyframe | decision |
      | 14      | false      | decoded  |
      | 15      | false      | decoded  |

  Rule: losing a frame while the gate is already closed keeps it closed and does not reopen it early

  @protocol-4.3
  Scenario Outline: a second loss before the keyframe leaves the gate closed
    Given a decodability gate for the video stream
    And frame 10 was lost
    And frame 11 was dropped by the gate
    When frame 12 is also lost before any keyframe arrives
    Then frame 13 with keyframe <isKeyframe> is <decision>

    Examples: still gated
      | isKeyframe | decision |
      | false      | dropped  |
      | true       | decoded  |

  Rule: a loss sends KEYFRAME_REQUEST, but no more than one request per 250 ms

  @protocol-4.3
  Scenario Outline: the first loss always sends a request
    Given a decodability gate for the video stream with no prior request
    When frame 10 is lost at time 0 ms
    Then a KEYFRAME_REQUEST is sent

    Examples: bootstrap request
      | note |
      | first loss always requests |

  @protocol-4.3
  Scenario Outline: further requests are limited to one per 250 ms, measured from the last request sent
    Given a decodability gate for the video stream
    And frame 10 was lost at time 0 ms, sending a KEYFRAME_REQUEST
    When frame 11 is also lost at time <elapsedMs> ms
    Then a KEYFRAME_REQUEST is sent again: <sentAgain>

    Examples: 249/250/251 ms boundary around the 250 ms limit
      | elapsedMs | sentAgain |
      | 249       | no        |
      | 250       | yes       |
      | 251       | yes       |
