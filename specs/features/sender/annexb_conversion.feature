Feature: AVCC to Annex-B conversion
  docs/protocol.md §3.2 "Video payload": the wire carries H.264 Annex-B (00 00 00 01 start codes) and
  keyframes carry SPS and PPS before the IDR. VideoToolbox emits AVCC (each NAL preceded by a big-endian
  length field of 1..4 bytes). Byte-exact vectors: specs/vectors/annexb.json. All values below are hex.

  Rule: every NAL gets a 00000001 start code in place of its length field, in order

  @protocol-3.2
  Scenario Outline: length fields become start codes
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with no parameter sets
    Then the Annex-B output is <annexb>

    Examples: one NAL, several NALs, empty
      | size | avcc                 | annexb                     |
      |  4   |                      |                            |
      |  4   | 00000003 65aabb      | 00000001 65aabb            |
      |  4   | 00000002 4101 00000001 06 | 00000001 4101 00000001 06 |

  Rule: the length field is big-endian and 1, 2, 3 or 4 bytes wide; any other width is rejected before any data is read

  @protocol-3.2
  Scenario Outline: length field width
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with no parameter sets
    Then the result is <result>

    Examples: widths 0..5 (0 and 5 are the boundaries just outside 1..4)
      | size | avcc            | result                      |
      |  0   | 0000000141      | error unsupported_length_size |
      |  1   | 0141            | 00000001 41                 |
      |  2   | 000141          | 00000001 41                 |
      |  3   | 00000141        | 00000001 41                 |
      |  4   | 0000000141      | 00000001 41                 |
      |  5   | 0000000141      | error unsupported_length_size |
      | -1   | 0000000141      | error unsupported_length_size |
      |  0   |                 | error unsupported_length_size |

  # Multi-byte big-endian values (255 with size 1, 256 with size 2, 258 with size 4) are pinned
  # byte-exact in specs/vectors/annexb.json.

  Rule: parameter sets (SPS, PPS in order) are written before all NALs, each behind a start code

  @protocol-3.2
  Scenario Outline: keyframe parameter sets
    Given a length field size of 4
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the Annex-B output is <annexb>

    Examples: both, one, none, sets without NALs
      | avcc             | sets        | annexb                                       |
      | 000000026509     | 670102,6803 | 00000001 670102 00000001 6803 00000001 6509  |
      | 0000000165       | 670102      | 00000001 670102 00000001 65                  |
      | 000000024101     |             | 00000001 4101                                |
      |                  | 670102,6803 | 00000001 670102 00000001 6803                |

  Rule: a zero-length NAL becomes a bare start code

  @protocol-3.2
  Scenario Outline: zero-length NAL
    When the AVCC access unit <avcc> is converted with no parameter sets
    Then the Annex-B output is <annexb>

    Examples: alone and between NALs
      | avcc                              | annexb                            |
      | 00000000                          | 00000001                          |
      | 0000000141 00000000 0000000142    | 00000001 41 00000001 00000001 42  |

  Rule: a length field or payload that runs past the end of the data is rejected as truncated, even after valid NALs and even with parameter sets

  @protocol-3.2
  Scenario Outline: truncated input
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is error truncated

    Examples: cut length field, cut payload (declared 3 vs 2 available, and 1 short of exact), later NAL cut
      | size | avcc                       | sets        |
      |  4   | 000000                     |             |
      |  4   | 00                         |             |
      |  2   | 00                         |             |
      |  4   | 000000034101               |             |
      |  4   | 000000054101               |             |
      |  4   | 00000001                   |             |
      |  4   | 0000000141 0000            |             |
      |  4   | 0000000141 0000000242     |             |
      |  4   | 0000000341                 | 670102,6803 |

  # The exact-fit control (declared length == remaining bytes) is in specs/vectors/annexb.json.
