# Local data contract

Use encrypted SQLite (SQLCipher-compatible library or independently reviewed equivalent) with random DB key protected by Android Keystore-backed secure storage; no plaintext fallback, backups disabled/excluded for sensitive files. Media encrypted at rest using vetted authenticated encryption with unique nonces, separate scoped keys where appropriate; no custom cryptographic implementation. Media temp files app-private, delete promptly. Database migration and key loss/reinstall behavior documented; do not promise recovery without backup. Times UTC plus original local zone/offset where applicable. IDs random UUIDs. Every row scoped by profile. Foreign keys enabled; transactions for version/occurrence/log updates; no raw SQL from user/model.

| Table | Key fields |
|---|---|
| profiles | id, optional display_name, locale, timezone, created_at, consent_version |
| evidence | id, profile_id, kind(photo/audio/text/transcript/prescription/label), original_text nullable, encrypted_media_ref nullable, source_kind, source_timestamp, parent_evidence_id, sha256 optional local only, retention_choice |
| conversations/messages | id, profile_id, conversation_id, role, content, evidence_refs via join, created_at, provider_metadata nullable, no credentials |
| medications | id, profile_id, display_label nullable, printed_brand nullable, ingredient nullable, strength_value_decimal_string nullable, strength_unit nullable, formulation nullable, identity_status, status, active_version_id nullable, timestamps |
| instruction_versions | id, medication_id, version_number, profile_id, original_language, normalized fields JSON conforming to schema, source_status, review_state, created_at, confirmed_at nullable, confirmation_snapshot_hash nullable, supersedes_id nullable, model_id/version nullable |
| field_provenance | version_id, field_path, evidence_id, exact excerpt or region/time reference, assertion_type, status, conflict_group nullable |
| schedules | id, version_id, profile_id, recurrence_type, days_json, interval_days nullable, start_local_date, end_local_date nullable, ongoing_explicit, alert_local_time, timezone, meal_relation, enabled, updated_at |
| occurrences | id stable, schedule_id, version_id, nominal_local_time, due_utc, status, alarm_id, created_at, UNIQUE(schedule_id,version_id,nominal_local_time) |
| intake_events | id, occurrence_id, profile_id, action(taken/not_taken/undo), reported_at, client_action_id UNIQUE, supersedes nullable |
| voice_cache | id, profile_id, version_id, locale, model_pack_id/version, text_hash, encrypted_audio_ref, approved_text_hash, created_at |
| settings/consents | profile_id, consent_kind, version, state, updated_at; alarm/privacy preferences |
| audit_events | local minimal event type, profile_id, record_id, status, timestamp; no payload duplication, allow deletion |

## Invariants
- `draft -> needs_clarification -> ready_for_review -> confirmed -> archived/superseded`; confirmed refers to user-confirmed reported instructions, not clinical certification. Any clinical-field change creates new immutable version, invalidates old future events and requires new review. No model-generated activation.
- Store strength separately from dose quantity/unit. Use exact decimal strings and explicit units, no float rounding or implicit conversion. Preserve original utterance and normalized values. Unknown distinct from zero, none, ongoing or not applicable. Multiple medicines split into separate drafts; ambiguity in referent blocks assignment.
- Profile scoping everywhere including media, queries, notifications and cache. Explicit confirmation uses current version/hash; reject stale review. Transaction then idempotent scheduler reconciliation (outbox or recoverable pending state); do not claim alarm scheduled until OS confirms accepted request. Use stable notification IDs and cancel stale IDs.
- Delete profile/record cascades evidence/media where unreferenced, reminders, cache, logs; revoke session if requested. Secure deletion on flash cannot be guaranteed; use key deletion and document limitations. Export only on explicit request via OS share/save, warn that exported plaintext is sensitive; prefer encrypted export, no automated upload. No cloud health data V1.

## V1.1 migrations and schedule fields
Extend schedules with `schedule_revision`, `recurrence_kind`, `timezone_policy`, `start/end_local_date`, `ongoing_explicit`; normalize `administration_slots` with stable slot_ref, version, quantity/unit, route, meal/timing and separate alert_local_time. Store schedule revision in occurrence unique key, use `alarm_mapping` for persistent collision-safe OS ID and `alarm_outbox` with idempotent operation/state/attempt and last error. Preserve evidence and review snapshot hash separately. Migration from draft legacy free-form frequency must never infer slots, activate or rewrite existing confirmed clinical instructions; require explicit review, notify affected users if relevant. Fresh V1.1 implementation has no legacy data. DB migration transaction/crash, backup exclusion, key loss, deletion and outbox tests mandatory. See SCHEDULER_CONTRACT.md.
