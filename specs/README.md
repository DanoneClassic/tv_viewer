# specs

The executable specification shared by `mac/` and `tv/`. See the `gherkin-specs` skill.

- `features/`: Gherkin (`Scenario Outline` + `Examples:` tables), run by Cucumber-JVM on `tv/` and
  loaded by `TestSupport.ExamplesTable` on `mac/`.
- `vectors/`: golden wire vectors (JSON, lowercase hex), loaded by both sides' test support code.

## Index: protocol section -> spec file

| `docs/protocol.md` section | Spec file |
|---|---|
| §2.1 Framing | `vectors/control_frames.json` (`cases`, `stream_chunks`) |
| §2.2 Message types | `vectors/control_frames.json` (`cases`) |
| §2.3 Session flow (handshake, keepalive, timeouts, busy) | `features/session/sender_session.feature`, `features/session/receiver_session.feature` |
| §2.4 Pairing | `vectors/pairing_proof.json`; `features/session/sender_session.feature`, `features/session/receiver_session.feature` (attempt counting) |
| §2.5 Encryption (v2, ADR-008): key shares, ECDH, transcript `th`, token and PIN proofs, key schedule | `vectors/secure_channel.json` (sections `key_shares`, `ecdh`, `transcript`, `token_proof`, `pin_proof`, `keys`); `features/session/secure_handshake.feature` |
| §2.5 Sealed control frames (`0x40 SEALED`, per-direction counters, close without `BYE`) | `vectors/secure_channel.json` (`sealed_frames`); `features/session/secure_handshake.feature` |
| §2.5 Encrypted media datagrams, replay window, v2 packetizer (max payload 1160) | `vectors/secure_channel.json` (`media_packets`, `packetizer_v2`); `features/session/secure_handshake.feature` |
| §3.1 Media packet header | `vectors/media_header.json` |
| §3.1 Packetizer fragmentation | `vectors/packetizer.json` |
| §3.2 Video payload (AVCC to Annex-B, SPS/PPS before IDR) | `vectors/annexb.json`; `features/sender/annexb_conversion.feature` |
| §4.1 Reassembly | `features/receiver/frame_reassembly.feature` |
| §4.2 Freshness beats completeness | `features/receiver/frame_reassembly.feature` |
| §4.3 Decodability | `features/receiver/keyframe_requests.feature` |
| §4.4 Loss accounting | `features/receiver/loss_tracking.feature` |
| §4.5 Stale limit | `features/receiver/frame_reassembly.feature` |
| §4.1-4.5 together on the receiver (datagram to decoder, loss-first gate order) | `features/receiver/video_receive_path.feature` |
| §2.2 `RECEIVER_REPORT` counts (since the previous report) | `features/receiver/loss_tracking.feature`, `features/receiver/video_receive_path.feature` |
| §4.6 Audio jitter buffer | `features/receiver/audio_jitter_buffer.feature` |
| §5.1 Adaptive bitrate (AIMD) | `features/sender/bitrate_control.feature` |
| §5.1 Pixel-rate adaptation (overload detection, ladder) | `features/sender/pixel_rate_adaptation.feature` |
| §5.3 Resolution negotiation | `features/sender/stream_config.feature` |
| `docs/architecture.md` SenderSession | `features/session/sender_session.feature` |
| `docs/architecture.md` ReceiverSession | `features/session/receiver_session.feature` |

## Vector JSON schema

```json
{
  "description": "string, cites the docs/protocol.md section(s) pinned",
  "cases": [
    {
      "name": "string, behaviour under test",
      "input": { "...": "case-specific, see below" },
      "expected": { "...": "case-specific, see below" }
    }
  ]
}
```

`control_frames.json` additionally has a top-level `stream_chunks` object with the same
`{"description", "cases"}` shape, for split/partial-read decoding: `input.chunks` is a list of hex
strings (one TCP read each) and `expected.decoded` is the ordered list of frames the decoder must
have emitted once all chunks are fed in order.

Per-file conventions:
- `media_header.json`: `input.hex` is the full packet (16-byte header + payload) as lowercase hex.
  A valid case's `expected.decoded` gives every header field, `payload` (hex of the bytes after byte
  16), and the derived `keyframe`/`codecConfig` booleans. An invalid case's `expected.error` is one of
  the error codes below.
