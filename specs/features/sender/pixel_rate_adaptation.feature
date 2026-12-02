Feature: Pixel-rate adaptation
  docs/protocol.md §5.1 "Pixel-rate adaptation": a receiver that cannot keep up gets fewer pixels a second.
  The sender judges every RECEIVER_REPORT (one a second, the first at 1 s) and steps one rung down the
  ladder when the receiver is overloaded. Lists in a cell are comma-separated, one value per report;
  "none" means an empty list. Rung cells read <width>x<height>@<fps>:<bitrate in bit/s>, joined by " > ".

  Rule: lateFrames above 0 in at least 3 of the last 5 reports is an overload

  @protocol-5.1
  Scenario Outline: late frames in the last five reports decide the overload
    Given an overload detector with no hold-off
    When reports arrive one a second with lateFrames <lateFrames>
    Then the receiver is reported overloaded after the reports numbered <overloadedAfter>

    Examples: 3 of the last 5 reports is an overload, 2 of 5 is not
      | lateFrames    | overloadedAfter |
      | 1,1,1         | 3               |
      | 1,0,1,0,1     | 5               |
      | 1,1,0,0,0,0   | none            |
      | 0,3,0,5,0,0,1 | none            |
      | 1,0,0,0,0,1,1 | none            |
      | 0,0,0,0,0,0,0 | none            |

  Rule: decodeMs of at least twice the stream's best for 3 reports in a row is an overload

  @protocol-5.1
  Scenario Outline: a streak of slow decodes decides the overload
    Given an overload detector with no hold-off
    When reports arrive one a second with decodeMs <decodeMs>
    Then the receiver is reported overloaded after the reports numbered <overloadedAfter>

    Examples: 20 against a best of 10 is twice as slow, 19 is not, and 2 slow reports in a row are not enough
      | decodeMs             | overloadedAfter |
      | 10,19,19,19,19       | none            |
      | 10,20,20,20          | 4               |
      | 10,20,20,10,20,20    | none            |
      | 10,20,20,15,20,20,20 | 7               |

    Examples: the best is the lowest decodeMs seen so far, even when it comes late
      | decodeMs         | overloadedAfter |
      | 20,10,20,20,20   | 5               |

    Examples: a report with decodeMs 0 breaks the streak and is not a best
      | decodeMs         | overloadedAfter |
      | 10,20,20,0,20,20 | none            |
      | 0,10,20,20,20    | 5               |

  Rule: a report that received nothing does not set the stream's best decodeMs

  @protocol-5.1
  Scenario Outline: the best decodeMs counts only reports that received video
    Given an overload detector with no hold-off
    When a report with received 0 and decodeMs <emptyDecodeMs> arrives
    And reports with received 100 arrive one a second with decodeMs <decodeMs>
    Then the receiver is reported overloaded after the reports numbered <overloadedAfter>

    Examples: a best of 5 from an empty report would make 10 look twice as slow
      | emptyDecodeMs | decodeMs    | overloadedAfter |
      | 5             | 10,10,10,10 | none            |

  Rule: no step is asked for before the 10 s hold-off ends

  @protocol-5.1
  Scenario Outline: the hold-off boundary
    Given an overload detector held off until 10000 ms
    And 2 reports with lateFrames 2 arrived at <atMs> minus 2000 ms and <atMs> minus 1000 ms
    When a report with lateFrames 2 arrives at <atMs> ms
    Then the receiver is overloaded: <overloaded>

    Examples: now - lastStep must reach 10 s
      | atMs  | overloaded |
      | 9900  | false      |
      | 10000 | true       |

  Rule: each rung is lower in pixel rate, at most two, and its bitrate scales with the pixel rate but not below 2 Mbps

  @protocol-5.1
  Scenario Outline: the ladder below the negotiated stream
    Given a TV display of <tvWidth>x<tvHeight>
    And a negotiated stream of <streamWidth>x<streamHeight>@<streamFps> with a profile max of <maxBitrate> bit/s
    When the pixel-rate ladder is built
    Then the rungs are <rungs>

    Examples: 1080p60 steps to 1080p30 and then 720p30
      | tvWidth | tvHeight | streamWidth | streamHeight | streamFps | maxBitrate | rungs |
      | 1920    | 1080     | 1920        | 1080         | 60        | 12000000   | 1920x1080@60:12000000 > 1920x1080@30:6000000 > 1280x720@30:2666666 |

    Examples: a 30 fps stream has no first rung
      | tvWidth | tvHeight | streamWidth | streamHeight | streamFps | maxBitrate | rungs |
      | 3840    | 2160     | 3840        | 2160         | 30        | 50000000   | 3840x2160@30:12000000 > 1280x720@30:5555555 |

    Examples: a stream of 720 lines has no last rung
      | tvWidth | tvHeight | streamWidth | streamHeight | streamFps | maxBitrate | rungs |
      | 1280    | 720      | 1280        | 720          | 60        | 12000000   | 1280x720@60:12000000 > 1280x720@30:6000000 |
      | 1366    | 768      | 1280        | 718          | 60        | 12000000   | 1280x718@60:12000000 > 1280x718@30:6000000 |

    Examples: the lowest rung keeps the TV's aspect ratio with even sides
      | tvWidth | tvHeight | streamWidth | streamHeight | streamFps | maxBitrate | rungs |
      | 1920    | 1200     | 1920        | 1200         | 60        | 12000000   | 1920x1200@60:12000000 > 1920x1200@30:6000000 > 1152x720@30:2160000 |
      | 1366    | 768      | 1366        | 768          | 60        | 20000000   | 1366x768@60:12000000 > 1366x768@30:10000000 > 1280x720@30:8784773 |

    Examples: a rung's bitrate never goes below the 2 Mbps floor
      | tvWidth | tvHeight | streamWidth | streamHeight | streamFps | maxBitrate | rungs |
      | 1920    | 1080     | 1920        | 1080         | 60        | 5000000    | 1920x1080@60:5000000 > 1920x1080@30:2500000 > 1280x720@30:2000000 |

  Rule: a rung starts at the lower of its ceiling and 12 Mbps

  @protocol-5.1
  Scenario Outline: a rung whose scaled ceiling is above 12 Mbps still starts at 12 Mbps
    Given a TV display of <tvWidth>x<tvHeight>
    And a negotiated stream of <streamWidth>x<streamHeight>@<streamFps> with a profile max of <maxBitrate> bit/s
    When the pixel-rate ladder is built
    Then the rungs are <rungs>
    And the rung ceilings are <ceilings>

    Examples: 4K60 at 50 Mbps has a 25 Mbps ceiling at 30 fps, but starts at 12 Mbps
      | tvWidth | tvHeight | streamWidth | streamHeight | streamFps | maxBitrate | rungs | ceilings |
      | 3840    | 2160     | 3840        | 2160         | 60        | 50000000   | 3840x2160@60:12000000 > 3840x2160@30:12000000 > 1280x720@30:2777777 | 50000000 > 25000000 > 2777777 |
