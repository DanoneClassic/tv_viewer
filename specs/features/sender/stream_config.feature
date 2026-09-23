Feature: Stream resolution negotiation
  docs/protocol.md §5.3 "Resolution": the smaller of (the TV display, the Mac display, the profile
  limit), keeping the Mac aspect ratio, with even dimensions.

  Formula used to compute the expected values below (profile limits from §5.2 "Profiles": lowLatency
  and balanced cap at 1920x1080, quality caps at 3840x2160):
    limitW = min(tv.width, profileLimit.width)
    limitH = min(tv.height, profileLimit.height)
    scale  = min(limitW / mac.width, limitH / mac.height, 1.0)   // never upscale past the Mac's own resolution
    width  = floor(mac.width  * scale) rounded down to the nearest even number
    height = floor(mac.height * scale) rounded down to the nearest even number

  Rule: the negotiated resolution fits within the smallest of the three limits, keeps the Mac aspect ratio, and has even dimensions

  @protocol-5.3
  Scenario Outline: resolution negotiation examples
    Given a TV display of <tvWidth>x<tvHeight>
    And a Mac display of <macWidth>x<macHeight>
    And the profile <profile>
    When the stream resolution is negotiated
    Then the negotiated resolution is <width>x<height>

    Examples: TV caps a larger Mac display
      | tvWidth | tvHeight | macWidth | macHeight | profile    | width | height |
      | 3840    | 2160     | 3024     | 1964      | lowLatency | 1662  | 1080   |

    Examples: the Mac's own resolution is never upscaled, even when the TV and profile allow more
      | tvWidth | tvHeight | macWidth | macHeight | profile    | width | height |
      | 1920    | 1080     | 1512     | 982       | lowLatency | 1512  | 982    |

    Examples: a raw scaled dimension that is odd is rounded down to the nearest even number
      | tvWidth | tvHeight | macWidth | macHeight | profile    | width | height |
      | 1279    | 719      | 3000     | 2000      | lowLatency | 1078  | 718    |

    Examples: the quality profile's 4K limit lets a 4K TV pass through the Mac's own resolution
      | tvWidth | tvHeight | macWidth | macHeight | profile | width | height |
      | 3840    | 2160     | 3024     | 1964      | quality | 3024  | 1964   |

    Examples: a small TV caps the result even under a higher profile limit
      | tvWidth | tvHeight | macWidth | macHeight | profile  | width | height |
      | 1280    | 720      | 2560     | 1600      | balanced | 1152  | 720    |
