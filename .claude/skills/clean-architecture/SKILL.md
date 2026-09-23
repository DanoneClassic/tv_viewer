---
name: clean-architecture
description: Layer rules for mac/ (SwiftPM targets) and tv/ (Gradle modules), how tools/archlint (the project's import-linter equivalent) reports violations, and how to fix them with ports, adapters and moving code. Use when adding imports/modules or when make arch fails.
---

# Clean architecture

## Layers (dependencies point inward)
```
App ──▶ Presentation ──▶ Domain ◀── Infrastructure ──▶ Protocol
```
| Layer | Mac target | TV module | Allowed imports |
|---|---|---|---|
| Domain | `CastDomain` | `:domain` | Foundation / kotlin stdlib, kotlinx-coroutines-core |
| Protocol | `CastProtocol` | `:protocol` | Foundation, CryptoKit / kotlin stdlib, kotlinx.serialization (ADR-005), java.security, javax.crypto |
| Infrastructure | `CastInfrastructure` | `:transport`, `:platform` | Domain, Protocol, platform SDKs |
| Presentation | `CastPresentation` | `:presentation` | Domain, SwiftUI or Compose, Observation / androidx.lifecycle |
| App | `TVCastApp` | `:app` | everything |

Enforcement happens in two places:
1. **At compile time:** SwiftPM `dependencies:` and Gradle `implementation(project(...))` only list the allowed edges.
2. **`make arch`:** `tools/archlint` scans `import` statements and checks them against `tools/archlint/layers.toml`. It catches forbidden *framework* imports that the build graph cannot, such as `import Network` in `CastDomain` or `android.*` in `:protocol`.

## `layers.toml` (sketch)
```toml
[[layer]]
name = "domain"
paths = ["mac/Sources/CastDomain", "tv/domain/src/main"]
allow = ["Foundation", "kotlin.*", "kotlinx.coroutines.*", "java.util.*"]
[[layer]]
name = "protocol"
paths = ["mac/Sources/CastProtocol", "tv/protocol/src/main"]
allow = ["Foundation", "CryptoKit", "kotlin.*", "java.nio.*", "javax.crypto.*", "java.security.*"]
forbid_layers = ["domain", "infrastructure", "presentation", "app"]
```
Output: `mac/Sources/CastDomain/SenderSession.swift:3 domain imports 'Network' (not allowed)`.

## Fixing violations

| Violation | Fix |
|---|---|
| Domain needs time, randomness or sockets | Define a **port** in Domain (`protocol Clock { var now: Instant { get } }`), implement it in Infrastructure, and inject it in App |
| Domain needs a wire type | Domain defines its own value type (`StreamConfig`). Infrastructure maps it to and from `ControlMessage.streamStart`. Do not import Protocol into Domain |
| Presentation calls an adapter directly | The ViewModel depends on a use case or port from Domain. The App wires the adapter in |
| Protocol needs a domain concept | Usually the code is in the wrong place. Wire codecs stay in Protocol, and policy (when to request a keyframe) is decided in Domain or Protocol by pure functions |
| A shared helper is needed by two layers | Put it in the innermost layer that makes sense, or duplicate small pure code. Never create a "Common" or "Utils" module that everyone imports |
| An Android type leaks into `:transport` | Wrap it behind an interface in `:transport` or `:domain` and implement it in `:platform` |

Never silence archlint with an ignore entry. The only exception is `tools/archlint/exceptions.toml` with an ADR reference, and the quality-gate rejects any exception without one.
