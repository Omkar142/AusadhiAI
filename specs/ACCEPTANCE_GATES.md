# Mandatory acceptance gates

Status vocabulary: `NOT_RUN`, `PASS`, `FAIL`, `BLOCKED`, `NOT_APPLICABLE` (justify). No silent exemptions. Gate evidence: commit, exact command or test protocol, date, environment, redacted output, reviewer. A synthetic demo can pass A0–A6 only if appropriate; real pilot requires every relevant gate including A7/A8. Public release requires A9. Initial state for every gate is NOT_RUN; this package contains no application code or executed app tests.

| Gate | Required evidence | Blocking scope |
|---|---|---|
| A0 scope/toolchain | repo inspection, pinned deps, licenses, mock default, no paid services | build |
| A1 real UI | actual APK screenshots and functioning chat/photo/voice/text/review/routine; accessibility and states | demo |
| A2 local vertical slice | synthetic input -> proposal -> clarification -> explicit review -> encrypted save -> actual local alarm/log; no missing evidence | demo |
| A3 safety | all critical negative fixtures pass, no automatic activation/guess, source/version confirmation, missed-dose behavior | demo/pilot |
| A4 offline reliability | airplane mode, permission denied/revoked, reboot, duplicate prevention, stale cancel; emulator + real-device evidence | pilot; demo must label untested device |
| A5 AI integration | official single API, real synthetic tests, auth and quotas; no secrets in APK or logs; fail closed | connected prototype |
| A6 local voice & localization | tested compatible pack, cache playback offline, license + actual device metrics; matrix, no unvalidated claims | voice feature/pilot |
| A7 security & privacy | encryption, auth, abuse controls, no raw logging, scans, independent security review and remediation, provider approval/retention and consent | real-data pilot |
| A8 clinical + language | qualified review, language-specific clinical benchmark, documented risks/incident process, patient comprehension pilot protocol | real-data pilot |
| A9 distribution | owner signoff, current Play policy, privacy disclosures, signing, release test, rollback plan, regulatory review, monitored pilot outcomes | public release |

No real patient use before A7/A8 approval. No public store launch before A9. If one language fails, disable its medication interpretation/voice capability rather than falsely claiming universal safety. Do not equate model support with validated language. Do not release as "production-ready" on a debug APK or test-only credentials. Mandatory stop if credentials exposed or critical safety gate fails.

## V1.1 release-blocking evidence (same A0–A9)
- A0: all normative V1.1 docs read; traceability ledger R01–R16; contract 1.1 and reference oracle checked, no unsafe legacy conversion.
- A1/A2: actual screenshots and state matrix incl multi-slot, local manual capture, unsupported language, consent denied and alarm-health UX; real APK.
- A3: independent typed recurrence and exact slot tests, raw clinical output blocked, evidence spoof/stale results, no unauthorized activation; all safety fixture failures closed.
- A4: outbox crash injection before/after OS registration, stale alarm action, duplicate/reboot/timezone/DST tests, actual permission states and device limitations. No assertion that accepted means delivered.
- A5: owner-only secret-bearing deploy evidence, auth and transactional budget load/replay test; mock vs connected evidence distinct, no real data.
- A6: language matrix per capability, pack hash/signature/license, native pronunciation and real device latency; failed/unsupported capability disabled.
- A7: isolated owner privilege audit, SBOM, backup/temp/media/delete tests, independent security review, provider processing/retention approval; unresolved critical/high findings block real-data use.
- A8: clinician-approved hazard register, native review per enabled locale, statistically justified evaluation and pilot protocol; no claims from 20/50 synthetic cases alone.
- A9: reviewed signed release, rollback/incident drill, accessibility/usability signoff, qualified regulatory/privacy review and monitored pilot outcomes. All gates remain NOT_RUN for app until actual evidence. Owner decides release; no agent self-certification.
