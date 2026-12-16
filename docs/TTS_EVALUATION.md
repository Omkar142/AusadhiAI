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
