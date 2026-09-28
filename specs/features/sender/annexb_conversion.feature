Feature: AVCC to Annex-B conversion
  docs/protocol.md §3.2 "AVCC to Annex-B conversion". VideoToolbox emits AVCC (each NAL preceded by a
  big-endian length field of 1..4 bytes); the wire carries Annex-B (00000001 start codes). Byte-exact
  vectors: specs/vectors/annexb.json. Every table uses the same four columns, all values lowercase hex
  without separators:
    size    length field width in bytes (an integer, not hex)
    avcc    the whole AVCC access unit (empty cell = no bytes)
    sets    parameter sets, comma separated (SPS then PPS); empty cell = none
    result  the Annex-B output (empty cell = no bytes), or error:truncated / error:unsupported_length_size

  Rule: every NAL gets a 00000001 start code in place of its length field, in order

  @protocol-3.2
  Scenario Outline: length fields become start codes
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is <result>

    Examples: empty, one NAL, several NALs
      | size | avcc                                 | sets | result                               |
      | 4    |                                      |      |                                      |
      | 4    | 0000000365aabb                       |      | 0000000165aabb                       |
      | 4    | 0000000241010000000106               |      | 0000000141010000000106               |
      | 4    | 000000024101000000024202000000024303 |      | 000000014101000000014202000000014303 |

  Rule: the length field is big-endian and 1, 2, 3 or 4 bytes wide; any other width is rejected before any data is read

  @protocol-3.2
  Scenario Outline: length field width
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is <result>

    Examples: widths -1, 0 and 5 are just outside 1..4
      | size | avcc         | sets | result                        |
      | 0    | 000000024101 |      | error:unsupported_length_size |
      | 1    | 024101       |      | 000000014101                  |
      | 2    | 00024101     |      | 000000014101                  |
      | 3    | 0000024101   |      | 000000014101                  |
      | 4    | 000000024101 |      | 000000014101                  |
      | 5    | 000000024101 |      | error:unsupported_length_size |
      | -1   | 000000024101 |      | error:unsupported_length_size |
      | 0    |              |      | error:unsupported_length_size |

  Rule: multi-byte lengths are big-endian

  @protocol-3.2
  Scenario Outline: big-endian length values
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is <result>

    Examples: 0x0102 declared with 2 bytes present vs 258 present; 0x0100 vs 256 (full payloads are in specs/vectors/annexb.json)
      | size | avcc                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         | sets | result                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
      | 2    | 0102414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141     |      | 00000001414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141 |
      | 2    | 01024141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141       |      | error:truncated                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
      | 2    | 010041414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141         |      | 0000000141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141     |
      | 2    | 000141                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |      | 0000000141                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
      | 4    | 00000102414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141 |      | 00000001414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141414141 |

  Rule: parameter sets (SPS, PPS in order) are written before all NALs, each behind a start code

  @protocol-3.2
  Scenario Outline: keyframe parameter sets
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is <result>

    Examples: both, one, none, sets without NALs
      | size | avcc         | sets        | result                                 |
      | 4    | 000000026509 | 670102,6803 | 00000001670102000000016803000000016509 |
      | 4    | 0000000165   | 670102      | 000000016701020000000165               |
      | 4    | 000000024101 |             | 000000014101                           |
      | 4    |              | 670102,6803 | 00000001670102000000016803             |

  Rule: a zero-length NAL becomes a bare start code (decision recorded in docs/protocol.md §3.2)

  @protocol-3.2
  Scenario Outline: zero-length NAL
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is <result>

    Examples: alone, between NALs, at the end
      | size | avcc                             | sets | result                           |
      | 4    | 00000000                         |      | 00000001                         |
      | 4    | 00000002410100000000000000024202 |      | 00000001410100000001000000014202 |
      | 4    | 00000002410100000000             |      | 00000001410100000001             |
      | 1    | 00                               |      | 00000001                         |

  Rule: a length field or payload that runs past the end of the data is rejected as truncated, even after valid NALs and even with parameter sets

  @protocol-3.2
  Scenario Outline: truncated input
    Given a length field size of <size>
    When the AVCC access unit <avcc> is converted with parameter sets <sets>
    Then the result is <result>

    Examples: cut length field, payload one byte short, later NAL cut, exact-fit controls
      | size | avcc                 | sets        | result               |
      | 4    | 000000               |             | error:truncated      |
      | 4    | 00                   |             | error:truncated      |
      | 2    | 00                   |             | error:truncated      |
      | 4    | 000000034101         |             | error:truncated      |
      | 4    | 000000034101         |             | error:truncated      |
      | 4    | 000000054101         |             | error:truncated      |
      | 4    | 00000001             |             | error:truncated      |
      | 4    | 00000001410000       |             | error:truncated      |
      | 4    | 00000001410000000242 |             | error:truncated      |
      | 4    | 0000000341           | 670102,6803 | error:truncated      |
      | 4    | 000000024101         |             | 000000014101         |
      | 4    | 00000001410000000142 |             | 00000001410000000142 |
