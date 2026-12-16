# Normative requirements and evidence traceability

Every requirement maps to implementation paths, test IDs and artifacts in `docs/TRACEABILITY.md` maintained by agents. Initial status NOT_RUN. A pass on this package's reference tests is not a pass on the app. No gate is self-certified by an agent where human approval is required.

| ID | Requirement | Evidence / gate |
|---|---|---|
| R01 | Chat-first photo/voice/text with honest drafts, retry and clarification | end-to-end capture/review; screenshots; A1/A2 |
| R02 | Single official multimodal runtime API; local mock without network | network audit, synthetic provider smoke; A0/A5 |
| R03 | Evidence-bound exact instruction fields and deterministic review | schema tests; safety matrix; A3 |
| R04 | No AI clinical advice or direct writes, no raw model medical copy | adversarial text, injection, action replay; A3 |
| R05 | Fixed calendar recurrence and per-dose slots; no guesses | reference vectors, production property tests, DST; A3/A4 |
| R06 | Durable offline alarms with cancellation, recovery and reporting | real-device checklist + reconciliation crash tests; A4 |
| R07 | Private encrypted local storage and isolation/deletion | backup/restore, migration, profile and media tests; A7 |
| R08 | Founder-only secrets and secret-bearing deployment permissions | privilege audit, signed review, scans; A5/A7 |
| R09 | Auth, abuse, atomic global budget, request bounds | concurrent load and replay tests; A5/A7 |
| R10 | Local voice packs, protected critical spoken values, safe fallback | licenses, native reviews, offline device benchmark; A6 |
| R11 | Global architecture and capability-specific language release | locale matrix, reviewers, unsupported locale tests; A6/A8 |
| R12 | Accessibility and premium minimal usable UI | actual screenshots, TalkBack, 200% text, RTL, usability; A1 |
| R13 | Consent, explicit local/remote mode, no real-data in dev | network inspection, consent revocation, legal review; A7/A8 |
| R14 | Operational containment, rollback, incident response | failure simulation and recovery runbook; A7/A9 |
| R15 | Independent clinical review and monitored private pilot | review signoffs and risk register; A8/A9 |
| R16 | No paid/public actions or additional provider without approval | owner action ledger; A0/A9 |

For each ID record code path, test command, actual outcome, reviewer, evidence location, commit, failure impact, release scope. Change contract versions through explicit decision and tests. CI should fail for missing P0 traceability or changed contracts without tests. Do not manufacture reports; use NOT_RUN/BLOCKED. Independent reviewers may reject a formally passing test set.
