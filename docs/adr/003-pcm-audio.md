# ADR-003: Uncompressed PCM audio in v1

- Status: accepted (2026-09-23)
- Context: 48 kHz, 16-bit stereo PCM is 1.536 Mbps, which is negligible next to the video on a LAN. Codecs add algorithmic delay (AAC-LD about 20 ms, Opus 5–20 ms) and complexity on both sides.
- Decision: Send PCM S16LE in 5 ms packets. The receiver uses a 40 ms jitter buffer with a catch-up rule.
- Consequences: Lowest latency, and trivial to test. Opus remains a later option behind the `audioCodecs` negotiation.
