# Security evidence (MOCK_LOCAL + connected-mode milestones)

Environment: local Windows host, synthetic data only. The shipped test APK
was built without `GATEWAY_URL` and makes no network calls; connected mode
(D13) is compiled in but dormant until an owner-authorized build + user
consent + invite enrollment.

| Control | Implementation | Evidence |
|---|---|---|
| Encrypted local DB | AES-256-GCM vault (see DECISIONS D1); 256-bit key in Android Keystore via flutter_secure_storage; no plaintext fallback | vault round-trip test hides plaintext marker |
| Encrypted media | HKDF-derived scoped key, per-file nonce, `<id>.enc` in app-private dir | encrypt/decrypt media unit test |
| Backups excluded | `android:allowBackup="false"`, cleartext traffic disabled in manifest | AndroidManifest.xml |
| Secrets | none in repo/APK; app has no provider keys; owner gates G1–G6 untouched | repo grep for secret patterns (run in CI step) |
| Model-as-untrusted | strict shape validation + duplicate-key rejection + deterministic SafetyPolicy; raw reply never rendered/spoken clinically; no tools/SQL/URL fetch callable by model | domain tests incl. domain-blocked example |
| Confirmation binding | snapshot hash over canonical fields+provenance; re-validation at confirm; edits require fresh review | app_controller confirm path + tests |
| Alarm integrity | persistent request codes, durable outbox, stale-version cancellation, idempotent intake ids | app_test flow (10 occurrences, accepted_by_os) |
| Network (default build) | none — mock provider is on-device; no http calls unless a GATEWAY_URL build is enrolled | code inspection + emulator v4 evidence (Settings shows on-device-only) |
| Connected mode (opt-in) | HTTPS-only gateway URL enforced in client ctor; bearer token in Keystore-backed secure storage, cleared on 401/revoke; only user-sent text/photo/audio for analysis leaves the phone (never profile/medication/reminder lists); gateway errors mapped by code to fixed templates — raw server/model text never shown; synthetic mode enforced server-side (D12) | provider tests (23) + controller tests (14) + Phase 7 expansion (19), all credential-free |

Open (NOT_RUN): independent security review + penetration test (A7),
provider retention/terms approval, backup-restore device test, SBOM
signing. No real patient data has been processed.
