# Security, privacy and threat model

## Data inventory and minimization
Sensitive: medicine photos, voice, text, inferred health context, reminders, family/profile data, device tokens and exports. Local-only encrypted DB/media/cache by default. Send only user-approved minimum needed for AI processing over TLS; strip photo EXIF and redact obvious identifiers on-device when possible (do not claim perfect de-identification; voices/medicines can be identifying). No persistent provider file upload unless approved, prefer inline bounded request. No raw data in cloud DB, analytics, crashes, prompts to coding agents, CI, screenshots, third-party CDN or logs. No tracking SDK, ads or sale of data. Use generic lock-screen notifications by default; audio privacy opt-in. Consent granular: remote AI, recording others, local caregiver profile, export, voice pack download. Clear notice before transmit; revoke future consent and delete local data, explain provider deletion limits. No collecting unnecessary phone, address, Aadhaar, date of birth or contact list.

## Threats and mitigations
| Threat | Required control |
|---|---|
| Provider key leaked in APK/repo | Worker secret only; no client key, CI secrets scoped, secret scan working tree/history/build artifacts; rotate exposed credentials |
| Credential phishing/agent transcript | Owner-only dashboard/browser/terminal; no agent tool execution with secret; no cookies/password/OTP; verify official domains |
| Unauthenticated paid inference abuse | Enrollment tokens hashed, TTL/revoke, atomic invites, auth before provider, strict quotas/rate limits, no anonymous endpoints, no auto-upgrade |
| Cross-profile data exposure | Scope all DB queries/files/caches/notifications, explicit active profile, negative tests |
| Device loss | Keystore-backed keys, encrypted DB/media, optional app lock and OS lock, no plaintext backups; explain rooted/unlocked device risk |
| Network interception | TLS, official host allowlist, no cleartext, no insecure certificate bypass, no arbitrary external fetch; rotation/recovery |
| Prompt injection / malformed response | Treat all evidence as data, strict schema, tool allowlist, no autonomous action, length and MIME checks, source validation |
| Malicious dependency / voice pack | Pin versions and checksums, verified origin/signature, license review, SCA/SBOM, no unreviewed scripts or executable packs |
| Log/crash/telemetry leakage | Metadata only, no input/output/auth headers or request body; disable SDK debug logs, validate logging and provider dashboard settings; redact errors |
| Replay / duplicate reminders | Idempotent occurrence IDs and action IDs, stale version reject, atomic operations |
| Sensitive exports | Explicit consent, OS local share/save warning, encrypted option; never upload automatically |
| Public deployment misconfig | Private staging, deny default, rate limits, scoped access, no production routes or data until gate; verify auth and quotas before provider key |

## Security baseline
Review OWASP MASVS/API Top 10 as relevant, platform security guidance. Principle of least privilege, dedicated dev cloud project and API key restricted to needed API/project if available. No broad cloud tokens if OAuth suffices. 2FA on accounts, recovery codes private, disable terminal session recording/screen share, avoid cloud-synced clipboard, no secrets in shell history or environment inspection. GitHub private repo, branch protections where available, no public artifact releases, CI least privilege, no secrets for untrusted PRs. App backend URL/model ID are config, not secrets. No static master key or bearer token embedded. Production signing keys founder-owned, store encrypted offline, no passwords in gradle files or CI logs. OS-backed secure storage for session tokens. Verify dependencies, lockfiles, native binaries and model license before release.

## Provider approval
Free/unpaid API is synthetic only. Review exact current terms, retention, human review/training, subprocessors, geography, data residency, contract/DPA and healthcare permitted use; paid tier alone is not sufficient. Cloudflare settings and provider settings separately reviewed. Country-specific review including India privacy law and other target markets as applicable; assess medical software classification, recording consent, deletion/rights, age and store policies. No production data before owner + qualified review signoff. Do not claim HIPAA/GDPR/DPDP compliance without appropriate assessment.

## Incident response
If secret might be exposed: stop affected integration, revoke/rotate at issuer, disable worker route/token, inspect redacted access/billing logs, scan repo history/artifacts, remove from history only with owner-approved remediation, investigate scope, document and notify as legally required. Deleting a commit does not revoke a credential. If clinical safety incident: disable AI onboarding/update path, preserve existing instructions/alarms where safe, inform users of uncertainty, seek qualified review, record corrective action and rerun gates. No absolute guarantee against hacking or leaks. Residual risk includes compromised device, malicious dependencies, provider retention and user sharing. Production needs independent security testing and clinical review.

## V1.1 privilege boundary and operations
See RELEASE_AND_OPERATIONS.md for owner-only reviewed deployments and atomic quota reservation. Deployment permission is effectively secret access; isolate cloud CLI, signing keys, owner browser/terminal and agent environment. No agent deployment after secrets exist. Enforce data lifecycle, backup exclusion, secure temp, retention and operational incident drills. Review agent-generated CI, dependencies and code for exfiltration before adding secrets. Provider secret rotation is necessary after suspected exposure. No security certification from specification alone.
