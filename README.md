# Aushadhi AI — implementation repo (V1.1)

Patient-owned, chat-first, Android-first medication memory: snap a photo,
send a voice note, or type what you were told; reviewed structured read-back;
encrypted on-device memory; deterministic offline reminders; local voice
when validated. See `specs/` (immutable V1.1 Engineering OS, read-only
reference) and `docs/superpowers/plans/2026-12-16-aushadhi-ai-v1.1-mock-vertical-slice.md`.

## Current milestone: MOCK_LOCAL (credential-free)

```powershell
cd apps\mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release   # debug-signed test artifact; not store-ready
```

The mock provider is deterministic and on-device; **nothing is sent
anywhere** and the release APK declares no INTERNET permission. All
simulated responses are labelled MOCK in-app. Connected mode (single
official multimodal API via owner-deployed Cloudflare Worker) is a
separate gated cycle — see `docs/RELEASE_REPORT.md` for gate statuses
and owner actions (G1–G6). No live provider, no real patient data, no
spend, no publication without explicit owner authorization.

Layout: `apps/mobile` (Flutter + Kotlin alarms), `services/gateway`
(contract stub for the gated cycle), `specs/`, `evaluation` fixtures via
`specs/evaluation/`, evidence in `docs/`.
