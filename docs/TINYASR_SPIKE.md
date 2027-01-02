# TinyASR offline speech-recognition spike (V1.4, experimental)

Status: **NOT INTEGRATED — feasibility note only.** No dependency added.
Voice notes currently go to Gemini (connected) or stay local-only (mock).
This spike records what an on-device ASR would need before any code lands.

## Why consider it
- Offline voice notes (mock/demo mode) currently cannot extract anything;
  a local ASR would let seniors dictate in Odia/Hindi without network.
- Reviewer V1.4 asks for a TinyASR (tiny Whisper-class) experiment.

## Candidates to evaluate (verify before any adoption)
| Candidate | Runtime | Indic quality | Size/RAM risk | License check needed |
|---|---|---|---|---|
| whisper.cpp (ggml tiny/base) | C++ via sherpa-onnx Whisper | Weak on Odia; Hindi low-resource | ~75–150 MB quantized; CPU latency OK on midrange | MIT (whisper.cpp); model weights MIT — re-verify |
| sherpa-onnx Whisper / Zipformer | ONNX (already in app for TTS) | Similar ceiling | Reuses existing runtime | Apache-2.0 runtime — re-verify |
| Vosk small Indic models | Kaldi | Hindi models exist; Odia doubtful | Model downloads per locale | Apache-2.0 — re-verify |

## Gate criteria before integration (all must pass)
1. License read in full + pinned (model card + runtime), SHA-256 verified pack.
2. Odia + Hindi word-error-rate measured on synthetic consented samples
   (reviewer-defined set; no real patient audio in repo).
3. Latency/memory on a 3–4 GB RAM budget phone: <5s per 30s clip,
   no ANR, airplane-mode proven.
4. Transcript is **evidence with uncertainty spans** — never trusted
   blindly; uncertain numbers/units force clarification (SAFETY_POLICY).
5. User-visible transcript editing before send (spec requirement).

## Decision
Postpone integration until criteria 1–3 have measured evidence.
Meanwhile: Gemini handles voice when connected; local-only recordings
remain safely stored and playable offline. Revisit after Hindi TTS pack
and native-language reviews land.
