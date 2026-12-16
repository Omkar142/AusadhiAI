# Language capability matrix (per capability, per locale)

Capability levels: `unsupported` | `experimental` | `validated`.
Architecture (framework) covers all locales below; validation is earned
per locale with native review + tests. Unvalidated locales never claim
clinical reliability (R11/A6/A8).

| Locale | UI strings | Clinical templates (read-back/blockers) | Mock extraction | Local TTS pack | Notes |
|---|---|---|---|---|---|
| en | validated* | validated* | experimental (mock patterns) | unsupported (no pack shipped) | *Survives internal review only; independent native/clinical review still required for pilot (A8) |
| hi | validated* | validated* | experimental (keywords) | unsupported (no pack shipped) | Hindi templates reviewed in drafting; external native review pending |
| or (Odia) | framework | unsupported | unsupported | unsupported | Early feasibility per owner amendment; spike + reviewers required |
| as, bn, brx, doi, gu, kn, ks, kok, mai, ml, mni, mr, ne, pa, sa, sat, sd, ta, te, ur | framework | unsupported | unsupported | unsupported | 22 scheduled languages target; romanized input accepted by chat, unclear meaning → clarification |
| International (ar/RTL, es, fr, de, pt, zh, ja, ko, sw…) | framework (RTL layout supported by framework; ar not yet rendered-reviewed) | unsupported | unsupported | unsupported | Expansion after Indic validation |

Detection: locale hint from onboarding/settings + mock keyword heuristics;
detected locale is never trusted above user-selected locale for clinical
rendering. Code-mixed/romanized messages are stored verbatim as evidence;
ambiguous clinical tokens force clarification.
