# V1.1 engineering audit and decision record

**Status:** approved-for-implementation candidate, not an implemented or certified product. Audit of V1.0 files, not of running application. Scope: strengthen production engineering without increasing the default runtime API count, institutional dependency or prototype spending.

| Finding in V1.0 | V1.1 resolution | Priority |
|---|---|---|
| One alert time per schedule and free-form frequency cannot safely express multiple daily administrations or different meal relationships | Explicit per-administration slots, typed recurrence, exact values, date/zone policy; migration and reference cases | P0 |
| Model reply is unconstrained free text, even though writes are gated | Never present model-generated medication directions as authoritative; typed intents, templates, evidence references, independent source validation and no raw replies on clinical paths | P0 |
| Agent is told not to inspect secrets, but deployment permissions can allow malicious code to read them at runtime | Separate privileged deployment/signing owner from coding agents, reviewed immutable release candidate, credential isolation and owner-only secret-bearing deployments | P0 |
| Per-device limits and global budget are described but atomic reservation/replay behavior unspecified | Server-side durable transactional reservations, request idempotency, no bypass via concurrent requests; no patient content in quota ledger | P0 |
| Scheduler has an outbox concept but lacks explicit crash and stale-event behavior | Durable reconciliation, occurrence state machine, independent expected vs observed delivery, notification action and version tests | P0 |
| Fixtures are narrative assertions; no explicit traceability across gates or machine-checkable examples of schedule semantics | Normative requirements IDs, structured acceptance vectors, executable reference checker and release evidence requirements | P0 |
| Visual specification strong but no concrete empty/loading/repair state matrix or design QA scorecard | End-to-end UX states, accessibility/visual review and real device screenshots | P1 |
| Data lifecycle and rollout policies need actionable deletion, recovery, migration, monitoring and rollback controls | Local-first lifecycle, no false cloud recovery, feature kill switch without affecting saved alarms, independent security/clinical gates | P0 |
| Language breadth risks false claims or unsupported offline speech | Separate locale capabilities, explicit support levels, reviewed fallback and pack trust/rollback | P0 |

Unchanged: one official multimodal API (Gemini candidate), local TTS, Flutter Android-first, local encrypted SQLite, narrow Worker, no mandatory OCR/doctor/pharmacy integrations, no paid API requirement for synthetic prototype. D1 is permissible for gateway authentication/counters only. No broad new service, custom foundation model, vector DB, cloud health store or institutional dependency. All 22 scheduled Indian languages remain target, not a release claim.

Design choices made for this upgrade: no complex/taper/PRN/as-needed medication auto-scheduling; explicit fixed calendar slots only, no automatic interval inference. General chat is nonclinical; critical instructions rendered deterministically. Owner-only deployments after authorization; if this is inconvenient, security is not silently weakened. Reference implementation is a test oracle, not clinical logic or application code.

Read V1.1 as a complete replacement; do not merge older contracts into it. No claim of perfect security, clinical safety, language accuracy, model suitability or actual release readiness. All app tests are NOT_RUN until coding agents produce evidence.
