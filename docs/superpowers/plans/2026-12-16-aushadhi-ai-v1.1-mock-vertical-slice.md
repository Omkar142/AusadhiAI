# Aushadhi AI V1.1 — Mock Vertical Slice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Credential-free MOCK_LOCAL Android APK proving the full local vertical slice (chat/photo/voice/text → mock extraction → clarification → deterministic safety review → explicit confirmation → encrypted local save → offline Android alarms → intake logging), with production-compatible interfaces for later connected-synthetic mode.

**Architecture:** Flutter owns encrypted local records, deterministic scheduling, and local TTS adapters. The (future) single official multimodal API is an untrusted proposal generator behind `AiProvider`; deterministic local `SafetyPolicy` + approved templates + explicit snapshot-bound user confirmation authorize every mutation. No cloud health storage, no separate OCR/ASR/translation/TTS APIs.

**Tech Stack:** Flutter 3.44.6 / Dart 3.12.2, Android Kotlin AlarmManager, SQLCipher-compatible encrypted local storage (see DECISIONS), Sherpa-ONNX-compatible local TTS candidate evaluation, Cloudflare Worker gateway deferred to gated follow-on cycle.

## Global Constraints (verbatim locks)

- Patient-owned, chat-first, Android-first; one official multimodal runtime API; on-device open-source/appropriately-licensed TTS; deterministic offline scheduling; local-first private data. No institutional participation, OCR dependency, diagnosis, prescriptions, automated dose inference, paid voice APIs (`AGENTS.md:3`).
- Spec archive immutable; decisions recorded in `docs/DECISIONS.md`. Stricter safety/privacy rule wins conflicts.
- Never request/read/log/commit credentials; agents have no secret-bearing deploy/signing capability (`AGENTS.md:6,19-20`).
- Mock conspicuously labelled; no mock presented as live; no fabricated evidence; statuses PASS/FAIL/BLOCKED/NOT_RUN only.
- English+Hindi validated first; Odia in early feasibility; all 22 scheduled Indian languages target framework; per-capability language records; no unvalidated clinical language claims.
- Premium WhatsApp × ChatGPT UI is an acceptance gate (A1), verified with actual screenshots.
- Recurrence: typed `daily|weekdays|every_n_days|once` only; no guesses; unresolved material unknowns → draft/clarification reminder, never a medication reminder (`SCHEDULER_CONTRACT.md`, `SAFETY_POLICY.md`).

## Owner-approved amendments (2026-12-16)

Vertical-slice-first; new sibling repo; MOCK_LOCAL APK; emulator + real device; OpenCode lead; multilingual enforcement (§2); premium UI MAX (§3); mock-to-live production-compatible interfaces (§4); local open-source TTS with candidate alternatives before BLOCKED (§5); maximum credential protection (§6); no shortcuts/fabrication (§7); autonomous execution with isolated branches/worktrees and integration review (§8).

## Tasks (mapped: TASKS.md T00–T21, gates A0–A9, R01–R16)

- **Phase 0 / T00 / A0:** repo, specs copy + SHA256 verify (39 files, 0 mismatches), reference oracle run (16 PASS), toolchain record, license audit, git init, CI lint/test/secret-scan.
- **Phase 1 / T01–T03,T15 / A0:** Flutter shell, design tokens/themes, l10n framework, domain types (schema 1.1), encrypted store, mock provider, strict local validation.
- **Phase 2 / T04–T06,T16–T17 / A1–A4:** capture (camera/photo/voice/text), clarification, review/confirm, typed scheduler + outbox, Kotlin alarms, intake logging, manual entry.
- **Phase 3 / T07,T10 / A6-partial:** TTS candidate benchmarks (Kokoro/Piper/Supertonic/AI4Bharat/Sherpa-ONNX), en/hi packs, Odia feasibility; registry + encrypted cache; honest unsupported states.
- **Phase 4 / T17,T20 / A4,A1:** reliability (reboot/permission/timezone/DST/crash), accessibility + state matrix + screenshot QA.
- **Phase 5 / T11,T21:** evidence pack, traceability R01–R16, release report, debug APK. A5/A7-real/A8/A9 remain NOT_RUN pending owner gates and independent review.
