# Local TTS evaluation (Phase 3) — evidence, not claims

Status vocabulary per ACCEPTANCE_GATES: device benchmarks below are `NOT_RUN`
until a pack is installed and measured on the physical target device.
No cloud TTS is used or substituted in any fallback.

## Candidates assessed (desk evaluation; licenses to re-verify at procurement)

| Candidate | Languages relevant here | Runtime | Size class | License posture (verify before shipping) | Key risks |
|---|---|---|---|---|---|
| Kokoro-82M via Sherpa-ONNX | en strong; hi limited | ONNX, Android via sherpa-onnx | ~300 MB fp32 / quantized smaller | Model Apache-2.0 (upstream); runtime Apache-2.0 | Indic coverage thin; memory on 3–4 GB devices unproven |
| Piper | en + many community voices; hi voices exist (community), od uncommon | ONNX (piper/phonemizer) via Sherpa-ONNX piper models | ~60 MB/voice | Code MIT; per-voice licenses vary (often CC-BY) — audit each pack | Voice quality varies; od voice availability doubtful |
| Supertonic | en/ko etc.; Indic unclear | ONNX | small | Open weights; verify exact terms | Indic support doubtful |
| AI4Bharat Indic Parler-TTS / IndicF5 | Broad Indic incl. hi and od (22-language programme) | Parler/F5 are larger; phone feasibility unproven | large | AI4Bharat releases generally Apache-2.0/MIT-style; verify per checkpoint | Latency/memory on low-end phones likely the blocker; needs quantization/distillation spike |
| Sherpa-ONNX runtime | engine for Kokoro/Piper/VITS packs | Android AAR/native | runtime ~10–30 MB | Apache-2.0 | Pack signing/hash pipeline still to complete for production |

## Protocol before any pack ships (gate A6)

1. Pin exact model + license text in `DEPENDENCIES_AND_LICENSES.md`; record SHA-256 + size in signed manifest (`VoicePackManifest`), verify-then-install (implemented in `platform/tts_engine.dart`).
2. Bench on target hardware: cold synth latency for a 1–2 sentence approved template, cached playback latency (<1 s target), synth <5 s target on 3–4 GB RAM, peak RSS, battery/session drain, airplane-mode playback.
3. Native-speaker pronunciation review for critical tokens: numbers, units (mg/ml/tablet), before/after/with, weekday names, negation — in en and hi; od feasibility uses the same script with od reviewers before any `experimental` claim.
4. Only template-rendered text (validated fields) may be synthesized; encrypted cache keyed by profile/version/locale/pack/text-hash; invalidate on correction/archive (schema `voice_cache` fields already modelled).

## Cycle outcome (updated 2026-12-16, Premium enforcement)

English pack now ships and synthesizes offline on device:

- Runtime: `sherpa_onnx 2.0.4` + `piper_phonemize 1.6.1` (sherpa 2.0 removed
  the espeak frontend; phonemes now come from piper_phonemize codepoints —
  verified the hard way: first integration produced 0 samples with
  `phoneme_codepoints is empty` warnings in logcat, then fixed).
- Pack: `vits-piper-en_US-kristin-medium-int8` (19.3 MB ONNX, SHA-256
  `1ad109f5…2258a`, verified at extraction). Dataset public domain
  (LibriVox) per bundled MODEL_CARD. APK size 157 MB (all ABIs + pack);
  production should use `--split-per-abi` / downloadable packs.
- Emulator (x86_64, API 35) measured: first-init extraction+load 3.6 s;
  full confirmation read-back (~19 s speech, 355,096 samples @22.05 kHz)
  synthesized in 3.1 s; second run 4.0 s. Playback via audioplayers from
  generated WAV. Short phrases are faster; cached pre-synthesis after
  confirmation is the next optimisation (spec voice_cache design exists).
- Hindi: `hi_IN-rohan-medium-int8` (21 MB) downloaded and extracted in the
  spike, but **not shipped**: its IITM IndicTTS license PDF could not be
  verified this cycle (fetch timed out) and native-speaker pronunciation
  review of critical tokens (numbers/units/food relations) is pending.
  Evidence-backed blocker, not a silent substitution. Piper hi_IN packs
  exist for rohan/priyamvada/pratham; pick after license verification.
- Odia: no Piper Odia asset exists in the sherpa release catalogue
  (checked all 655 assets); Indic Parler-TTS remains the candidate to
  evaluate. Odia stays `unsupported`.

