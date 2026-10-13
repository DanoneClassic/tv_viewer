Feature: Match the Mac display mode to the TV
  docs/architecture.md "Match TV display mode (T8.7)": when "Match TV" is on and a stream starts,
  the captured Mac display is switched to a mode with the TV's aspect ratio, so the picture fills
  the TV without bars. Among the display's modes with the TV aspect ratio (integer
  cross-multiplication, within 0.5 %) the pixel size closest to and not above min(TV display,
  profile limit) wins, so a 1080p TV gets 1920×1080 pixels at a normal UI size. Two modes with the
  same pixels differ only in how large the UI is: the one that looks larger on the Mac desktop
  (1920x1080@1x rather than 960x540@2x) is taken. Then the current refresh rate. No such mode: the
  current mode is kept and the TV letterboxes (docs/protocol.md §4.7).

  A mode is written "<points>@<scale>/<Hz>": 1440x900@2x/60 looks like 1440×900, has 2880×1800
  pixels and runs at 60 Hz. The display's current mode is the first one listed.

  Rule: the TV aspect ratio first, then the largest pixel size that fits, then the normal UI size, then the refresh rate

  @displayMode
  Scenario Outline: which mode is chosen
    Given the display offers <modes>
    And the TV display is <tv> and the profile allows <limit>
    When a stream starts with Match TV on
    Then the chosen mode is <chosen>

    Examples: a 16:10 MacBook and a 16:9 TV
      | modes                                                                     | tv        | limit     | chosen         |
      | 1440x900@2x/60 1920x1080@1x/60 960x540@2x/60 1280x720@2x/60 1600x900@2x/60 | 1920x1080 | 1920x1080 | 1920x1080@1x/60 |
      | 1440x900@2x/60 1920x1080@1x/60 960x540@2x/60 1280x720@2x/60 1600x900@2x/60 | 3840x2160 | 3840x2160 | 1600x900@2x/60 |
      | 1440x900@2x/60 1920x1080@1x/60 960x540@2x/60 1280x720@2x/60 1600x900@2x/60 | 3840x2160 | 1920x1080 | 1920x1080@1x/60 |
      | 1440x900@2x/60 1280x720@2x/60 2560x1440@1x/60                            | 3840x2160 | 3840x2160 | 2560x1440@1x/60 |
      | 1440x900@2x/60 960x540@2x/60 1280x720@1x/60                              | 1920x1080 | 1920x1080 | 960x540@2x/60   |
      | 1440x900@2x/60 1920x1080@1x/60 1280x720@1x/60                            | 1920x1080 | 1920x1080 | 1920x1080@1x/60 |

    Examples: the refresh rate breaks a tie
      | modes                                         | tv        | limit     | chosen          |
      | 1440x900@2x/50 1920x1080@1x/60 1920x1080@1x/50 | 1920x1080 | 1920x1080 | 1920x1080@1x/50 |
      | 1440x900@2x/60 1920x1080@1x/50 1920x1080@1x/60 | 1920x1080 | 1920x1080 | 1920x1080@1x/60 |

    Examples: the aspect ratio within 0.5 %
      | modes                                       | tv        | limit     | chosen          |
      | 1440x900@2x/60 1920x1080@1x/60 1920x1200@1x/60 | 2732x1536 | 3840x2160 | 1920x1080@1x/60 |
      | 800x600@1x/60 1005x1000@1x/60                | 2000x2000 | 3840x2160 | 1005x1000@1x/60 |
      | 800x600@1x/60 1006x1000@1x/60                | 2000x2000 | 3840x2160 | none            |

    Examples: nothing fits, the current mode stays
      | modes                                 | tv        | limit     | chosen |
      | 1440x900@2x/60 1920x1080@1x/60         | 1024x768  | 1920x1080 | none   |
      | 1440x900@2x/60 1920x1080@1x/60         | 1280x720  | 1920x1080 | none   |
      | 1440x900@2x/60 1920x1080@2x/60         | 1920x1080 | 1920x1080 | none   |
