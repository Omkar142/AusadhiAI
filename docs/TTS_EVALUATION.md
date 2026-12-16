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

## Cycle outcome

- Implemented: `TtsEngine` interface, `VoicePackRegistry` (hash+size verify, fail-closed), `UnsupportedTtsEngine` honest state, UI copy stating fallback (text + alarm + original recording replay).
- Not shipped: any voice pack. **A6 = NOT_RUN** (device benchmark + pronunciation review pending). This is not declared BLOCKED: next step is a timeboxed on-device spike — Kokoro-en quantized vs Piper-hi vs Indic-Parler-quantized — measuring the metrics above. Odia remains `unsupported` until that spike + native review.
