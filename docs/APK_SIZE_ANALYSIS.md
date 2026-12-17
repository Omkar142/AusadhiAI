# APK size analysis (measured 2026-12-17, release builds)

## Variants built

| Artifact | Size | Notes |
|---|---|---|
| `app-release.apk` (universal) | 166,277,761 bytes (158.6 MiB) | all ABIs; emulator + any device; SHA-256 in RELEASE_REPORT |
| `app-arm64-v8a-release.apk` | 69.6 MiB | **recommended sideload for phones** |
| `app-armeabi-v7a-release.apk` | 58.1 MiB | 32-bit devices |
| `app-x86_64-release.apk` | 74.8 MiB | emulator (used for v4 evidence) |

Previous universal APK (pre-voice) was 53.3 MB. Growth investigated below — the English model (19.3 MB) is a minority of it. Connected-mode code (gateway client, Settings UI) added <1 MiB (Dart AOT only; no new native deps beyond the already-present http/secure-storage plugins).

## Universal APK breakdown (uncompressed sums from ZIP listing)

- `lib/` native libraries: **141.5 MB**
  - ONNX Runtime: x86_64 25.6 MB + arm64 22.2 MB + armeabi-v7a 15.4 MB = 63.2 MB
  - Flutter engine `libflutter.so`: 12.9 + 11.6 + 8.5 = 33.0 MB
  - sherpa-onnx C API: 7.4 + 6.7 + 4.8 = 18.9 MB
  - Dart AOT `libapp.so`: 7.2 + 6.8 + 6.5 = 20.5 MB
  - piper_phonemize native libs (remainder)
- `assets/`: **37.8 MB**
  - English Piper model `en_US-kristin-medium.onnx`: 19.3 MB
  - piper_phonemize bundled espeak-ng-data: ~18 MB (dominated by unused
    `ru_dict` 8.5 MB — pruning to en/hi dictionaries + phontab/phonindex
    is a documented future saving; the current build uses the package's
    own extractor so the full set ships)
- Dart/Kotlin code (`classes.dex` 0.8 MB) and resources: negligible.

## Conclusions / decisions

1. **Per-ABI splits are the immediate win**: arm64 APK 69.6 MiB vs 158.6 MiB
   universal (-56%). Play AAB gives the same per-device result automatically.
2. **Downloadable packs are the structural win**: `VoicePackDownloader`
   (integrity-verified ZIP packs, `platform/voice_pack_downloader.dart`)
   lets additional languages ship out-of-band; moving the English model
   out-of-band later would take the arm64 APK to ~50 MiB. The bundled
   English pack is kept for now so voice works offline on first launch
   (retained demonstrated capability; user-data/installer guarantees).
3. espeak-ng-data pruning (~17 MB in every variant) is the next lever if
   split APKs still feel heavy; it requires validating phonemizer init
   with a pruned directory on device (previous pruned attempt failed
   init with -1 because phontab/phonindex/lang were missing).
4. Startup/memory: first TTS init extracts+hash-verifies the pack
   (3.6 s one-time on emulator, then cached on disk); app cold start is
   dominated by Flutter engine + secure-storage init, unchanged from the
   53 MB build. No functionality or offline guarantee was traded for size.
