# UI/UX and design system

Design: WhatsApp familiarity + ChatGPT conversation + calm healthcare visual identity. Not a crowded dashboard. Use a chat home with immediate camera, mic, attachment and text affordances. Four navigation destinations: Chat, Medicines, Routine, Family (local profiles in V1; no misleading remote sync). Concept image in assets is inspiration only; correct any fictitious language claims or medicine details in it. Build actual screens, not screenshot-as-UI.

## Visual tokens
Light background #F9FAF7, surface #FFFFFF, primary emerald #126A53, dark text #153C30, muted #51675D, sage #E5F1E9, warning amber #946013 on pale amber, error #A32628 on pale red. Check WCAG AA contrast in all states; do not rely on color alone. Dark and high-contrast theme tokens. Use Inter for Latin and appropriate Noto Sans script fonts or verified system fonts, redistribution license recorded; responsive text, RTL, pluralization, accessible labels. Base spacing 4/8/12/16/24/32; radius 12–20; min interactive target 48dp, readable minimum body 16sp; support 200% font scaling without clipped clinical details. Reduced motion and TalkBack support. No autoplay spoken private information on lock screen by default.

## Screen specifications
| Screen | Elements and state |
|---|---|
| Onboarding | Language search/autodetect/manual choice; patient-owned privacy explanation; local profile; mock vs connected banner; permission education, skip; no compulsory signup |
| Chat | App header/profile/language, message list with dates, photo/audio/text bubbles, accessible waveform/playback and transcript, composer camera/attach/mic/text; retry and offline draft; no unrelated feature cards after conversation begins |
| Capture | Camera permission, image crop/rotate/retake, strip front/back suggestion, image preview, record with timer/stop/play/delete, explicit send; no background recording |
| Clarification | One focused conversational question where feasible; show source; quick replies with editable text; “I don't know” saves draft and offers clarification reminder; no guessed dosage |
| Review | Medicine photo and identity status; dose quantity, strength, route, recurrence, food relation, meal, duration, alert time; original wording expandable, conflicts/missing fields text; explicit confirm button disabled until policy passes; separate source and user-reported status |
| Medicines | Search, photo-first cards, status active/draft/archived, latest confirmed instruction and next alert; empty/error states; add through chat |
| Detail/history | Image + original source, versioned instructions, edit/review, stop/archive, intake log, replay original or safe cached audio, delete/export controls |
| Routine | Today/upcoming; local times and meal labels; report taken, missed/not logged, snooze, undo accidental log; warning when alarm permissions missing; no therapeutic advice |
| Notification | Generic privacy-safe title by default, optional patient-enabled detail/audio; open exact occurrence; duplicate action idempotency; no medical advice in notification |
| Local profiles | Explicit profile switch and color/icon/name, prevent cross-person mixups; consent notice for assisting others; no fabricated synchronization |
| Settings | Language matrix, voice pack size/download/delete, preview only nonclinical phrase, privacy/AI consent, network mode, alarm health/test, export/delete, accessibility, version |
| Error/uncertain | Explain why and next action, preserve drafts, no false success or unsafe fallback. Credential setup is founder-only, never appears in public patient app |

## Copy examples (fictional)
Patient: “This one twice a week before food.” AI: “I've saved your photo. Which days, which meal, and how much were you told to take?” Patient: “Not sure.” AI: “I'll keep this as a draft. Confirm the missing instructions with your pharmacist or prescriber. Would you like a reminder to ask?”
Avoid “verified prescription” when source is patient report. Use “You confirmed the instructions you received.” Record “not logged” rather than declaring that a dose was missed unless reported. Show actual translated strings only after native review. Never imply chat is a doctor.

## UI evidence
Capture screenshots at 360×800 and a larger device, dark/light, 200% text, RTL, at least 2 scripts, empty states, offline/error, unresolved and confirmed flows, permission denial and voice pack failure. Use synthetic data. Require clickable working actions and semantic labels, no placeholder buttons in completed paths. Store screenshots under docs/evidence/ui; never include real patient or credential images.

## V1.1 acceptance
UI_QA_AND_ACCESSIBILITY.md is normative. Review must display each administration separately, distinguish reminder time from clinical timing, include original evidence and explicit unresolved fields. Clinical copy comes from approved templates, not raw model prose. Provide manual local capture, permission recovery and explicit local-only status. No fictitious claim of 100+ working voices.
