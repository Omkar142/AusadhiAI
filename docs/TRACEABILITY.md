# Traceability matrix R01–R16 (MOCK_LOCAL milestone)

Status per gate vocabulary. Evidence paths are in-repo. A reference-oracle
pass is never counted as an app pass.

| Req | Implementation paths | Test evidence | Gate | Status |
|---|---|---|---|---|
| R01 chat-first capture + clarification | `features/chat_screen.dart`, `app_controller.dart`, `domain/mock_ai_provider.dart` | app_test (complete/incomplete flows); emulator screenshots (docs/evidence) | A1/A2 | PASS (mock tier) |
| R02 single API + local mock, zero network | `AiProvider` interface + `MockAiProvider`; gateway client `data/gateway_ai_provider.dart` | live diag ANALYZE_OK + app connected text sends (Dec 2026); photo pending alias deploy | A0/A5 | PASS (connected synthetic text); photo/voice live pending |
| R03 evidence-bound fields, deterministic review | `domain/safety_policy.dart`, `proposal_validator.dart`, `features/review_screen.dart` | domain_test: 16 vectors, domain-blocked example rejected | A3 | PASS (mock/synthetic) |
| R04 no AI advice/direct writes, no raw copy | templates in `core/l10n.dart`; actions only via controller | urgent-intent test (no draft); injection-shaped inputs not executed | A3 | PASS (mock) |
| R05 fixed recurrence + per-dose slots | `domain/scheduler.dart` | 16/16 spec vectors in Dart + ongoing horizon test | A3/A4 | PASS (calendar); DST device check pending |
| R06 durable offline alarms | Kotlin receivers + outbox in `app_controller.dart` | emulator: schedule/accept + intake; reboot test pending owner device | A4 | PARTIAL → emulator evidence; real-device reboot NOT_RUN |
| R07 encrypted local storage, deletion | `data/vault.dart`, `repository.dart`, settings delete | vault round-trip test; delete flow code | A7 | PASS (local crypto); independent review NOT_RUN |
| R08 founder-only secrets/deploy | no secrets in repo; owner deploys from own terminal (G2/G3 runbook) | owner deployed gateway Dec 2026; secret-pattern grep | A5/A7 | PARTIAL (live deploy done by owner; privilege audit NOT_RUN) |
| R09 auth/abuse/atomic budget | `services/gateway/` Worker (invite enroll, hashed tokens, atomic D1/memory budget, mode gate); app client `data/gateway_ai_provider.dart` | gateway 46/46 node tests; live diag enroll+analyze OK; load/replay tests NOT_RUN | A5/A7 | PARTIAL (live synthetic text proven; abuse load tests pending) |
| R10 local voice packs + safe fallback | `platform/sherpa_tts.dart` (sherpa-onnx+piper_phonemize), `platform/tts_engine.dart` registry | emulator synth logged (ready 3.6 s, synth 3.1 s/355k samples); WAV unit test | A6 | PARTIAL (en only; hi license-blocked) |
| R11 global language architecture | `core/l10n.dart`, `LANGUAGE_MATRIX.md` | en/hi templates exercised in tests/UI | A6/A8 | PARTIAL (en/hi); others unsupported |
| R12 accessibility + premium UI | `features/design.dart`, screens state matrix | widget test + screenshots + TalkBack manual pending | A1 | PASS (emulator visual QA); device TalkBack NOT_RUN |
| R13 consent + explicit mode, no real data in dev | onboarding mock banner; Settings Connected AI consent checkbox + synthetic-only disclosure (D13); server mode gate (D12) | controller consent/enroll tests; v4-04 screenshot | A7/A8 | PASS (synthetic tier) |
| R14 containment/rollback/incident | kill-switch design (network already off); rollback = revert commit | failure-mode notes in RELEASE_REPORT | A7/A9 | NOT_RUN (drill pending) |
| R15 clinical review + pilot | hazard register untouched; no pilot | — | A8/A9 | NOT_RUN |
| R16 no paid/public/extra provider | no spend, no publish, single-interface design | owner action ledger: none taken | A0/A9 | PASS (this cycle) |
