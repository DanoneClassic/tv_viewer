# ADR-002: UDP media, TCP control, freshness over completeness

- Status: accepted (2026-09-23)
- Context: Wi-Fi loss plus TCP head-of-line blocking causes latency spikes of hundreds of milliseconds. Screen mirroring values *now* over *complete*.
- Decision: Media travels one way, sender → receiver, as UDP packets of at most 1200 bytes (docs/protocol.md §3). Control and feedback go over a single TCP connection. There is no retransmission. A lost frame is recovered by requesting a keyframe, rate-limited to once per 250 ms. An adaptive bitrate (AIMD) is driven by receiver reports.
- Consequences: A short artefact or freeze can appear until the next keyframe. The latency stays bounded. A single UDP redirect is enough for the emulator.