- `control_frames.json`: `input.hex` is the full frame (4-byte length + 1-byte type + JSON payload).
  A valid case's `expected.decoded` is `{"type": name, "typeCode": int, "fields": {...}}`. These
  vectors are built from **canonical JSON** (compact, sorted keys, UTF-8) — but decoders are graded
  by comparing **parsed field values**, not raw bytes, and an encoder under test is graded by
  round-tripping its output back through the decoder and comparing the parsed result, since two
  correct encoders may serialize JSON differently (key order, spacing).
- `pairing_proof.json`: `input` is `{pin, nonce_b64, sender_device_id}`. A positive case's `expected`
  is `{"proof_b64": "..."}`. A negative case adds `input.candidate_proof_b64` (computed with a
  *different*, wrong PIN) and expects `{"verify": false}` when that candidate is checked against
  `input.pin`.
- `packetizer.json`: `input.frameSizeBytes` (plus optional `startSequence`) maps to
  `expected.fragments`, an ordered list of `{fragmentIndex, fragmentCount, payloadLength}` (and
  `sequence` where sequence-numbering is under test).

## Hex conventions

- All byte strings are **lowercase hex, no separators** (no `0x`, no spaces).
- Multi-byte integers are big-endian, matching `docs/protocol.md` §0 "All multi-byte integers are
  big-endian."
- An empty byte string is `""`, not omitted.

## Error codes

Stable, protocol-level error codes used in `expected.error` across the vectors. Both platforms map
these to their own error/exception types.

| code | meaning |
|---|---|
| `truncated` | fewer than 16 bytes in a media packet (docs/protocol.md §3.1); v2: a datagram under 40 bytes, or a sealed payload under 16 bytes |
| `bad_version` | media packet `ver` field is not `1` |
| `bad_stream` | media packet `strm` field is not `0` or `1` |
| `bad_fragment` | media packet violates `fragmentIndex < fragmentCount` or `fragmentCount >= 1` |
| `bad_length` | control frame's declared `length` is `0` (length must be >= 1 for the type byte) |
| `oversize` | control frame's declared `length` is greater than 65536 |
| `bad_payload` | control frame payload is not valid JSON, or is missing a required field |
| `bad_key_share` | v2 `keyShare` is not a 65-byte uncompressed P-256 point on the curve |
| `auth_failed` | AES-GCM tag check failed (v2 sealed frame or media datagram; also a control counter gap or repeat) |
| `unsealed_frame` | v2 control frame after `HELLO_ACK` whose outer type is not `0x40` |
| `replayed` | v2 media datagram whose counter was already accepted |
| `too_old` | v2 media datagram 4096 or more behind the highest accepted counter |

## Resolved ambiguities (orchestrator decisions, now in docs/protocol.md)

1. A 0-byte frame produces no packets, and frameId is not advanced (§3.1). Added to `vectors/packetizer.json`.
2. The sender waits up to 5 s for `HELLO_ACK`, then fails with `timeout` and does not retry automatically (§2.3).
3. The KEYFRAME_REQUEST interval is inclusive: a request is allowed when `elapsed ≥ 250 ms` (§4.3).
4. The AIMD streak needs loss = 0 **and** lateFrames = 0. Any other report resets it. A report with `received+lost = 0` is ignored (§5.1).
5. The `quality` profile limit is 3840×2160 at 30 fps, and the TV display still caps it (§5.2).
6. `loss = lost / (received + lost)`. Vectors keep loss % as a direct input (§5.1).
- `secure_channel.json`: generated by `python3 -m tools.vectors` (`tools/vectors/secure_channel.py`, an
  independent Python reference; `--check` and the pytest suite fail on drift), never edited by hand.
  Besides `cases` it has `fixtures` (the fixed scalars, nonce, ids, PIN, token) and `sections` (field
  descriptions per section). `cases` is one flat list so the shared loaders read it; each case has a
  `section` key and its name starts with `"<section>: "`.
- `annexb.json`: `input` is `{nalLengthSize, avccHex, parameterSetsHex[]}`; `expected` is `{hex}` (Annex-B output) or `{error}` with `truncated` or `unsupported_length_size`.
