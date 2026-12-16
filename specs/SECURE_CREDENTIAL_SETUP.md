# Founder-only credential gates — never paste a key in an AI chat

**Default: no credentials until actually needed.** Codex/OpenCode can build mock mode entirely offline. The agent must display an owner-action message only at the relevant gate, then continue independent work. You never provide secret values to the coding agent or this chat. Use your own trusted browser or terminal not controlled/recorded by the agent. Confirm the official domain, disable screen sharing/recording, avoid clipboard sync, and clear clipboard afterward. If an agent asks for a key, password, cookie, token, OTP or signing secret in chat, refuse. No method can guarantee zero compromise; these steps minimize exposure.

| Gate | When needed | Founder action | Reply to agent (only) |
|---|---|---|---|
| G0 local mock | Now | No accounts/credentials needed; install official Flutter/Android SDK if missing, allow agent to use local repo and SDK | `G0 ready` or blocker |
| G1 private GitHub | When source collaboration/push needed | Create or select private repo in github.com; use GitHub CLI browser OAuth (`gh auth login --web`) or existing approved integration, scoped to repo; approve only intended private push | `G1 complete` + repo name if needed (not token) |
| G2 Cloudflare staging | When gateway is implemented, tested locally and ready for private staging | Sign in at dash.cloudflare.com in your own browser; authorize Wrangler via browser OAuth from your own isolated terminal, `npx wrangler login` inside reviewed gateway directory with pinned local Wrangler; coding agents must not have access to this CLI session or deployment identity; verify account and staging worker name; approve staging-only deployment with no provider key yet | `G2 complete` + non-secret staging worker name |
| G3 single AI API | When auth, rate limits, budget and redacted logging are verified | Create dedicated project/key at aistudio.google.com/apikey; use free/authorized quota for fictional data, restrict key where supported. Paste directly into Cloudflare Worker secret dashboard or official interactive CLI below | `G3 complete` (never key) |
| G4 device enrollment | When private connected APK is ready | Generate one-time invite via reviewed founder-only admin procedure, copy directly into the app's enrollment field; never send invite/session token to agents; no public/shared code | `G4 complete` or non-secret error code |
| G5 real-data pilot | Only after safety/security/privacy gates | Approve provider contract/terms, qualified clinical review, tested locales, consent, retention and deployment; may require paid project, explicit approval | `G5 approved` only after recorded signoffs |
| G6 store/signing | After release gates | Create Play Console account if desired, generate/upload signing material in official Android Studio/Play workflow, back up encrypted privately; never give agent passwords or signing file | `G6 approved` + non-secret build outcome |

## Recommended G3 method: dashboard (simplest)
1. In your own browser open https://aistudio.google.com/apikey. Verify the project, billing settings and key restrictions; create a dedicated key for the approved staging application. Do not paste it into Codex, OpenCode, chat, GitHub, a screenshot or a shared file. Do not enable billing without deliberate approval.
2. In https://dash.cloudflare.com/ open the **specific Aushadhi staging Worker** (not production). In its Settings / Variables and Secrets, add a **Secret** named `GEMINI_API_KEY` (not a plain text variable). Paste the key into the official secret field; save/deploy according to dashboard. UI labels may change; refer to official docs. Worker must already deny anonymous inference and enforce budget. Do not create a public unauthenticated proxy.
3. Return `G3 complete` to the coding agent. Agent may verify authenticated synthetic request success or secret name only; it must never inspect/print the value. Clear clipboard, close private key display.

## Alternative G3: official interactive CLI in your own terminal
Run in the gateway directory after reviewing pinned dependencies and the staging configuration. Confirm staging worker/environment explicitly. No agent terminal, transcript, shell tracing or session recording. `wrangler secret put` may deploy a version immediately; owner approves this staging change. If the prompt is not private/hidden, cancel and use dashboard. Do not pass key as CLI argument or environment variable. The commands contain no secret:
```sh
npx wrangler login
npx wrangler secret put GEMINI_API_KEY --env staging
```
When Wrangler prompts for secret value, paste it there, not after the command. Verify it targets the correct staging worker. `--env staging` requires that environment to be configured by the coding agent; do not substitute production. If using another approved provider later, change secret name deliberately and update config, do not add unused credentials. Agent can list secret names only if needed, not values. No local `.env` required in the recommended flow: mock locally, real synthetic requests via authenticated staging. If local provider testing is unavoidable, use a separate temporary local credential in a reviewed OS secret manager or private ignored `.dev.vars`, not accessible to agents; prefer remote secret. Never write actual key to `.env.example`, wrangler vars, APK, `.dart-define`, GitHub, logs, docs, code or shared folders.

## Agent message template
```
OWNER ACTION REQUIRED — G3
Reason: synthetic AI integration is ready; server-side provider key missing.
Action: use your own trusted browser -> Cloudflare staging Worker -> add Secret GEMINI_API_KEY.
Official docs: https://developers.cloudflare.com/workers/configuration/secrets/
Reply only: G3 complete (or a redacted error code). Do not paste the key here.
Independent work continues in mock mode.
```
## Recovery
If pasted into a coding chat or commit, assume exposed: revoke it in provider dashboard, create a fresh scoped key, update Worker secret, inspect redacted access/billing, notify owner and scan history. Do not merely delete the message. If credentials are already configured, verify non-secret status and skip gate. No agent should ever ask for Google/GitHub/Cloudflare login password, OTP, recovery code or cookie. No extra Groq/Qwen/DeepSeek/Z.ai/Hugging Face credentials required for the baseline runtime (coding-agent access separate).

## V1.1 hard gate: privileged deployment separation
Before G2/G3, Codex delivers reviewed commit SHA, artifact/build instructions, redacted test results, dependency and outbound-call review. Owner verifies exact source and independently deploys using own trusted browser/terminal; agent must not run cloud deploy, access owner CLI tokens, share terminal recordings or read secret values. Owner adds secret only to that reviewed staging deployment after auth and atomic budget checks. All future secret-bearing Worker changes repeat review and owner-only deploy. If coding agents already share a machine/account with cloud credentials, isolate agent OS context/permissions or revoke credentials first; a code deployment grant can expose runtime secrets. Do not rely on hidden fields alone. In invite/signing gates paste only into trusted app field or official tool (never agent prompt); confirm exact app/build and private setting. No automatic public deployment, paid change or real-data use.
