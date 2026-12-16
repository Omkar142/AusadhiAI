# Technical architecture

## System boundary
Flutter application owns local records, media, scheduling and TTS. Cloudflare Worker is a narrow authenticated, stateless AI gateway with one provider adapter. LLM is a proposal generator; it cannot write medication records or schedule alerts. User action and deterministic policy authorize mutations. No cloud health storage in V1. D1 optional for private staging auth/token hashes, invites and counters only. No cloud sync, R2, FCM or separate voice/vision/translation APIs required. No shared customer token in app. No third-party analytics SDK.

```text
Flutter chat/camera/mic -> local encrypted evidence + explicit AI consent
                         -> HTTPS authenticated Worker -> single approved multimodal provider
                         <- schema-constrained proposal (untrusted)
Domain validator -> clarification or review -> explicit user confirmation
 -> encrypted SQLite version/event transaction -> Android AlarmManager + notification
 -> local TTS pack -> encrypted cached audio -> offline playback
```

## Proposed repo layout (adapt safely if existing)
```
AGENTS.md
specs/ (this package)
apps/mobile/lib/{app,core,features/{chat,medicines,routine,profiles,settings},domain,data,platform,l10n}
apps/mobile/android/ (native alarm receiver, boot/time handling, permission)
apps/mobile/test/ ; apps/mobile/integration_test/
services/gateway/src/{index,auth,limits,providers,schemas,redaction,errors}
services/gateway/test/ ; services/gateway/migrations/ (auth only)
contracts/ ; evaluation/ ; scripts/ ; docs/evidence/ ; .github/workflows/
```
Flutter state management choose one simple library (Riverpod candidate); repositories/use cases separate from widgets; typed results; no clinical rules in UI; migrations with rollback/backup strategy. Android min/target/compile SDK chosen from tested dependency/Play requirements at implementation, not invented. Pin runtime/package versions, record toolchain and licenses. Prefer stable versions; isolate native interfaces for future iOS.

## Modes
MOCK_LOCAL default: zero network, fixtures and fake provider conspicuously labeled. CONNECTED_SYNTHETIC: private staging, only fictional data, explicit owner gate and single API. REAL_DATA: disabled by default at server and client, only approved release config after clinical/privacy/security gates; no hidden toggle or fallback. A remote server cannot technically prove arbitrary media is fictional; restrict staging to enrolled trusted testers and instruct them not to upload actual data. Do not claim a client checkbox enforces data classification. Never put real data in test or dev environments.

## Interfaces
`AiProvider.analyze(request)->Proposal` (one implementation + mock); `MedicationRepository` transactions, `EvidenceRepository` encrypted files; `SafetyPolicy.evaluate(proposal, evidence, currentVersion)` returns blockers; `ReminderScheduler.reconcile(profile, version, now, timezone)`; `TtsEngine.supports(locale), synthesize(approvedText), play(cache)`; `VoicePackRegistry` validated metadata; `AuthClient` enrollment/revocation. Use bounded JSON, exact schema, request id, cancellation/timeouts, typed errors, no arbitrary tools. Maintain finite context (current evidence and relevant record only) not whole chat history. No embedding requirement. Worker validates provider response and app repeats local domain checks. Provider model/version in config and provenance, no automatic cross-provider fallback.

## Auth and limits
Mock works without login. Private staging gateway requires random short-lived enrollment invites (server stores hash only; atomic single use, expiry), opaque high-entropy revocable device session token stored via OS-backed secure storage; session expiry and re-enrollment, no shared master secret in APK. D1 stores token/invite hashes, expiry, revoked status and nonclinical rate counters. Admin creates invitations using separately authorized founder-only admin flow, never public endpoint. Rate limit enrollment by IP and invite, inference by token and global budget; reject before provider calls. Consider established auth provider before public rollout; independent review of custom auth. No health data in D1. Validate TLS and disallow cleartext. Do not enable anonymous inference even on staging. If auth unavailable, local mock only.

## Alarm semantics
Store schedule clinical timing separate from user alert clock; explicit IANA zone and travel/timezone change review policy. Support daily, selected weekdays, every N days from explicit start, one-time when explicitly instructed. Other schedules save draft if unsupported. Use one-shot alarm per next occurrence (bounded horizon, reschedule) with stable occurrence ID profile+medication+version+nominal local timestamp; handle DST gaps/overlaps with explicit policy, no duplicate or silently altered clinical interval. Distinguish calendar recurrence from elapsed intervals. Avoid exact scheduling claims until Android permission checked; handle notification permission, exact alarm revocation, reboot after unlock, app updates, clock/timezone change, Doze, battery optimization and OEM constraints. Inexact fallback labeled delayed, never hide lost permission. Reconcile at foreground/start and relevant broadcasts. Android force-stop, powered-off phone and DND may prevent delivery; inform user. No alarm firing catch-up dose advice; log unknown status. Notification actions validate occurrence version/idempotency. Stop/edit cancels stale future events and cached audio. Test using injected clock, device/emulator and real device.

## Reliability/cost
No model call for routine, intake, cache playback or local search. Compress media locally, strip EXIF, no arbitrary URL fetch, caps: 2 images <= 2 MiB each after compression; voice <= 60 seconds / 4 MiB; <= 10 MiB request, max bounded context/output; confirm official limits and adjust downward. Timeouts and capped retry only on transient errors (never retry unbounded or duplicate side effects). Rate and global daily budget fail closed; avoid provider-side billing surprises (no auto-upgrade). Display AI unavailable while local data remains usable. No user-created external network calls from model. Development default provider disabled. Re-evaluate integration if audio format/structured output combination unsupported; use same API with supported encodings, not silent extra provider.

## V1.1 normative refinements
Use SCHEDULER_CONTRACT.md for typed slots, crash-safe reconciliation and timezone decisions. Use AI_OUTPUT_AND_TRUST.md for clinical templates, source binding and stale response protection. Use RELEASE_AND_OPERATIONS.md for founder-only deploy, atomic budget reservation, data lifecycle and rollback. A public/connected environment must not rely on the agent's CLI access. No change to the one-provider/no-cloud-medical-store baseline.
