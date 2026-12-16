# Security evidence (MOCK_LOCAL milestone)

Environment: local Windows host, synthetic data only, zero network in app.

| Control | Implementation | Evidence |
|---|---|---|
| Encrypted local DB | AES-256-GCM vault (see DECISIONS D1); 256-bit key in Android Keystore via flutter_secure_storage; no plaintext fallback | vault round-trip test hides plaintext marker |
| Encrypted media | HKDF-derived scoped key, per-file nonce, `<id>.enc` in app-private dir | encrypt/decrypt media unit test |
| Backups excluded | `android:allowBackup="false"`, cleartext traffic disabled in manifest | AndroidManifest.xml |
| Secrets | none in repo/APK; app has no provider keys; owner gates G1–G6 untouched | repo grep for secret patterns (run in CI step) |
| Model-as-untrusted | strict shape validation + duplicate-key rejection + deterministic SafetyPolicy; raw reply never rendered/spoken clinically; no tools/SQL/URL fetch callable by model | domain tests incl. domain-blocked example |
| Confirmation binding | snapshot hash over canonical fields+provenance; re-validation at confirm; edits require fresh review | app_controller confirm path + tests |
| Alarm integrity | persistent request codes, durable outbox, stale-version cancellation, idempotent intake ids | app_test flow (10 occurrences, accepted_by_os) |
| Network | none in MOCK_LOCAL (no http client usage in app code) | code inspection; connected mode gated separately |

Open (NOT_RUN): independent security review + penetration test (A7),
provider retention/terms approval, backup-restore device test, SBOM
signing. No real patient data has been processed.
