# Dependencies and licenses (MOCK_LOCAL build)

Policy: pinned via `apps/mobile/pubspec.lock`; no unreviewed install scripts,
unofficial APKs, or random model files. Direct dependencies below; each is a
mainstream pub.dev package — full transitive closure (104 entries incl.
Flutter SDK) is in pubspec.lock. Licenses are the packages' published terms
(BSD/MIT/Apache-2.0 families); SBOM generation is part of the gated
release cycle (T19), this table is the working inventory.

| Package | Purpose | License family |
|---|---|---|
| flutter_secure_storage | vault key in OS secure storage (Android Keystore) | MIT |
| cryptography | AES-256-GCM + HKDF (vetted primitives) | BSD-3-Clause |
| crypto | SHA-256 (evidence/snapshot hashes) | BSD-3-Clause |
| path_provider | app documents/evidence dirs | BSD-3-Clause |
| image_picker | camera/gallery capture | BSD-3-Clause |
| record | microphone voice notes | BSD-3-Clause |
| audioplayers | original-recording playback | MIT |
| permission_handler | camera/mic/notification permission flows | MIT |
| intl | date formatting | BSD-3-Clause |
| uuid | profile/evidence/action ids | Apache-2.0 |

No analytics, ads, tracking, crash-reporting, Firebase, or cloud SDKs are
present. TTS model packs: none shipped in this milestone (see
docs/TTS_EVALUATION.md) — any future pack requires license text + SHA-256
manifest verification before install.
