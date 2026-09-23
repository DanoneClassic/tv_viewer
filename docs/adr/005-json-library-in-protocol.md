# ADR-005: A proven JSON library in the protocol layer, never a hand-rolled parser

- Status: accepted (2026-09-24)
- Context: Control payloads are JSON received from the network, which makes them untrusted input. The protocol layer allowed only the language stdlib, so T1.4 hand-wrote a JSON parser in Kotlin. A custom parser for untrusted input is a correctness and robustness risk. It also brings a large mutation surface of guard clauses that do not map to any protocol behaviour.
- Decision: The protocol layer may use `kotlinx.serialization.*` on the TV side. It is pure, multiplatform and does no I/O. The Mac side already uses Foundation `JSONDecoder` / `JSONEncoder`. Hand-rolled JSON parsers are not allowed. `tools/archlint/layers.toml` allows `kotlinx.serialization.*` for the `protocol` layer only.
- Consequences: The protocol code shrinks to message mapping and validation. Mutation testing targets our own rules (required fields, unknown types), not parser internals. Generated serializer classes are excluded from PIT and CRAP as generated code.
