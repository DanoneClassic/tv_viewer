# Equivalent mutants

| file:line | mutator | why equivalent |
|---|---|---|
| tv/domain/src/main/kotlin/dev/tvcast/domain/ReceiverSession.kt:43 (`dispatch`, `is Streaming ->`) | RemoveConditionalMutator_EQUAL_IF (replaced with true) | Last branch of an exhaustive `when` over the sealed `SessionState`; when it is reached every other subtype has already been ruled out, so the type check can only be true (the compiler's fallback `NoWhenBranchMatchedException` is unreachable). |
| tv/domain/src/main/kotlin/dev/tvcast/domain/SessionModel.kt:58 (`HelloReceived.getSenderName`) | EmptyObjectReturnValsMutator (NO_COVERAGE) | `senderName` is carried from HELLO for the presentation layer (T3.3 pairing screen); no domain decision reads it, so no domain behaviour can observe the mutant. |
| tv/domain/src/main/kotlin/dev/tvcast/domain/SecretGenerators.kt:7 (`Nonce.getBase64`) | EmptyObjectReturnValsMutator (NO_COVERAGE) | `Nonce` is a `@JvmInline value class`; Kotlin callers read the unboxed `String` directly, so the boxed getter PIT mutates is never invoked from Kotlin code (tests do read `nonce.base64`, which compiles to the unboxed value). |
