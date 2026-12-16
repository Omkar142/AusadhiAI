# Clinical and product hazard register (initial, unapproved)
Owner and qualified reviewer must assess severity, likelihood and residual risk; no unreviewed risk acceptance. Initial status OPEN for each row, evidence NOT_RUN. No pilot until reviewer approves mitigations and residual risk.

| Hazard | Example | Required control | Evidence IDs |
|---|---|---|---|
| H01 wrong drug/person | similar pack or profile mismatch | photo/source and explicit profile; no ambiguous referent | R03,R07 |
| H02 wrong dose/unit | 0.5 vs 5, strength vs quantity | exact fields, provenance, reviewed templates | R03,R04 |
| H03 timing error | weekly vs daily, before vs after food, multi-slot confusion | typed slots, confirmation, no inference | R05 |
| H04 stale medication | discontinued medicine still alerts | version checks, cancellation/outbox | R06 |
| H05 missed/duplicate alert | reboot, DND, crash, DST | reconcile and explicit status, no catch-up dose | R06 |
| H06 misunderstood voice | wrong pronunciation or language | native review, safe text/original recording fallback | R10,R11 |
| H07 unsafe AI advice | double dose/medical advice in raw reply | deterministic safe response rendering | R04 |
| H08 confidentiality loss | cloud logs, cross-profile, export | least privilege, local encryption, consent, delete | R07,R08,R13 |
| H09 outage or unavailable model | quota/timeout | preserve draft, local functions unaffected | R09,R14 |
| H10 misleading certainty | patient report treated as prescription | source labeling, clarification, user comprehension | R03,R12 |
| H11 inappropriate suspension | ambiguous new evidence suppresses important reminder | visible conflict/review, generic check-in, qualified policy review | R05,R15 |
| H12 urgent event | patient asks chatbot instead of emergency service | approved locale escalation, explicit limitation | R04,R15 |

Reviewer adds risk classification, test evidence, residual risk rationale, owner, date and signoff; track adverse events and changes. Do not claim medical device exemption or compliance.
