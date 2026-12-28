# Implementation ledger (repo copy — specs/TASKS.md remains the immutable baseline)

| ID | Work | State | Evidence |
|---|---|---|---|
| T00 | Repo/environment/license audit | DONE | DECISIONS.md, DEPENDENCIES_AND_LICENSES.md; spec SHA256 39/39 |
| T01 | Flutter shell, localization, design system | DONE | features/design.dart, onboarding; screenshots 01–02 |
| T02 | Domain types, encrypted local DB, evidence | DONE | domain/models.dart, data/vault.dart (D1) |
| T03 | Mock AI and schema validator | DONE | mock_ai_provider.dart, proposal_validator.dart; tests |
| T04 | Camera/mic/chat/review UX | DONE | chat_screen.dart, review_screen.dart; emulator flow |
| T05 | Deterministic safety/version engine | DONE | safety_policy.dart, snapshot-bound confirm |
| T06 | Android alarms/intake/reconciliation | DONE (emulator) | Kotlin receivers; dumpsys 9 alarms |
| T07 | Local TTS and packs | PARTIAL | en Piper shipped+benchmarked on emulator; hi license-blocked; see TTS_EVALUATION.md |
| T08 | Worker gateway auth/caps/mock | DONE (live deploy by owner Dec 2026; diag enroll+analyze OK) | services/gateway; photo path pending alias deploy |
| T09 | Official single model adapter | DONE (text live via app + diag; photo pending alias deploy) | GeminiProvider + prompt contract; see DECISIONS D15/D17 |
| T10 | Localization matrix + evaluations | PARTIAL | LANGUAGE_MATRIX.md (en/hi internal) |
| T11 | Security/QA/screenshots/APK | DONE (emulator) | TEST_REPORT.md, screenshots 01–08 |
| T12 | Owner real-device synthetic test | NOT_RUN | RELEASE_REPORT owner checklist |
| T13 | Clinical/privacy review + pilot | NOT_RUN | requires A7/A8 reviewers |
| T14 | Release and store | NOT_RUN | requires A9 + G6 owner signing |
| T15 | Typed recurrence/slots 1.1 + vectors | DONE | scheduler.dart; 16/16 Dart vectors |
| T16 | Safe templates, evidence binding, stale rejection | DONE | l10n.dart templates; revision/snapshot binding |
| T17 | Durable outbox, crash/reboot/tz tests | PARTIAL | outbox implemented; device crash/reboot NOT_RUN |
| T18 | Atomic gateway reservation tests | DEFERRED | gated cycle |
| T19 | Owner isolation, deploy review, SBOM | PARTIAL | no secret-bearing code; SBOM pending release cycle |
| T20 | UX state matrix, a11y, deletion/incident drill | PARTIAL | states implemented; TalkBack/device drill pending |
| T21 | Traceability/hazards/gates | DONE (mock tier) | TRACEABILITY.md, RELEASE_REPORT.md |
