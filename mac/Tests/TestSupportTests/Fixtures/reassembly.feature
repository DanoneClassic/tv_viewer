Feature: Frame reassembly (fixture)
  # This feature file is a fixture for ExamplesTableTests only. It does not
  # represent real TV Cast behaviour and is never read by production code.

  Rule: a frame is delivered only when all of its fragments have arrived

  @slow
  Scenario Outline: fragments arriving in any order
    Given a reassembler for the video stream
    When fragments <arrivals> of frame 7 with fragmentCount <count> arrive
    Then completed frames are <completed>

    # comment inside an examples block, should be ignored
    Examples: complete, in order
      | arrivals  | count | completed |
      | 0         | 1     | [7]       |
      | 0,1,2     | 3     | [7]       |

    Examples: complete, out of order
      | arrivals  | count | completed |
      | 2,0,1     | 3     | [7]       |
      | 0,0,1     | 2     | [7]       |

    Examples: incomplete
      | arrivals  | count | completed |
      | 0,2       | 3     | []        |

  Scenario Outline: notes with an escaped pipe
    Given a note <note>
    Then it is stored verbatim

    Examples:
      | note     |
      | a \| b   |
      | plain    |

  Scenario: a free-form scenario the Swift side never reads
    Given something happens
    Then something else happens
