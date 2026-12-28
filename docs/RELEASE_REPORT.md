# Release report — MOCK_LOCAL milestone (2026-12-16)

**Tier achieved: local mock readiness.** Mock (on-device simulated AI) —
not connected AI, not clinical-pilot ready, not public-production ready.
No owner credentials were requested or used; no money spent; nothing
published or deployed.

## Artifact

- `aushadhi-ai-connected-release-debugsigned.apk` (repo root; supersedes the
  Dec 17 mock artifact — built from pubspec `1.0.0+4016` with
  `--dart-define=GATEWAY_URL` set; also
  `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`)
- Size 166,376,161 bytes (158.7 MiB, all ABIs + bundled English Piper voice)
  · SHA-256 `CC04E2973205E5262E256FBD2E6754969FE7494F03B78B85CCD1288997EF33A9`
  Per-ABI splits: arm64-v8a 69.6 MiB · armeabi-v7a 58.1 MiB · x86_64 74.8 MiB
  (see `docs/APK_SIZE_ANALYSIS.md`). This build was produced **without**
  `GATEWAY_URL`, so it runs fully on-device; connected mode (D13) activates
  only in builds compiled with `--dart-define=GATEWAY_URL=https://…`.
- Evidence: `docs/evidence/screenshots/v3-*`, `screen-recording-v3.mp4`,
  `docs/evidence/v4/` (2026-12-17: onboarding, chat home, settings incl.
  Connected AI on-device state, chat→review flow on emulator),
  `docs/UI_UX_CHANGE_REPORT.md` (redesign + QA fixes), `docs/TTS_EVALUATION.md`
- Debug-signed test artifact (template signing config) — **not** store-ready.
  Owner signing (G6) remains owner-only.
- Debug APK (157 MB) also built; release APK preferred for testing
  (no INTERNET permission, tree-shaken icons).

## Acceptance gates

| Gate | Status | Basis |
|---|---|---|
| A0 scope/toolchain | PASS | audit, pinned lockfile, licenses inventory, mock default, no paid services |
| A1 real UI | PASS (emulator) | actual screenshots docs/evidence/screenshots 01–08; functioning chat/review/medicines/routine |
| A2 local vertical slice | PASS (emulator) | typed sample → mock proposal → review → encrypted save → 9 native alarms → intake UI |
| A3 safety | PASS (synthetic suite) | 16 vectors, adversarial/domain-blocked rejection, no auto-activation; independent clinical review still NOT_RUN (A8) |
| A4 offline reliability | PARTIAL | emulator alarm registration proven; reboot/time-change/permission-revoked on real device NOT_RUN |
| A5 AI integration | PARTIAL | Owner deployed gateway (G2/G3): diag enroll+analyze ANALYZE_OK and live app text sends produce template clarifications; photo/voice live runs pending media-alias deploy (D17) + load/replay tests |
| A6 voice/localisation | PARTIAL | en Piper pack synthesizes+plays offline on emulator (3.1 s full read-back, SHA-verified); hi blocked on IITM license verification + native review; od unsupported (no Piper asset); real-device metrics NOT_RUN |
| A7 security/privacy | PARTIAL | local encryption + scans pass; independent review/pen test/provider approval NOT_RUN |
| A8 clinical+language | NOT_RUN | qualified reviewers required; none engaged in this cycle |
| A9 distribution | NOT_RUN | owner signoff, signing, Play review all pending |

## Owner next actions (only when you choose; nothing blocks the mock demo)

1. Install the APK on your phone and run the device checklist: reboot
   after unlock, deny/revoke exact-alarm + notification permissions,
   camera/mic permission flows, TalkBack pass, 200% text — return only
   non-sensitive pass/fail notes.
2. G1 private GitHub repo (browser OAuth) if you want remote backup of this repo.
3. Later gated cycle: G2 Cloudflare staging login → G3 `GEMINI_API_KEY`
   as Worker secret (your terminal/dashboard only) → connected-synthetic
   smoke with fictional data only.
4. Engage independent clinical + security reviewers before any real-data pilot (A8).

Known limitations: mock extraction is pattern-based (photo/voice without
text produce clarifications, not recognition); English TTS pack ships,
Hindi/Odia voice still blocked (see TTS_EVALUATION Phase 3 audit);
exact-alarm permission off by default on modern Android (app degrades
honestly and labels it); inexact alarms may be batched by the OS.
