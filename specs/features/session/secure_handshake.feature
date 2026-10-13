Feature: Secure handshake and sealed channels (protocol v2)
  docs/adr/008-encrypted-channels.md (normative byte layouts) and docs/protocol.md §2.5.
  "The fixed session" is the handshake of specs/vectors/secure_channel.json "fixtures": sender
  "mac-9c2f" with the fixed sender scalar, receiver "tv-8c7e" with the fixed receiver scalar, the
  fixed nonce, PIN 1234, and the fixed 32-byte token stored on the receiver for "mac-9c2f" only.
  Frames, proofs and datagrams named here are built from those fixtures with exactly one defect
  each (where secure_channel.json has a case of the same description, its bytes are the frame), so
  each row differs from its neighbour by one rule only. "at N" means "sealed at counter N".
  "closed silently" means the connection is closed and no BYE (sealed or not) is sent.

  Rule: a v2 HELLO must carry a valid keyShare; before HELLO_ACK the v1 error handling still applies

  @protocol-2.5 @adr-008
  Scenario Outline: the receiver answers a HELLO according to its version and keyShare
    Given a v2 receiver with no paired senders
    When a HELLO arrives with protocolVersion <version> and keyShare <keyShare>
    Then the receiver replies <reply>
    And the connection is <connection>

    Examples: one defect per row
      | version | keyShare                                   | reply                                        | connection |
      | 2       | the fixed sender point                     | HELLO_ACK status pairing_required             | open       |
      | 2       | missing                                    | BYE protocol_error                            | closed     |
      | 2       | 64 bytes without the 0x04 prefix           | BYE protocol_error                            | closed     |
      | 2       | 66 bytes                                   | BYE protocol_error                            | closed     |
      | 2       | 33-byte compressed point                   | BYE protocol_error                            | closed     |
      | 2       | 65 bytes with prefix 0x05                  | BYE protocol_error                            | closed     |
      | 2       | 65 bytes not on the curve                  | BYE protocol_error                            | closed     |
      | 2       | 65 bytes with x = p                        | BYE protocol_error                            | closed     |
      | 1       | missing                                    | HELLO_ACK status version_mismatch, then BYE   | closed     |
      | 3       | the fixed sender point                     | HELLO_ACK status version_mismatch, then BYE   | closed     |

  Rule: HELLO_ACK always carries a nonce and a keyShare; only a valid tokenProof from a paired deviceId makes the session trusted

  @protocol-2.5 @adr-008
  Scenario Outline: trust is decided by tokenProof, never by the token itself
    Given a v2 receiver that has paired "mac-9c2f" with the fixed token
    When a v2 HELLO arrives from <deviceId> with the fixed sender point and tokenProof <tokenProof>
    Then HELLO_ACK has status <status>
    And HELLO_ACK carries a 16-byte nonce and a 65-byte keyShare
    And the session keys are the <keys> keys

    Examples: valid proof, then one wrong ingredient per row
      | deviceId      | tokenProof                                              | status           | keys      |
      | mac-9c2f      | valid for the fixed token                               | ok               | trusted   |
      | mac-9c2f      | missing                                                 | pairing_required | untrusted |
      | mac-9c2f      | made with a different token                             | pairing_required | untrusted |
      | mac-9c2f      | replayed from a HELLO with another sender point         | pairing_required | untrusted |
      | mac-9c2f      | made for another device id                              | pairing_required | untrusted |
      | mac-9c2f      | keyed with the base64 text of the token                 | pairing_required | untrusted |
      | mac-9c2f      | made without the "tvcast v2 token" label                | pairing_required | untrusted |
      | mac-9c2f      | missing, with the v1 field pairingToken = the raw token | pairing_required | untrusted |
      | макбук-данила | valid for the fixed token                               | pairing_required | untrusted |

  Rule: PAIR_CONFIRM.proof binds the PIN to the transcript hash th, and travels sealed

  @protocol-2.5 @adr-008
  Scenario Outline: the receiver checks the PIN proof over th
    Given a v2 receiver showing PIN 1234 in the fixed session with attemptsLeft 3
    When a sealed PAIR_CONFIRM arrives at c2s counter 0 with proof <proof>
    Then the receiver sends a sealed PAIR_RESULT at s2c counter 0 with ok <ok> and attemptsLeft <attemptsLeft>
    And PAIR_RESULT carries a pairingToken: <token>

    Examples: correct proof, then one wrong ingredient per row
      | proof                                              | ok    | attemptsLeft | token |
      | HMAC(UTF8("1234"), "tvcast v2 pin" ‖ th)            | true  | 3            | yes   |
      | made with PIN 1235                                 | false | 2            | no    |
      | made with PIN 0000                                 | false | 2            | no    |
      | made over the th of the Cyrillic sender id          | false | 2            | no    |
      | v1-style HMAC(UTF8("1234"), nonce ‖ senderId)       | false | 2            | no    |
      | made without the "tvcast v2 pin" label             | false | 2            | no    |

  @protocol-2.5 @adr-008
  Scenario Outline: the sender computes the PIN proof over its own transcript
    Given a v2 sender in the fixed session that got HELLO_ACK status pairing_required
    When the user types PIN <pin>
    Then the sender sends a sealed PAIR_CONFIRM at c2s counter 0 whose proof is <proof>

    Examples:
      | pin  | proof                                                      |
      | 1234 | pin_proof "pin 1234 over the fixed session th"              |
      | 0000 | pin_proof "pin 0000 over the fixed session th"              |
      | 9999 | pin_proof "pin 9999 over the fixed session th"              |

  Rule: after HELLO_ACK every control frame is sealed; anything else is a protocol error that closes the connection without BYE

  @protocol-2.5 @adr-008
  Scenario Outline: the receiver handles a frame that arrives after HELLO_ACK
    Given a v2 receiver in the fixed session that sent HELLO_ACK status <status>
    When the receiver gets <frame> as the first frame after HELLO_ACK
    Then the receiver <outcome>

    Examples: correctly sealed frames are processed
      | status           | frame                                                     | outcome                                           |
      | pairing_required | PAIR_CONFIRM sealed with the untrusted c2s key at 0        | sends a sealed PAIR_RESULT at s2c counter 0         |
      | ok               | PING sealed with the trusted c2s key at 0                  | sends a sealed PONG at s2c counter 0                |
      | ok               | a frame sealed with the trusted c2s key at 0, inner type 0x55 | ignores it and keeps the connection open        |

    Examples: unsealed frames, even of types v1 ignores, are fatal
      | status           | frame                                                     | outcome          |
      | pairing_required | unsealed PAIR_CONFIRM (type 0x03)                          | closes silently  |
      | ok               | unsealed PING (type 0x30)                                  | closes silently  |
      | ok               | unsealed BYE (type 0x7F)                                   | closes silently  |
      | ok               | unsealed HELLO (type 0x01)                                 | closes silently  |
      | ok               | unsealed frame of unknown type 0x55                        | closes silently  |

    Examples: sealed frames that do not authenticate are fatal
      | status           | frame                                                      | outcome         |
      | ok               | PING sealed with the trusted c2s key at 0, last tag byte flipped | closes silently |
      | ok               | PING sealed with the trusted c2s key at 0, first ciphertext byte flipped | closes silently |
      | ok               | PING sealed with the trusted c2s key at 0 without the header as aad | closes silently |
      | ok               | PING sealed with the trusted s2c key at 0                   | closes silently |
      | ok               | PING sealed with the trusted c2s key and the s2c salt at 0  | closes silently |
      | ok               | PING sealed with the untrusted c2s key at 0                 | closes silently |
      | pairing_required | PING sealed with the trusted c2s key at 0                   | closes silently |
      | ok               | PING sealed with keys derived from another nonce at 0       | closes silently |
      | ok               | a sealed payload of 15 bytes                                | closes silently |
      | ok               | an authentic sealed frame with an empty plaintext           | closes silently |

  @protocol-2.5 @adr-008
  Scenario Outline: the sender handles a frame that arrives after HELLO_ACK
    Given a v2 sender in the fixed session that got HELLO_ACK status ok and sent STREAM_START at c2s counter 0
    When the sender gets <frame> as the first frame after HELLO_ACK
    Then the sender <outcome>

    Examples: an injected BYE or STREAM_STOP cannot end the session
      | frame                                                        | outcome                              |
      | STREAM_STARTED sealed with the trusted s2c key at 0           | starts sending media to the mediaPort |
      | unsealed STREAM_STARTED (type 0x11)                           | closes silently                      |
      | unsealed BYE (type 0x7F)                                      | closes silently                      |
      | unsealed STREAM_STOP (type 0x12)                              | closes silently                      |
      | STREAM_STARTED sealed with the trusted c2s key at 0           | closes silently                      |
      | STREAM_STARTED sealed with the trusted s2c key at 1           | closes silently                      |
      | STREAM_STARTED sealed with the untrusted s2c key at 0         | closes silently                      |

  Rule: each direction numbers its sealed frames from 0, one by one; a gap or a repeat is a protocol error

  @protocol-2.5 @adr-008
  Scenario Outline: the receiver accepts only the next counter
    Given a v2 receiver in the fixed session with status ok that has accepted <accepted> sealed frames from the sender
    When a PING sealed with the trusted c2s key at counter <counter> arrives
    Then the connection is <connection>

    Examples: next, repeat, gap
      | accepted | counter | connection                    |
      | 0        | 0       | open, a sealed PONG is sent   |
      | 0        | 1       | closed silently               |
      | 1        | 1       | open, a sealed PONG is sent   |
      | 1        | 0       | closed silently               |
      | 1        | 2       | closed silently               |
      | 2        | 1       | closed silently               |
      | 2        | 3       | closed silently               |

  @protocol-2.5 @adr-008
  Scenario Outline: the two directions count independently
    Given a v2 session in the fixed session with status ok where the sender has sent <c2sSent> sealed frames and the receiver <s2cSent>
    When the <side> sends its next sealed frame
    Then that frame is sealed at counter <counter> with the <label> key

    Examples:
      | c2sSent | s2cSent | side     | counter | label |
      | 0       | 0       | sender   | 0       | c2s   |
      | 0       | 0       | receiver | 0       | s2c   |
      | 3       | 0       | receiver | 0       | s2c   |
      | 0       | 3       | sender   | 0       | c2s   |
      | 3       | 1       | sender   | 3       | c2s   |
      | 3       | 1       | receiver | 1       | s2c   |

  Rule: media datagrams carry one session-wide counter; the receiver drops a datagram whose tag fails or whose counter it has already accepted, within a window of 4096 behind the highest

  @protocol-2.5 @adr-008
  Scenario Outline: the sender numbers media datagrams with one counter across both streams
    Given a streaming v2 sender that has sent <sent> media datagrams
    When it sends a <stream> frame of <size> bytes
    Then the datagrams carry counters <counters> and payload lengths <lengths>

    Examples: fragment boundaries at 1160 bytes, counter shared by video and audio
      | sent | stream | size | counters | lengths        |
      | 0    | video  | 0    | []       | []             |
      | 0    | video  | 1    | [0]      | [1]            |
      | 0    | audio  | 960  | [0]      | [960]          |
      | 1    | audio  | 960  | [1]      | [960]          |
      | 3    | video  | 1159 | [3]      | [1159]         |
      | 3    | video  | 1160 | [3]      | [1160]         |
      | 3    | video  | 1161 | [3,4]    | [1160,1]       |
      | 3    | video  | 2320 | [3,4]    | [1160,1160]    |
      | 3    | video  | 2321 | [3,4,5]  | [1160,1160,1]  |

  @protocol-2.5 @adr-008
  Scenario Outline: the receiver authenticates media and rejects replays
    Given a streaming v2 receiver in the fixed session that was fed the datagrams <before>
    When a media datagram with counter <counter> arrives <condition>
    Then the datagram is <result>

    Examples: replay window
      | before                       | counter | condition | result   |
      | none                         | 0       | intact    | accepted |
      | none                         | 5000    | intact    | accepted |
      | 0                            | 0       | intact    | dropped  |
      | 0                            | 1       | intact    | accepted |
      | 5000                         | 5000    | intact    | dropped  |
      | 5000                         | 5001    | intact    | accepted |
      | 5000                         | 4999    | intact    | accepted |
      | 5000, 4999                   | 4999    | intact    | dropped  |
      | 5000                         | 905     | intact    | accepted |
      | 5000                         | 904     | intact    | dropped  |
      | 5000                         | 0       | intact    | dropped  |
      | 4095                         | 0       | intact    | accepted |
      | 4096                         | 0       | intact    | dropped  |
      | 5000, 10000 with a bad tag   | 905     | intact    | accepted |

    Examples: authentication
      | before | counter | condition                                        | result   |
      | none   | 0       | with the last tag byte flipped                   | dropped  |
      | none   | 0       | with the header flags byte changed               | dropped  |
      | none   | 0       | with the counter field changed to 1              | dropped  |
      | none   | 0       | cut to 39 bytes                                  | dropped  |
      | none   | 0       | sealed with the trusted media key                | dropped  |
      | none   | 0       | sealed with the untrusted s2c key                | dropped  |
