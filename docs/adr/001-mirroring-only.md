# ADR-001: Mirroring only, using public ScreenCaptureKit

- Status: accepted (2026-09-23)
- Context: Extending the desktop onto the TV, as Sidecar does, needs a virtual display. On macOS that is only possible through the private `CGVirtualDisplay` API, which is not allowed in the App Store and can break with any OS update.
- Decision: Mirror an existing display with ScreenCaptureKit (`SCStream`, display filter, system audio). The user picks which display to mirror.
- Consequences: Only public APIs are used and distribution is not restricted. Extended-desktop mode is out of scope, and revisiting it needs a new ADR.
