# UI/UX change report — Premium Experience Enforcement MAX (2026-12-16)

Baseline: v2 screenshots (`docs/evidence/screenshots/v2-*`). Independent
visual QA (separate agent review of actual screenshots) verdict: not yet
premium — dose wording contradictions, internal jargon everywhere, "Me"
placeholder identity, clipped cards, ghost status-bar icons, paw-print
placeholder tile. All P0 items were addressed below; final evidence is the
`v3-*` screenshot set + `screen-recording-v3.mp4` from the final build.

## Design system (from scratch, not recolored templates)

- Brand: deep-emerald gradient identity (BrandMark capsule tile), mint
  surfaces `#F2F9F5`, warm amber accent, card radius 24, soft shadows,
  52dp minimum touch targets, ≥16sp body type, SwitchTheme with legible
  off-state, light/dark/high-contrast themes, system text scaling to 200%
  respected plus in-app larger-text option with live "Aa" preview.
- Reusable components in `features/design.dart`: HeroPanel, SectionHeader,
  WaveformBars, MedFallbackArt (leaf+initial fallback, never fake
  packaging), TypingDots, MockBadge (patient wording "Demo build", chat
  header + onboarding only; full disclosure in Settings → Advanced).

## Screen changes

- **Onboarding:** gradient hero, 4 compact benefit rows, sticky bottom
  Continue button, unified single-card language list (native names:
  English / हिन्दी / ଓଡ଼ିଆ Odia / मराठी / தமிழ் / বাংলা; unavailable rows
  greyed "Coming soon" — no raw codes, no validation jargon).
- **Chat:** time-aware greeting (no placeholder name), welcome actions
  (snap / voice / gallery), quick-start chips, structured confirmation
  card (12-hour times, complete regimen incl. dates, labelled Listen
  button wired to on-device TTS, "Change something"), clarification card
  with Review / "I don't know", error Retry, typing indicator + Cancel,
  photo thumbnails from encrypted evidence, voice bubbles with waveform +
  play/pause + progress, pending-draft hint above composer.
- **Medicine library:** search, filters (All / Taking / Needs checking /
  Finished), photo-first cards (user's saved photo, med-linked first;
  fallback tile with tappable "Add photo"), printed strength plain,
  next-reminder line, "Add a medicine" action.
- **Routine:** date + week strip, progress hero with ring + bar, plain
  alarm banner with filled Allow button opening exact-alarm settings,
  "Up next" section first, Morning/Afternoon/Evening groups, complete
  dose lines ("1 tablet, by mouth • with food"), overdue doses labelled
  "Missed — was due 8:00 AM" with Taken-now, future doses not loggable
  (disabled + explanation), no internal scheduler terms anywhere.
- **Medicine detail:** hero with saved date, structured rows
  (When / How much / How often / How long) in 12-hour friendly dates,
  Correct (starts correction draft; saved version stays active) and
  Stop & hide (archive), user photos, voice-note replay labelled as
  original recording, intake calendar (pre-course days dimmed without
  dose circles, 3-letter weekday headers, legend), past-only intake
  history vs upcoming list, patient-worded version history.
- **Family vs Settings split:** Family = profiles only (separate
  routines, explicit switching, correct pluralisation, next-dose label
  with medicine name). Settings (gear in Family) = accessibility,
  language, voice (with Listen-to-sample), privacy/export/delete,
  reminders & permissions, Advanced diagnostics (build/disclosure).

## Functional corrections (§8) with regression tests

Incomplete meal text (doseSummary complete lines), future-dose logging
blocked (guard + disabled UI), duplicate intake rejected until undo,
history past-only (`pastOccurrencesFor`, calendar separates planned),
recording sections only shown when recordings exist, native language
names/status everywhere, exact-alarm flow (channel settings + plain
banner), 10 occurrences vs 9 alarms explained in-app by past-due
occurrence having no alarm and in tests (future-only alarm count
asserted). Draft persistence across restarts added (encrypted vault).

## Known remaining visual debt (honest)

Library dose lines wrap AM/PM to a second line at large widths; detail
shows one "How much" row per administration even when identical;
confirmation-card duration now complete but TTS synth of the full
read-back takes ~3–4 s on emulator (short phrases faster).
