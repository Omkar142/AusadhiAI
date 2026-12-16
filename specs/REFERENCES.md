# Technical references (verify at implementation)
Selected official docs consulted on 16 December 2026; exact versions, model availability, pricing and license must be rechecked before installing/deploying. The design intentionally avoids fixed model IDs and hard promises of free availability.
- Gemini API audio: https://ai.google.dev/gemini-api/docs/audio
- Gemini API image: https://ai.google.dev/gemini-api/docs/image-understanding
- Gemini API structured output: https://ai.google.dev/gemini-api/docs/structured-output
- Gemini API terms: https://ai.google.dev/gemini-api/terms ; pricing https://ai.google.dev/gemini-api/docs/pricing ; key https://aistudio.google.com/apikey
- Cloudflare Worker secrets: https://developers.cloudflare.com/workers/configuration/secrets/ ; Wrangler commands https://developers.cloudflare.com/workers/wrangler/commands/workers/ ; best practices https://developers.cloudflare.com/workers/best-practices/
- Android alarms: https://developer.android.com/develop/background-work/services/alarms ; exact alarm permissions https://developer.android.com/about/versions/14/changes/schedule-exact-alarms ; API https://developer.android.com/reference/android/app/AlarmManager
- Android security: https://developer.android.com/privacy-and-security/keystore ; Flutter docs https://docs.flutter.dev/
- Sherpa ONNX Flutter TTS: https://k2-fsa.github.io/sherpa/onnx/flutter/tts-android.html ; runtime https://github.com/k2-fsa/sherpa-onnx
- Candidate voice models: https://huggingface.co/hexgrad/Kokoro-82M ; https://huggingface.co/ai4bharat/indic-parler-tts ; https://github.com/AI4Bharat/IndicF5 ; https://github.com/OHF-Voice/piper1-gpl ; https://huggingface.co/Supertone/supertonic-3
- OWASP MASVS: https://mas.owasp.org/MASVS/ ; OWASP API Security: https://owasp.org/API-Security/
No clinical, privacy or legal compliance is certified by these sources. Model and pack distribution licenses independently reviewed by implementer. Only selected technical behavior was verified; no live inference/device tests have been run.
