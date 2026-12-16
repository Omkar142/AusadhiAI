# Implementation ledger — initial state

All entries NOT_STARTED; update with commit, owner, status, tests, blockers. No tasks have been implemented by generation of this specification.

| ID | Work | Lead | Dependencies | State |
|---|---|---|---|---|
| T00 | Repo/environment/license audit | Codex | none | NOT_STARTED |
| T01 | Flutter shell, localization, design system | OpenCode GLM + Codex review | T00 | NOT_STARTED |
| T02 | Domain types, encrypted local DB, evidence | Codex | T00 | NOT_STARTED |
| T03 | Mock AI and schema validator | OpenCode DeepSeek | T02 contracts | NOT_STARTED |
| T04 | Camera/mic/chat/review UX | OpenCode GLM | T01,T02,T03 | NOT_STARTED |
| T05 | Deterministic safety/version engine | Codex | T02,T03 | NOT_STARTED |
| T06 | Android alarms/intake/reconciliation | Codex + bounded OpenCode task | T05 | NOT_STARTED |
| T07 | Local TTS and packs | Codex | T01,T02,T05 | NOT_STARTED |
| T08 | Worker gateway auth, caps, mock | OpenCode DeepSeek + Codex security review | T03 | NOT_STARTED |
| T09 | Official single model adapter | Codex | T08,G2/G3 when live | NOT_STARTED |
| T10 | Localization matrix and evaluations | All on disjoint tasks | T03,T04,T07 | NOT_STARTED |
| T11 | Security/QA/actual screenshots/APK | Codex | T01–T10 | NOT_STARTED |
| T12 | Owner real-device synthetic test | Owner + Codex | T11,G4 if connected | NOT_STARTED |
| T13 | Clinical/privacy review and pilot | Owner + qualified reviewers | A7/A8,G5 | NOT_STARTED |
| T14 | Release and store | Owner + Codex | A9,G6 | NOT_STARTED |

Record changes in docs/DECISIONS.md, evidence in docs/evidence/. Update gate status only with actual evidence. If credential blocked, continue mock work, never request secret. Owner can choose to stop after synthetic prototype.

## V1.1 additions (all NOT_STARTED)
| ID | Work | Dependencies |
|---|---|---|
| T15 | Typed recurrence and slots, contract 1.1, reference vectors | T02,T03 |
| T16 | Safe clinical template renderer, evidence binding, stale-response rejection | T03,T05 |
| T17 | Durable outbox, crash/reboot/permission and timezone tests | T06,T15 |
| T18 | Atomic gateway reservation and replay/abuse load tests | T08 |
| T19 | Owner privilege isolation, deployment/signing review and SBOM | T08,T11 |
| T20 | UX state matrix, accessibility, backup/deletion and incident drill | T04,T11 |
| T21 | Traceability, hazard register, independent review and release gates | T10–T20 |
No app work claimed. Track each R01–R16 and evidence.
