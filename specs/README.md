# Aushadhi AI | Master Production Engineering OS V1.1
**Date:** 16 December 2026 • **Owner:** Omkar • **Status:** implementation specification, not an implemented or clinically validated app.

## Start here
1. Extract this archive to an empty private project directory (or inspect your existing repo first). Place `AGENTS.md` at the repository root and keep the other specification files together. Do not overwrite existing work.
2. Open that directory in Codex. Paste the contents of `MASTER_BUILD_PROMPT.md` as the first instruction. OpenCode can use the same file and `AGENTS.md` on assigned branches.
3. Start in mock mode. No account, API key, credit card or cloud service is needed to implement the local mock app. Do not give coding agents credentials. When a credential gate is reached, follow `SECURE_CREDENTIAL_SETUP.md` in your **own browser or terminal**, not in an agent transcript. Return only the gate ID and completion status.
4. Ask Codex to maintain `TASKS.md`, an implementation evidence ledger, and a release report. A build is not production-ready just because it compiles.
5. Review screenshots and install a debug/test APK on your own Android phone. Use fictional medicine data only until the separate real-data release gate is approved.

## Package map
- `AGENTS.md` — non-negotiable agent instructions.
- `MASTER_BUILD_PROMPT.md` — execution order and quality gates.
- `PRD.md`, `UI_UX_SPEC.md` — product, screens, design and interaction.
- `ARCHITECTURE.md`, `DATABASE_SCHEMA.md`, `API_CONTRACTS.md` — code and data contracts.
- `AI_INTELLIGENCE.md`, `MULTILINGUAL_TTS.md` — one multimodal API, local voice packs and evaluation.
- `SAFETY_POLICY.md`, `SECURITY_PRIVACY.md`, `SECURE_CREDENTIAL_SETUP.md` — safety and security requirements and founder-only gates.
- `EVALUATION_SUITE.md`, `ACCEPTANCE_GATES.md`, `DEPLOYMENT.md`, `TASKS.md` — verification, rollout and tracking.
- `contracts/` and `evaluation/` — starter machine-readable contract and synthetic evaluation cases; not certified clinical benchmarks.
- `templates/` — configuration examples containing no secrets.
- `REFERENCES.md` — official technical references; verify versions at implementation.
- `assets/` — conceptual visual reference if included; not a final UI asset.

**Budget rule:** ₹0 target for synthetic-data prototype using existing hardware and authorized free quotas. No paid plan, external deployment, purchases, production distribution, or real-patient data without separate owner approval. Security controls reduce risk; they cannot guarantee immunity from hacking or leakage.

## V1.1 upgrade
Start with `START_HERE.md` and `UPGRADE_AUDIT.md`. The new normative files cover scheduling, AI trust, operations, UX QA, traceability and hazards. Reference test results are in `PACKAGE_VALIDATION.md`.
