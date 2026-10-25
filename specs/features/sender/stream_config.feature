Feature: Stream resolution negotiation
  docs/protocol.md §5.3 "Resolution": the stream has the TV's aspect ratio, so it fills the TV screen
  without bars (ADR-009). Its size is the largest rectangle of that aspect ratio that fits the smallest
  of (the TV display, the profile limit, the Mac display) on each side, with even dimensions. How the
  Mac picture gets into it (stretched whole, or centre-cropped) is a capture setting, not part of the size.

  Formula used to compute the expected values below (profile limits from §5.2 "Profiles": lowLatency
  and balanced cap at 1920x1080, quality caps at 3840x2160):
    boxW = min(tv.width,  profileLimit.width,  mac.width)
    boxH = min(tv.height, profileLimit.height, mac.height)
    if boxW * tv.height <= boxH * tv.width: width = boxW, height = boxW * tv.height / tv.width
    otherwise:                              height = boxH, width = boxH * tv.width / tv.height
    both rounded down to the nearest even number (integer arithmetic only)

  Rule: the negotiated resolution has the TV's aspect ratio, fits within the smallest of the three limits, and has even dimensions

  @protocol-5.3
  Scenario Outline: resolution negotiation examples
    Given a TV display of <tvWidth>x<tvHeight>
    And a Mac display of <macWidth>x<macHeight>
    And the profile <profile>
    When the stream resolution is negotiated
    Then the negotiated resolution is <width>x<height>

    Examples: the profile limit caps a larger Mac display and the TV aspect is kept
      | tvWidth | tvHeight | macWidth | macHeight | profile    | width | height |
      | 3840    | 2160     | 3024     | 1964      | lowLatency | 1920  | 1080   |

    Examples: a Mac display smaller than the TV is never upscaled, and its 16:10 shape becomes 16:9
      | tvWidth | tvHeight | macWidth | macHeight | profile    | width | height |
      | 1920    | 1080     | 1512     | 982       | lowLatency | 1512  | 850    |
      | 1920    | 1080     | 1280     | 800       | lowLatency | 1280  | 720    |

    Examples: a raw scaled dimension that is odd is rounded down to the nearest even number
      | tvWidth | tvHeight | macWidth | macHeight | profile    | width | height |
      | 1279    | 719      | 3000     | 2000      | lowLatency | 1278  | 718    |

    Examples: the quality profile's 4K limit lets a 4K TV pass through the Mac's own width
      | tvWidth | tvHeight | macWidth | macHeight | profile | width | height |
      | 3840    | 2160     | 3024     | 1964      | quality | 3024  | 1700   |

    Examples: a small TV caps the result even under a higher profile limit
      | tvWidth | tvHeight | macWidth | macHeight | profile  | width | height |
      | 1280    | 720      | 2560     | 1600      | balanced | 1280  | 720    |

  Rule: a stream starts at the lower of its profile's ceiling and 12 Mbps, and the ceiling stays the profile's

  @protocol-5.3
  Scenario Outline: the start bitrate is capped at 12 Mbps and the ceiling is the profile's
    Given the profile <profile>
    When the stream is negotiated
    Then the start bitrate is <startBitrate> bit/s and the ceiling is <maxBitrate> bit/s

    Examples: only a profile above 12 Mbps starts below its ceiling
      | profile    | startBitrate | maxBitrate |
      | lowLatency | 12000000     | 12000000   |
      | balanced   | 12000000     | 20000000   |
      | quality    | 12000000     | 50000000   |
