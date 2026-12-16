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
| `flutter test` (domain + app + regression) | PASS — 20/20 (scheduler vectors 16/16, domain-blocked rejected, duplicate-key scan, mock flows, vault crypto, full confirm flow with future-only alarm count, §8 regressions: doseSummary completeness, native language labels, 12h/friendly dates, future/duplicate logging guards, past-only history, correction draft, draft persistence across restart, WAV encoder header, onboarding widget) |
| `flutter build apk --debug` | PASS after fixing permission_handler 13.x→11.4.0 (SDK 37 requirement vs SDK 35/36 toolchain) |
| `flutter build apk --release` | PASS — 50.8 MB, debug-signed test artifact |
| Emulator install + drive (adb taps/uiautomator) | PASS — onboarding (sticky Continue, unified languages) → chat welcome → sample → confirmation card → Listen (sherpa synth 3.1 s, 355k samples) → save → library/detail/routine/family/settings; `dumpsys alarm` 9 pending alarms; release APK has no INTERNET permission. Screen recording: `docs/evidence/screen-recording-v3.mp4` |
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
