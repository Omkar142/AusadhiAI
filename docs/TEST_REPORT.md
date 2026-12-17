# Test report — MOCK_LOCAL + connected-mode milestones (updated 2026-12-17)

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
| `flutter test` (domain + app + regression + voice_pack + gateway provider/controller + Phase 7 expansion) | PASS — 84/84 (scheduler vectors, domain-blocked rejection, duplicate-key scan, mock flows, vault crypto, full confirm flow, §8 regressions, voice-pack manifest/downloader, gateway client contract incl. MIME sniffing/caps/error mapping/evidence remap, controller enroll/restore/disconnect/retry semantics, Phase 7: injection/conflict/uncertain/unknown-evidence adversarials, 8-code error-template matrix + client timeout, photo/voice upload flows, multi-turn clarification merge to confirmation) |
| `node --test` (services/gateway) | PASS — 40/40 (enroll/analyze/revoke, budget reservation + leases, mode gate, provider retry/timeout, text-evidence citation) |
| `flutter build apk --debug` | PASS after fixing permission_handler 13.x→11.4.0 (SDK 37 requirement vs SDK 35/36 toolchain) |
| `flutter build apk --release` (+ `--split-per-abi`) | PASS — universal 158.6 MiB, arm64 69.6 MiB, armeabi-v7a 58.1 MiB, x86_64 74.8 MiB; debug-signed test artifacts, SHA-256 recorded in RELEASE_REPORT |
| Emulator install + drive (adb taps/uiautomator) | PASS — v4 evidence set (`docs/evidence/v4/`): onboarding language chooser → chat home → Settings incl. Connected AI section (on-device-only state for this build) → typed sample → assistant read-back with missing start date clarified (never guessed) → Review & complete. Earlier cycles: confirmation card, Listen (sherpa synth 3.1 s, 355k samples), save, library/detail/routine/family/settings; `dumpsys alarm` 9 pending alarms. Screen recording: `docs/evidence/screen-recording-v3.mp4` |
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
