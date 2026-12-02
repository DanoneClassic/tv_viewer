Feature: Video receive path
  docs/protocol.md §3.1 and §4 rules 1-5 applied together on the receiver: every UDP datagram is
  decoded, counted for loss, reassembled and judged by the decodability gate before a frame reaches
  the decoder. The decoder is fed only frames it can decode, and KEYFRAME_REQUEST is asked for when
  the picture cannot continue.

  Datagram notation, one comma-separated token per datagram, in arrival order:
    10K     frame 10, a keyframe (KEYFRAME|CODEC_CONFIG), one fragment
    11      frame 11, a P-frame, one fragment
    12.0/2  fragment 0 of 2 of frame 12 (a P-frame)
    ~       a video datagram lost on the way: it uses up a sequence number but never arrives
    dup     the previous datagram again, byte for byte (same sequence number)
    audio   an audio datagram (stream 1)
    junk    a 5-byte datagram, shorter than a media header
    +150ms  no datagram: the receiver's clock moves on by 150 ms
    nosurface  no datagram: the video surface goes away (the app moved to the background)
    surface    no datagram: a video surface appears
  Video datagrams carry sequence numbers 0, 1, 2, … in the order they were sent. The clock starts at 0 ms.

  Rule: only decodable video frames reach the decoder, and losses are judged before the frame that revealed them

  @protocol-4.3
  Scenario Outline: datagrams in, frames for the decoder out
    Given a video receive path
    When datagrams <datagrams> arrive
    Then the frames handed to the decoder are <decoded>
    And <requests> KEYFRAME_REQUEST is sent

    Examples: a clean stream decodes every frame
      | datagrams      | decoded | requests | note                                                    |
      | 1K,2,3         | [1,2,3] | 0        | starts at a keyframe, nothing lost                     |
      | 1K,2.0/2,2.1/2 | [1,2]   | 0        | a fragmented frame is decoded once complete            |

    Examples: nothing can be decoded before the first keyframe
      | datagrams | decoded | requests | note                                                    |
      | 2,3       | []      | 1        | P-frames first: dropped, one request (rate-limited)     |
      | 2,3K,4    | [3,4]   | 1        | the keyframe opens the gate                             |

    Examples: loss-first order around a keyframe
      | datagrams        | decoded | requests | note                                                           |
      | 1K,2.0/2,3K,4    | [1,3,4] | 1        | the keyframe that made frame 2 late still reopens the gate      |
      | 1K,2.0/2,3,4     | [1]     | 1        | a P-frame after a late frame is dropped                         |
      | 1K,~,3,4K        | [1,4]   | 1        | frame 2 never arrived: frame 3 is dropped until keyframe 4      |

    Examples: datagrams that are not video frames change nothing
      | datagrams      | decoded | requests | note                                                    |
      | 1K,dup,2       | [1,2]   | 0        | a repeated datagram does not deliver its frame twice    |
      | 1K,audio,2     | [1,2]   | 0        | audio is not part of the video path                     |
      | 1K,junk,2      | [1,2]   | 0        | a malformed datagram is dropped                         |

    Examples: requests are rate-limited to one per 250 ms while the gate stays closed
      | datagrams          | decoded | requests | note                                       |
      | 1K,~,3,+249ms,4    | [1]     | 1        | 249 ms after the first request: none        |
      | 1K,~,3,+250ms,4    | [1]     | 2        | 250 ms after the first request: again       |

  Rule: a frame the decoder cannot take breaks the picture like a lost frame

  @protocol-4.3
  Scenario Outline: the decoder declines a frame
    Given a video receive path
    And the decoder declines frame <declined>
    When datagrams <datagrams> arrive
    Then the decoder has taken <taken>
    And <requests> KEYFRAME_REQUEST is sent

    Examples: frames after a declined one wait for the next keyframe
      | declined | datagrams   | taken   | requests | note                                          |
      | 2        | 1K,2,3,4K,5 | [1,4,5] | 1        | 3 is never offered; keyframe 4 recovers        |
      | 1        | 1K,2,3K     | [3]     | 1        | a declined keyframe leaves the gate closed     |

  Rule: with no video surface nothing is lost; when one appears a keyframe is requested at once (docs/protocol.md §4.9)

  @protocol-4.9
  Scenario Outline: frames arrive while there is nowhere to render
    Given a video receive path
    When datagrams <datagrams> arrive
    Then the decoder has taken <taken>
    And <requests> KEYFRAME_REQUEST is sent

    Examples: declined frames are not losses, so no request
      | datagrams              | taken   | requests | note                                                      |
      | 1K,nosurface,2,3       | [1]     | 0        | the decoder declines 2 and 3 without a surface             |
      | 1K,nosurface,2,~,4,5   | [1]     | 0        | packet loss while hidden asks for nothing                  |
      | nosurface,2,3,4K,5     | []      | 0        | not even the very first frames ask for a keyframe          |

    Examples: a surface appearing asks for one keyframe at once
      | datagrams                    | taken   | requests | note                                                     |
      | 1K,nosurface,2,surface       | [1]     | 1        | the request does not wait for the next datagram           |
      | 1K,nosurface,2,surface,3,4K,5 | [1,4,5] | 1        | 3 is dropped until the keyframe; no second request        |
      | 1K,nosurface,2,+500ms,surface | [1]     | 1        | no earlier request is held against it                     |

    Examples: the request still obeys the 250 ms limit
      | datagrams                 | taken | requests | note                                                  |
      | 1K,~,3,nosurface,surface  | [1]   | 1        | a loss request just went out: this one is rate-limited |
      | 1K,~,3,nosurface,+250ms,surface | [1] | 2 | 250 ms later the surface request is allowed            |

  Rule: RECEIVER_REPORT counts video packets and late or stale frames since the previous report

  @protocol-2.2
  Scenario Outline: what one report counts
    Given a video receive path
    When datagrams <datagrams> arrive
    Then the receiver report has received <received>, lost <lost> and lateFrames <lateFrames>

    Examples: packets and frames counted
      | datagrams              | received | lost | lateFrames | note                                         |
      | 1K,2,3                 | 3        | 0    | 0          | every packet received                        |
      | 1K,~,3                 | 2        | 1    | 0          | a lost packet                                |
      | 1K,dup,2               | 2        | 0    | 0          | a repeated packet is received once           |
      | 1K,audio,junk,2        | 2        | 0    | 0          | only video packets count                     |
      | 1K,2.0/2,3             | 3        | 0    | 1          | frame 2 made late by frame 3                 |
      | 1K,2.0/2,+101ms,3.0/2  | 3        | 0    | 1          | frame 2 went stale after 100 ms              |

  @protocol-2.2
  Scenario Outline: the next report starts from zero
    Given a video receive path
    And datagrams <before> have arrived
    And a receiver report has been taken
    When datagrams <after> arrive
    Then the receiver report has received <received>, lost <lost> and lateFrames <lateFrames>

    Examples: only what arrived after the previous report
      | before     | after | received | lost | lateFrames |
      | 1K,2.0/2,3 | 4,5   | 2        | 0    | 0          |
      | 1K,~,3     | 4     | 1        | 0    | 0          |
      | 1K,2.0/2   | 3     | 1        | 0    | 1          |

  Rule: jitterMs is the mean absolute deviation of frame inter-arrival times from the intervals their timestamps imply (docs/protocol.md §4.8)

  Frame N carries timestamp N x 900 ticks, so frames are 10 ms apart on the sender's clock. A frame arrives when its
  last fragment does. Each pair of consecutive completed frames is one interval; the mean is rounded half up to ms.

  @protocol-4.8
  Scenario Outline: what jitterMs reports
    Given a video receive path
    When datagrams <datagrams> arrive
    Then the receiver report has jitterMs <jitterMs>

    Examples: frames arriving as the timestamps say
      | datagrams          | jitterMs | note                                              |
      | 1K,+10ms,2,+10ms,3 | 0        | on time                                           |
      | 1K                 | 0        | one frame is no interval                          |
      | 1K,+20ms,3         | 0        | a lost frame in between is allowed for by the timestamps |

    Examples: deviations are absolute and averaged
      | datagrams          | jitterMs | note                                              |
      | 1K,+25ms,2         | 15       | late by 15 ms                                     |
      | 1K,+5ms,2          | 5        | early counts like late                            |
      | 1K,+10ms,2,+30ms,3 | 10       | mean of 0 and 20                                  |
      | 1K,+12ms,2,+13ms,3 | 3        | mean of 2 and 3 is 2.5: rounded half up           |
      | 1K,+11ms,2,+10ms,3 | 1        | mean of 1 and 0 is 0.5: rounded half up           |
      | 1K,+11ms,2,+10ms,3,+10ms,4,+10ms,5 | 0 | mean of 1, 0, 0, 0 is 0.25: rounded down |

    Examples: only completed frames are intervals
      | datagrams                  | jitterMs | note                                           |
      | 1K,+10ms,2.0/2,+10ms,2.1/2 | 10       | frame 2 arrived with its last fragment, at 20 ms |
      | 1K,dup,+10ms,2             | 0        | a repeated datagram is not a frame             |
      | 1K,audio,junk,+10ms,2      | 0        | neither are audio and junk                     |
      | 1K,2.0/2,+20ms,3           | 0        | frame 2 never completed: the interval is 1 to 3 |

  @protocol-4.8
  Scenario Outline: jitterMs of the next report
    Given a video receive path
    And datagrams <before> have arrived
    And a receiver report has been taken
    When datagrams <after> arrive
    Then the receiver report has jitterMs <jitterMs>

    Examples: only intervals completed after the previous report, the one straddling it included
      | before          | after       | jitterMs | note                                           |
      | 1K,+15ms,2      | +10ms,3     | 0        | the earlier deviation is not repeated          |
      | 1K,+10ms,2      | +30ms,3     | 20       | the interval from frame 2 (before) counts      |
      | 1K,+15ms,2      | +10ms       | 0        | no new frame: nothing to average               |
