# Backend and domain contracts

Base `/v1`, HTTPS only, versioned JSON. Remote requests are consented, scoped, minimal and authenticated. Device token stored in OS secure store; server stores digest. No health content in URLs, headers, error logs or telemetry. Request id random, not patient identifier. No public inference.

| Route | Purpose / response |
|---|---|
| GET /healthz | Minimal liveness, no account/model secrets, no stack traces |
| POST /v1/enroll | One-time high-entropy invite in body -> opaque expiring device token, atomic consume, generic invalid response; no auth except strict enrollment limits |
| POST /v1/analyze | Bearer device token; text + inline image/audio + scoped context + locale, user consent metadata; returns validated proposal or typed error; no writes to health records |
| POST /v1/revoke | Authenticated token revocation; clear local credential; local app remains usable |

Admin invite creation via separately authorized command/dashboard workflow; no unauthenticated admin endpoint. Use random 256-bit tokens (CSPRNG), hash at rest, expiry and revocation, rotation/re-enrollment. Never expose server provider credentials to device. CORS restrict where relevant, not an auth control. No raw request-body logging, provider trace dumps or health analytics. Reject unsupported MIME, malformed content, oversized body before inference; decode and inspect media types, deny arbitrary URLs. `429` with bounded retry-after; `401/403` generic auth; `413` size; `422` invalid; `503` AI unavailable; `504` timeout. App keeps draft. No secrets in response.

## Analyze request
`{request_id, schema_version:"1.1", locale_hint, mode:"synthetic"|"approved_real", text?, media:[{evidence_id, mime, base64}], context:[{local_record_ref, relevant_fields}], consent_version}`. Caps in ARCHITECTURE. No name, phone, government ID or full records required. Consent checked in app, server release mode gate and enrollment; no client flag bypass. All reference IDs scoped to current request. Provider output must conform to `contracts/proposal.schema.json`; validate evidence references against inputs. Reject unsupported extras, malformed JSON, stale schema, or missing critical field provenance; retry at most once for malformed structure if budget permits and no side effect; otherwise draft/error. Model may ask a clarifying question or return structured draft, never `activate`.

## Local action API (not callable directly by model)
`saveDraft(proposal,evidenceRefs)`, `confirmVersion(versionId,snapshotHash,userAction)`, `scheduleConfirmed(versionId,alertPreferences)`, `logIntake(occurrenceId,clientActionId,status)`, `snoozeAlert(occurrenceId,minutes)`, `archiveMedication(id,explicitConfirmation)`, `deleteProfile(id,explicitConfirmation)`, `getMedicationHistory(profileId)`. Domain validates authorization, status, source provenance, recurrence and conflict rules. Only UI user confirmation can unlock confirmed version. Confirmation must bind exact shown snapshot and latest version. Model response and localized free text never mutate directly. Safety validator applies both server and client. No arbitrary `tool` string dispatch. For chat recall answer from scoped local records, include dates and source; exact fields rendered deterministically.

## V1.1 contract extensions
Use `contracts/proposal.schema.json` (1.1) only. Typed `recurrence_kind` and per-administration slots are canonical proposals; old free-form frequency and top-level dose are original extraction hints, never scheduling input. `draft_revision` and `evidence_snapshot_id` request-local bindings are echoed and verified; stale/invalid responses discarded. Clinical free text is never rendered as authoritative (AI_OUTPUT_AND_TRUST.md). Request metadata and atomic budget reservations per RELEASE_AND_OPERATIONS.md. Source_kind is proposed only; compare against app-registered evidence. Client and server implement strict full schema validation, independent domain validation, and bounded requests. No patient content cached in gateway.
