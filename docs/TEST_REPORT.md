# Test report — MOCK_LOCAL milestone (2026-12-16)

Environment: Windows host, Flutter 3.44.6 / Dart 3.12.2 / JDK 17 / Node 22.
Android SDK 35 + auto-installed 36/37 components; emulator `flutter_emulator`
(API 35, x86_64). No physical device was connected during this session —
owner real-device checklist items remain NOT_RUN (see RELEASE_REPORT).

## Commands actually run

| Command | Result |
|---|---|
| `python specs/evaluation/check_reference.py` | PASS — 16 finite-calendar reference vectors (package oracle, not app tests) |
| Spec checksum audit (39 entries in SHA256SUMS.txt) | PASS — 0 mismatches |
| `flutter analyze` | PASS — No issues found |
| `flutter test` (domain_test + app_test) | PASS — 10/10 (scheduler vectors 16/16 in Dart, domain-blocked example rejected, duplicate-key scan, mock complete→confirm / incomplete→blocked, urgent→no draft, vault round-trip hides plaintext + media encrypt/decrypt, full flow onboarding→confirm→10 occurrences→alarms accepted→intake taken/undo, incomplete cannot confirm, onboarding widget renders) |
| `flutter build apk --debug` | PASS after fixing permission_handler 13.x→11.4.0 (SDK 37 requirement vs SDK 35/36 toolchain) |
| `flutter build apk --release` | PASS — 50.8 MB, debug-signed test artifact |
| Emulator install + drive (adb taps/uiautomator) | PASS — onboarding → sample instruction → mock read-back → review (confirm enabled) → confirm → Medicines card → Routine today list; `dumpsys alarm` shows 9 pending alarms for `com.aushadhi.aushadhi_ai`; release APK has no INTERNET permission |
| Secret-pattern grep over `apps/mobile/lib` | PASS — only cryptography API identifiers, no credentials |

Build failures found and fixed in-cycle: cryptography 2.9 API mismatches,
record 7.x void start, permission_handler SDK-37 requirement (downgraded,
API-compatible), INTERNET permission merge (stripped in release manifest;
debug manifest re-adds it for DevTools — documented, no app network code).

## Not run (explicit)

Real-device reboot/permission-revocation/TalkBack/TTS benchmarks;
camera capture on hardware; voice-note recording on hardware (emulator
mic untested); DST transition on device; backup/restore; penetration test;
live AI smoke (owner gates G2/G3 not started). Statuses in
docs/RELEASE_REPORT.md and docs/TRACEABILITY.md.