**A6 = PARTIAL**: English offline synthesis+playback proven on emulator
with integrity-verified pack; Hindi blocked on license+review; real-device
latency/memory/battery and pronunciation review still NOT_RUN.

## Phase 3 research update (2026-12-17): Indic voice catalogue audit

Desk audit of the current Piper catalogue (rhasspy/piper-voices + OHF-Voice
catalogue, sherpa-onnx releases) and AI4Bharat releases. Per-voice
`MODEL_CARD` license text governs; summaries below must be re-verified
against the card before any pack is bundled or offered for download.

| Locale | Piper voices found | License posture | Verdict |
|---|---|---|---|
| hi | rohan-medium (IITM IndicTTS corpus; finetuned from CC0 rdh base); pratham, priyamvada | rohan: IITM IndicTTS license — royalty-free, permits owning/selling what you build, but end customers may not resell/sublicense/reverse-engineer; IITM copyright notice must be kept. pratham/priyamvada: CC-BY-NC-SA-4.0 (non-commercial) | rohan = only candidate; blocked on reading the IITM license PDF in full + native-speaker pronunciation review. pratham/priyamvada excluded (NC) |
| te | maya-medium (IITM), padmavathi-medium, venkatesh-medium, google-medium | maya: IITM (as above). padmavathi: CC-BY-4.0 | padmavathi = clean candidate if a future te pack is scoped; nothing shipped now (te UI/templates are framework-only) |
| bn | bn_BD-google-medium | CC-BY-SA-4.0 | Candidate for a future bn pack; nothing shipped now |
| mr | mr_IN-google-medium | CC-BY-SA-4.0 | Candidate; nothing shipped now |
| ml | arjun, meera (IITM), google-medium | arjun/meera: IITM | google variant needs MODEL_CARD audit first |
| gu, kn, ta | google-medium voices added in the 2026 catalogue refresh | License per MODEL_CARD — not yet audited | Audit before any candidate claim |
| ne | chitwan, google (x_low/medium) | Per MODEL_CARD | Backlog |
| or | **none in Piper/sherpa catalogue** | — | See below |

Odia: AI4Bharat Indic Parler-TTS officially speaks Odia (speakers Manas,
Debjani; native-speaker score ~89%) under Apache-2.0, but it is a 938M
parameter model (3.8 GB fp32; ~0.9 GB at 8-bit weights alone, ~2.5 GB with
runtime) on a transformers-style runtime, not a sherpa VITS pack. That is
far outside the 3–4 GB phone budget and the current engine; shipping it
would need a quantization/distillation spike plus Android runtime work.
**Odia voice stays unsupported**; AI4Bharat now points to its newer
Indic-Speak line, which should be the subject of any future spike.

Decision (unchanged ship state, now evidence-backed): English bundled pack
ships; no Indic pack ships until (a) its MODEL_CARD license is read in full
and pinned in `DEPENDENCIES_AND_LICENSES.md`, (b) the verify-then-install
download pipeline is exercised with that exact pack, and (c) native-speaker
pronunciation review passes for critical tokens. The downloadable-pack
machinery (`voice_pack_downloader.dart`, manifest + SHA-256 verification)
already supports this without code changes.

## Continuation note (2026-12-17, G2/G3 gate) — local-only, no paid voice APIs

- **Hindi:** the candidate remains `hi_IN-rohan-medium` (recently retrained
  from the CC0 `nl_BE-rdh` base, which shortens the license chain). A
  sherpa int8 asset (~21 MB) was already downloaded/extracted in an earlier
  spike, so pack plumbing is proven; what remains is non-engineering:
  owner/legal read of the IITM IndicTTS license PDF (royalty-free but
  customer resale/sublicense/reverse-engineering barred; IITM notice
  required) and native-speaker pronunciation sign-off on critical tokens
  (numbers, mg/ml, tablet, with-food/before relations, weekday names).
  `pratham`/`priyamvada` stay excluded (CC-BY-NC-SA). No cloud/paid TTS
  will be substituted.
- **Odia:** no Piper/sherpa VITS voice exists. AI4Bharat's Indic
  Parler-TTS (Apache-2.0) is 938M params (~2.5 GB at 8-bit incl. runtime)
  and upstream now recommends its Indic-Speak successor. Feasibility path
  stays local-only: monitor for a quantized ONNX Indic-Speak or a
  community VITS Odia voice small enough for 3–4 GB phones; until then
  Odia is text-framework only and `speakApproved` honestly returns false.
