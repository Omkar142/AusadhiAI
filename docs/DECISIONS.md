# Implementation decisions (recorded separately from the immutable spec)

| # | Decision | Rationale / tradeoff | Status |
|---|---|---|---|
| D1 | Encrypted vault: AES-256-GCM (cryptography pkg) over versioned profile-scoped collections; 256-bit key in flutter_secure_storage (Android Keystore); HKDF-derived media key; atomic tmp+rename writes | Spec allows "SQLCipher-compatible library or independently reviewed equivalent" (DATABASE_SCHEMA). Vault is unit-testable on the VM and avoids unmaintained native SQLCipher plugin risk on current Flutter. Migration path to SQLCipher preserved via collection schema | Accepted for MOCK milestone; revisit before pilot |
| D2 | No state-management package; single ChangeNotifier controller | Spec: "choose one simple library (Riverpod candidate)". Controller pattern keeps dependencies minimal; Riverpod can be introduced without domain changes | Accepted |
| D3 | Mock AI: deterministic pattern extraction labelled MOCK; unmatched values stay null → clarifications | Guarantees "never invents doses" property is testable; photo-only/voice-only honestly produce clarifications (no OCR/ASR in mock) | Accepted |
| D4 | Alarm request codes: persistent sequential allocation (1001+) in vault `alarm_mapping` | Collision-safe per SCHEDULER_CONTRACT; never hash-derived alone | Implemented |
| D5 | Notification actions queued natively (SharedPreferences), drained on reconcile/foreground | Receiver cannot write Dart vault; queue is idempotent via client_action_id on drain | Implemented |
| D6 | Timezone: platform IANA id via Kotlin `TimeZone.getDefault().id` stored on schedule; DST gap occurrences flagged `dst_gap_needs_review`, not shifted | SCHEDULER_CONTRACT DST policy | Implemented (gap detection on device tz) |
| D7 | TTS: adapter + registry + verify-then-install implemented; no pack shipped in MOCK build until benchmark passes | Amendment §5: evaluate alternatives before BLOCKED; shipping an unbenchmarked pack would fake A6 | See docs/TTS_EVALUATION.md |
| D8 | Gradle/AGP/SDK pins come from Flutter 3.44 defaults (compileSdk/targetSdk 35+) | Spec: "chosen from tested dependency/Play requirements at implementation, not invented" | Recorded at build |
