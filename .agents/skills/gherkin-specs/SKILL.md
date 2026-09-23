---
name: gherkin-specs
display-name: Gherkin Specs
description: Writing executable Gherkin features and golden wire vectors for TV Cast. Use when authoring specs before implementation.
disable-model-invocation: true
user-invocable: true
---

## Gherkin
- Use `Scenario Outline` + `Examples:` tables.
- Focus on boundaries: wrap-around, zero, max, off-by-one, duplicates, reordering, timeouts at exactly the limit and one tick past it.
- One example row should fail for exactly one reason. This makes rows effective mutant killers.
- Describe **observable behaviour** at a public boundary, never internal structure.

## Golden Vectors (`specs/vectors/*.json`)
Schema:
```json
{
  "description": "string, cites the docs/protocol.md section(s) pinned",
  "cases": [
    {
      "name": "string, behaviour under test",
      "input": { "...": "case-specific" },
      "expected": { "...": "case-specific" }
    }
  ]
}
```
- Bytes as **lowercase hex, no separators**.
- Multi-byte integers: big-endian.
- Empty byte string: `""`.
- Error codes (stable): `truncated`, `bad_version`, `bad_stream`, `bad_fragment`, `bad_length`, `oversize`, `bad_payload`.

## Conventions
- `media_header.json`: `input.hex` is full packet (16-byte header + payload).
- `control_frames.json`: `input.hex` is full frame (4-byte length + 1-byte type + JSON payload). Encoder round-trips are checked by re-parsing, not raw bytes.
- `pairing_proof.json`: positive cases give `proof_b64`; negative cases give `candidate_proof_b64` and expect `verify: false`.
- `packetizer.json`: `input.frameSizeBytes` → `expected.fragments` list.

## Index
Maintain `specs/README.md` mapping each `docs/protocol.md` section to the spec/vector file that covers it.
