# Package validation

Checks executed on the specification, not on Aushadhi app code:
- 16 finite-calendar reference vectors: PASS.
- JSON Schema Draft 2020-12 meta-validation: PASS.
- One intentionally domain-blocked but shape-valid example: schema PASS; app domain test NOT_RUN.
- Four malformed shape variants rejected: PASS.
- 20 original synthetic fixtures and 26 new adversarial cases parsed; unique IDs within each file: PASS.
- Archive checksum manifest and ZIP CRC: verified at packaging.

No Flutter/Android build, live AI inference, phone alarm/TTS, app security penetration test, clinical evaluation or production deployment performed. All actual application gates remain NOT_RUN. Reference oracle covers finite calendar recurrence only, not DST/ongoing/OS behavior.
