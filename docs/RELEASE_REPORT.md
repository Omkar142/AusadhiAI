# Release report — MOCK_LOCAL milestone (2026-12-16)

**Tier achieved: local mock readiness.** Mock (on-device simulated AI) —
not connected AI, not clinical-pilot ready, not public-production ready.
No owner credentials were requested or used; no money spent; nothing
published or deployed.

## Artifact

- `aushadhi-ai-mock-release-debugsigned.apk` (repo root, git-ignored;
  also `apps/mobile/build/app/outputs/flutter-apk/app-release.apk`)
- Size 164,605,949 bytes (157 MB, all ABIs + bundled English Piper voice)
  · SHA-256 `5BACFFBF716FB1F4EF74ED5D3A2C9DC131D23C3954580E176BD0D3F50738FD44`
- Evidence: `docs/evidence/screenshots/v3-*`, `screen-recording-v3.mp4`,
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
| A5 AI integration | NOT_RUN | interface ready; live API awaits owner G2/G3 |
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
text produce clarifications, not recognition); no TTS pack shipped;
exact-alarm permission off by default on modern Android (app degrades
honestly and labels it); inexact alarms may be batched by the OS.
