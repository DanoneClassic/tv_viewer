Feature: Adaptive bitrate control (AIMD)
  docs/protocol.md §5.1: if loss > 2% or lateFrames > 0, multiply bitrate by 0.8, not below 2 Mbps;
  if loss > 10%, multiply it by 0.5 instead.
  If loss is 0 for 3 reports in a row, add 1 Mbps, up to the profile max.

  Rule: loss above 2%, or any late frames, multiplicatively decreases the bitrate by 0.8x

  @protocol-5.1
  Scenario Outline: the 2% loss boundary decides whether the bitrate decreases
    Given a bitrate controller streaming at 10 Mbps on profile lowLatency
    When a RECEIVER_REPORT with loss <lossPercent>% and lateFrames <lateFrames> arrives
    Then the new bitrate is <newMbps> Mbps

    Examples: 1.9/2.0/2.1 percent boundary, and lateFrames alone
      | lossPercent | lateFrames | newMbps |
      | 1.9         | 0          | 10      |
      | 2.0         | 0          | 10      |
      | 2.1         | 0          | 8       |
      | 0           | 0          | 10      |
      | 0           | 1          | 8       |

  Rule: the decreased bitrate never drops below the 2 Mbps floor

  @protocol-5.1
  Scenario Outline: the multiplicative decrease is clamped at the 2 Mbps floor
    Given a bitrate controller streaming at <currentMbps> Mbps on profile lowLatency
    When a RECEIVER_REPORT with loss 2.1% and lateFrames 0 arrives
    Then the new bitrate is <newMbps> Mbps

    Examples: floor clamp
      | currentMbps | newMbps |
      | 2.5         | 2       |
      | 2.2         | 2       |
      | 2           | 2       |

  Rule: three consecutive loss-free reports increase the bitrate by 1 Mbps, capped at the profile max

  @protocol-5.1
  Scenario Outline: the increase fires only on the third consecutive clean report, and stays under the cap
    Given a bitrate controller streaming at <currentMbps> Mbps on profile <profile>
    When <cleanReports> consecutive RECEIVER_REPORTs with loss 0% and lateFrames 0 arrive
    Then the new bitrate is <newMbps> Mbps

    Examples: 1/2/3 consecutive clean reports
      | profile    | currentMbps | cleanReports | newMbps |
      | lowLatency | 8           | 1            | 8       |
      | lowLatency | 8           | 2            | 8       |
      | lowLatency | 8           | 3            | 9       |

    Examples: capped at the profile maximum
      | profile    | currentMbps | cleanReports | newMbps |
      | lowLatency | 12          | 3            | 12      |
      | balanced   | 19          | 3            | 20      |
      | balanced   | 20          | 3            | 20      |

  Rule: a report with non-zero loss that does not itself trigger a decrease still resets the clean-report streak

  @protocol-5.1
  Scenario Outline: an interrupting non-zero-loss report resets the consecutive-clean-report count
    Given a bitrate controller streaming at 8 Mbps on profile lowLatency
    And 2 consecutive RECEIVER_REPORTs with loss 0% and lateFrames 0 have arrived
    And a RECEIVER_REPORT with loss 0.5% and lateFrames 0 arrives
    When <followingClean> more consecutive RECEIVER_REPORTs with loss 0% and lateFrames 0 arrive
    Then the new bitrate is <newMbps> Mbps

    Examples: the streak must restart from zero after the interruption
      | followingClean | newMbps |
      | 2               | 8       |
      | 3               | 9       |

  Rule: loss above 10% halves the bitrate instead of multiplying it by 0.8

  @protocol-5.1
  Scenario Outline: the 10% loss boundary decides between the 0.8x and the 0.5x decrease
    Given a bitrate controller streaming at <currentMbps> Mbps on profile lowLatency
    When a RECEIVER_REPORT with loss <lossPercent>% and lateFrames <lateFrames> arrives
    Then the new bitrate is <newMbps> Mbps

    Examples: 10.0/10.1 percent boundary, the 2 Mbps floor and late frames with heavy loss
      | currentMbps | lossPercent | lateFrames | newMbps |
      | 10          | 10.0        | 0          | 8       |
      | 10          | 10.1        | 0          | 5       |
      | 10          | 50.0        | 0          | 5       |
      | 10          | 10.1        | 3          | 5       |
      | 10          | 2.1         | 0          | 8       |
      | 3           | 10.1        | 0          | 2       |
