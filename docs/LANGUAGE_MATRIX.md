# Language capability matrix (per capability, per locale)

Capability levels: `unsupported` | `experimental` | `validated`.
Architecture (framework) covers all locales below; validation is earned
per locale with native review + tests. Unvalidated locales never claim
clinical reliability (R11/A6/A8).

| Locale | UI strings | Clinical templates (read-back/blockers) | Mock extraction | Local TTS pack | Notes |
|---|---|---|---|---|---|
| en | validated* | validated* | experimental (mock patterns) | bundled pack shipped (Piper kristin int8, SHA-256 verified); emulator-validated, real-device bench NOT_RUN | *Survives internal review only; independent native/clinical review still required for pilot (A8) |
| hi | validated* | validated* | experimental (keywords) | unsupported (no pack shipped) | Hindi templates reviewed in drafting; external native review pending. Voice candidate piper hi_IN-rohan blocked on IITM license read + pronunciation review; pratham/priyamvada excluded (CC-BY-NC) |
| or (Odia) | framework | unsupported | unsupported | unsupported | Early feasibility per owner amendment; no Piper Odia voice exists; AI4Bharat Indic Parler-TTS is 938M params (~2.5 GB at 8-bit + runtime) — needs quantization spike before any phone claim |
| as, bn, brx, doi, gu, kn, ks, kok, mai, ml, mni, mr, ne, pa, sa, sat, sd, ta, te, ur | framework | unsupported | unsupported | unsupported | 22 scheduled languages target; romanized input accepted by chat, unclear meaning → clarification. Piper candidate voices exist for bn/mr/te/ml/gu/kn/ta/ne (see TTS_EVALUATION Phase 3 audit) but none is packaged or validated yet |
| International (ar/RTL, es, fr, de, pt, zh, ja, ko, sw…) | framework (RTL layout supported by framework; ar not yet rendered-reviewed) | unsupported | unsupported | unsupported | Expansion after Indic validation |

Detection: locale hint from onboarding/settings + mock keyword heuristics;
detected locale is never trusted above user-selected locale for clinical
rendering. Code-mixed/romanized messages are stored verbatim as evidence;
ambiguous clinical tokens force clarification.
