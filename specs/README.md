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
| §3.1 Media packet header | `vectors/media_header.json` |
| §3.1 Packetizer fragmentation | `vectors/packetizer.json` |
| §4.1 Reassembly | `features/receiver/frame_reassembly.feature` |
| §4.2 Freshness beats completeness | `features/receiver/frame_reassembly.feature` |
| §4.3 Decodability | `features/receiver/keyframe_requests.feature` |
| §4.4 Loss accounting | `features/receiver/loss_tracking.feature` |
| §4.5 Stale limit | `features/receiver/frame_reassembly.feature` |
| §4.6 Audio jitter buffer | `features/receiver/audio_jitter_buffer.feature` |
| §5.1 Adaptive bitrate (AIMD) | `features/sender/bitrate_control.feature` |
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
| `truncated` | fewer than 16 bytes in a media packet (docs/protocol.md §3.1) |
| `bad_version` | media packet `ver` field is not `1` |
| `bad_stream` | media packet `strm` field is not `0` or `1` |
| `bad_fragment` | media packet violates `fragmentIndex < fragmentCount` or `fragmentCount >= 1` |
| `bad_length` | control frame's declared `length` is `0` (length must be >= 1 for the type byte) |
| `oversize` | control frame's declared `length` is greater than 65536 |
| `bad_payload` | control frame payload is not valid JSON, or is missing a required field |

## Ambiguities for the orchestrator

Things `docs/protocol.md` / `docs/architecture.md` leave undefined. Not decided here — flagging for
the orchestrator to resolve (by protocol clarification or ADR) before or during implementation:

1. **0-byte video/audio frame.** The protocol is silent on whether a 0-byte access unit is legal and,
   if so, how the packetizer fragments it (one 0-length fragment with `fragmentCount=1`, or is it
   simply never produced?). No case for this exists in `vectors/packetizer.json`; do not assume one.
2. **Sender-side timeout waiting for HELLO_ACK.** §2.3 states a 5 s "Handshake timeout: 5 s without
   HELLO after connecting -> close", which reads naturally as the *receiver's* wait for `HELLO` (the
   sender emits `HELLO` immediately upon connecting, so it has nothing to wait 5 s for at that point).
   Whether the sender should also apply a timeout while waiting for `HELLO_ACK` after sending `HELLO`
   — and if so, what happens (retry? fail?) — is not specified. `features/session/receiver_session.feature`
   pins the receiver-side 5 s timeout only; `features/session/sender_session.feature` does not invent
   a matching one.
3. **KEYFRAME_REQUEST rate-limit boundary.** §4.3 says "at most one request per 250 ms" without
   stating whether the 250 ms boundary itself is inclusive. `features/receiver/keyframe_requests.feature`
   assumes the next request is allowed once elapsed time is `>= 250 ms` (i.e. the limit is a minimum
   inter-request interval). An implementer picking the opposite convention (`> 250 ms`) would fail the
   `250` row; confirm before implementing T1.5.
4. **AIMD clean-report streak reset on a non-decreasing but non-zero-loss report.** §5.1 says the
   bitrate increases "if loss is 0 for 3 reports in a row." It does not say whether a report with loss
   between 0% and 2% (which by itself doesn't trigger a decrease) resets that streak.
   `features/sender/bitrate_control.feature` assumes the streak requires loss to be *exactly* 0 and
   resets on any non-zero-loss report, per the literal wording; confirm before implementing T2.3.
5. **`quality` profile's exact resolution cap.** §5.2 gives `quality` as "up to 4K30 when the TV
   supports it" without a fixed width/height limit like the other two profiles (1920x1080). The
   vectors and `features/sender/stream_config.feature` treat its limit as 3840x2160, uncapped
   otherwise (the TV's own resolution already bounds the result via the existing `min(...)` rule).
   Confirm this is the intended cap, and what "when the TV supports it" means if the TV's advertised
   `res` TXT record is below 4K but the profile is still `quality` (this may already be covered by the
   same `min(...)` rule, but is worth an explicit ADR note).
6. **Loss percentage source.** §5.1's "loss > 2%" is computed from `RECEIVER_REPORT`'s `received` and
   `lost` integer counts, but the exact formula (`lost / (received + lost)` vs `lost / received`, and
   rounding) is not stated. The vectors express loss directly as a percentage input to keep this
   independent of that choice; confirm the formula before implementing `RECEIVER_REPORT` production on
   the TV side and consumption on the Mac side.
