# G2/G3 owner runbook — connected-synthetic staging deployment

**Scope:** everything below is performed by the owner in their own terminal /
dashboards. The coding agent never sees or handles any credential, invite,
token, or key. **Never paste a secret, invite, token, or API key into chat,
git, or screenshots.** Synthetic (fictional) data only — never real patient
data in this gate.

## 0. Reviewed artifact (deploy exactly this code)

- Deploy from current `main` HEAD (print it with `git rev-parse HEAD` in
  §0 and report it back). Gateway-relevant commits: `85262d3` (Worker +
  budget/retry/mode gate), `adb4ef7` (text-evidence citation fix),
  `f8601c5` (app connected-mode client), and the Flash-Lite model switch
  (D14). Preferred initial model: `gemini-3.5-flash-lite`.
- Before deploying, prove the artifact is the reviewed one:

```powershell
cd <repo>\services\gateway
git rev-parse HEAD          # note this SHA; report it back after deploy
npm ci                      # installs pinned wrangler 4.170.0 from package-lock.json (Node >= 22.12)
npm test                    # must print: pass 40, fail 0
npx wrangler --version      # must print 4.170.0 — never an unpinned latest
```

Cloudflare's GitHub-triggered build runs `npx wrangler deploy` at the
**repository root**, which intentionally has no `wrangler.toml` (observed
failure 2026-12-17: "Could not detect a directory containing static
files"). That failure is the control working as designed: **pushes must
never auto-deploy**. Disable the automatic build in the dashboard before
proceeding (§7, first step). The only deploy path is the manual sequence
below, from `services\gateway`.

- You will make exactly two owner-local edits before deploy (D1 `database_id`
  and the two global caps, §4). Commit them as
  `chore(gateway): staging D1 binding and free-tier caps` — that commit
  becomes the deployed SHA. No other code changes.

## 1. Prerequisites

- Cloudflare account (free plan is sufficient for staging) and a browser
  session for `wrangler login`.
- Google AI Studio project with a Gemini API key
  (https://aistudio.google.com/apikey) on the **free tier** (no billing —
  see §6 for what that implies).
- Node.js ≥ 22 locally (Wrangler runs via `npx`; the gateway has zero
  runtime dependencies, nothing to `npm install` for production).

## 2. G2 — Cloudflare login

```powershell
cd <repo>\services\gateway
npx wrangler login        # opens browser; approve access for your account only
npx wrangler whoami       # confirm it is your personal/study account
```

## 3. Database binding (D1)

```powershell
npx wrangler d1 create aushadhi-gateway
```

Wrangler prints a `database_id`. Paste it into `wrangler.toml` (line 30,
replacing `REPLACE_WITH_D1_DATABASE_ID`). The binding name must stay `DB`
(the code reads `env.DB`). Then apply the schema:

```powershell
npx wrangler d1 migrations apply aushadhi-gateway --remote
```

Expected tables: `invites`, `tokens`, `counters`, `leases`, `ledger`
(metadata only — hashes, counters, digests; no prompts/media/proposals).

## 4. Staging variables (free-tier sizing — important)

In `wrangler.toml` `[vars]`, set the two required global caps (currently
commented out; the Worker fails closed with `503` while they are unset):

```toml
GLOBAL_DAILY_CAP = "400"
GLOBAL_DAILY_UNIT_CAP = "2000"
```

Rationale: `gemini-3.5-flash-lite` on the **free tier allows 500
requests/day per project** (see §6); 400 leaves margin for retries and
smoke tests instead of converting the excess into provider `429`s. Unit
costs: text = 1, image = +2, audio = +3 (worst case 8/request), so 2000
units covers a media-heavy day while typical text-only traffic uses far
less. Everything else stays as reviewed: `MODE = "synthetic"`,
`PROVIDER = "gemini"`, `GEMINI_MODEL = "gemini-3.5-flash-lite"`,
`DEVICE_DAILY_CAP = "20"`, `DEVICE_DAILY_UNIT_CAP = "160"`,
`GLOBAL_INFLIGHT_LIMIT = "4"`, `ALLOWED_CONSENT_VERSIONS = "v1"`,
`IP_DAILY_ENROLL_LIMIT = "50"` (staging-raised from the code default 10
after repeated enrollment retries exhausted it; resets at UTC midnight).
Do **not** set `ALLOW_MEMORY_STORE` in staging (production must use D1).

## 5. G3 — API key secret (your terminal only, AFTER §7 healthz passes)

Order matters: deploy and verify the Worker first (§7), **then** add the
key. Until the key exists the Worker serves `/healthz` but fails closed
(`503`) on analyze — exactly the safe pre-secret state.

1. Create/copy the key in Google AI Studio → API keys. Treat it like a
   password; **do not show it to anyone or any agent**.
2. In your terminal (from `services\gateway`):

```powershell
npx wrangler secret put GEMINI_API_KEY
```

   Wrangler prompts; paste the key into that prompt only. It is stored as a
   Worker secret — never in git, never in `wrangler.toml`.
3. Verify presence without revealing it:

```powershell
npx wrangler secret list    # must list GEMINI_API_KEY (name only)
```

## 6. Model, modalities, free-tier eligibility

Reviewed against Google's current docs (Dec 2026):

- **Model:** `gemini-3.5-flash-lite` (stable, July 2026; D14). Inputs:
  text, image, video, audio, PDF. Output: text. Input limit 1,048,576
  tokens. Structured outputs supported (the gateway requests JSON text
  and validates the shape itself — no `responseSchema` coupling, D10).
  Multimodal coverage is exactly what staging needs: medicine-packaging
  photos (image in) and voice notes (audio in).
- **Free tier:** available for this model with no billing attached.
  Current per-project limits for Gemini 3.5 Flash-Lite free tier:
  **10 requests/min · 250K input tokens/min · 500 requests/day**
  (resets midnight Pacific). Limits are per project, not per key, and
  Google states they are not guaranteed — your AI Studio rate-limit page
  is authoritative for your project. (For reference only — billing stays
  **disabled**: paid list price is $0.30/M input tokens, $2.50/M output.)
- **Model switching without app rebuilds:** the model is chosen entirely
  server-side. To try another model later (e.g. `gemini-4-hydrogen`),
  change `GEMINI_MODEL` in `wrangler.toml`, run `npx wrangler deploy` —
  installed APKs pick it up on their next request. No new API
  dependencies are introduced by switching; the provider adapter already
  validates the model id and fails closed on a bad one.
- **Free-tier data terms:** content sent on the free tier may be used by
  Google to improve its products. This is precisely why staging runs
  `MODE = "synthetic"` with fictional data only, and why the server
  rejects any `approved_real` request (§8).
- Our gateway caps (400/day global, 4 in-flight, per-device budgets) sit
  deliberately **below** provider limits so quota is spent by enrolled
  study devices only, never by anonymous traffic.

## 7. Disable automatic builds, then deploy and verify

**First — Cloudflare dashboard:** Workers & Pages → `ausadhiai` →
Settings → Build (or "Deployments"/Git integration) → **disconnect the
Git repository / turn off automatic deployments**. Leave it manual-only:
a push must never reach production without your review, the pinned
tooling below, and the pre-deploy test run. (If you ever re-enable Git
builds, set the build root directory to `services/gateway` — the root
`npx wrangler deploy` failure on 2026-12-17 was exactly this mispointing.)

The Worker `name` in `wrangler.toml` is `ausadhiai`, matching your
existing dashboard Worker: deploying updates that Worker in place
(script + vars from `wrangler.toml`; existing secrets are preserved).
Before the first deploy, glance at the dashboard Worker's Variables
section — anything set there manually will be overwritten by
`wrangler.toml` on deploy, so `wrangler.toml` is the source of truth.

```powershell
npx wrangler deploy
```

Save the deployed URL (format
`https://ausadhiai.<your-subdomain>.workers.dev`). Verify **before**
adding any secret:

```powershell
curl.exe https://ausadhiai.<your-subdomain>.workers.dev/healthz
# expect: {"ok":true}
```

Only now run §5 (`wrangler secret put GEMINI_API_KEY`), then re-check
`/healthz` and continue with the enrollment smoke below.

### Private enrollment smoke (your terminal, fictional data only)

```powershell
npm run invite
# prints invite ONCE + a wrangler d1 execute INSERT command.
# Run the printed INSERT exactly as shown (hash only is stored).
```

Then enroll a device and make one synthetic analysis (replace placeholders):

```powershell
curl.exe -X POST https://<gateway>/v1/enroll -H "Content-Type: application/json" `
  -d "{\"invite\":\"<invite>\",\"device_id\":\"owner-smoke-001\"}"
# expect: {"token":"…","expires_at":…}   (30-day token; keep it in your terminal only)

curl.exe -X POST https://<gateway>/v1/analyze `
  -H "Authorization: Bearer <token>" -H "Content-Type: application/json" `
  -d "{\"schema_version\":\"1.1\",\"request_id\":\"11111111-1111-4111-8111-111111111111\",\"draft_revision\":0,\"evidence_snapshot_id\":\"smoke-1\",\"locale_hint\":\"en\",\"mode\":\"synthetic\",\"text\":\"Metformin 500 mg daily\",\"media\":[],\"context\":[],\"consent_version\":\"v1\"}"
# expect: HTTP 200 with a validated proposal JSON (schema_version 1.1)
```

Optional negative checks (all must hold):
`GET /v1/analyze` without token → `401`;
same `request_id` twice → second call `409` (provider not re-invoked);
body `mode:"approved_real"` → `422`.

### App enrollment (private device access)

```powershell
cd <repo>\apps\mobile
flutter build apk --release --dart-define=GATEWAY_URL=https://<gateway>
```

Install that APK, open **Settings → Connected AI (owner-authorized)**,
tick the consent box, paste a freshly minted invite, tap **Connect**.
The device id is auto-generated and persisted encrypted; the token is
stored in Android Keystore-backed secure storage. Disconnect any time
from the same screen (revokes server-side too).

## 8. Security confirmations (verified in source at `810d3ca`)

| Property | Mechanism | Source |
|---|---|---|
| Authentication | One-time invites consumed atomically (atomic `consumeInvite`); opaque 30-day bearer tokens stored **hashed** (`sha256Hex`), expiry + revocation checked per request; generic `401` for every enroll/auth failure | `src/index.js`, `src/store.js` |
| Atomic quota | Reservation-first budget: D1 `batch` with `CHECK (n >= 0)` aborts over-limit increments atomically; device/global request+unit caps, 60 s in-flight leases; timeouts charged, one charged retry max | `src/store.js`, `migrations/0001.sql`, D11 |
| Request validation | Strict allow-list body/media/context keys (extras → `422`); streamed 10 MiB cap (Content-Length never trusted); magic-byte MIME sniffing + pixel/dimension/duration caps; consent-version allow-list; server `MODE` gate rejects `approved_real` in synthetic staging | `src/validate.js`, D12 |
| Replay protection | Metadata-only ledger keyed by `request_id` digest (24 h TTL): duplicate → `409` without re-invoking the model; invites single-use; tokens revocable | `src/store.js`, `src/index.js` |
| Logging restrictions | No `console.*` anywhere in `src/`; observability disabled in `wrangler.toml`; D1 stores only hashes/counters/digests — no prompts, media, proposals, or health content | `wrangler.toml`, `src/*`, `migrations/0001.sql` |
| Outbound destinations | Exactly one: `https://generativelanguage.googleapis.com` (official Gemini host). No other fetch targets, no webhooks, no analytics | `src/providers.js:31` |
| Fail-closed defaults | Unset global caps, invalid `MODE`, missing `GEMINI_API_KEY`, or missing store binding → `503` with zero provider calls | `src/index.js` |

## 9. Emergency shutdown ladder (fastest first)

1. **Stop inference immediately (seconds):**
   `npx wrangler secret delete GEMINI_API_KEY` — provider calls now fail
   closed (`503`); enrollment/analyze stop serving AI. (Gets a fresh key
   later via §5.)
2. **Fail-close by config:** set `MODE = "local"` (or delete the two
   `GLOBAL_*` caps) in `wrangler.toml` and `npx wrangler deploy` → all
   analyze calls return `503` before any reservation.
3. **Revoke a device:** app Settings → Disconnect, or
   `POST /v1/revoke` with that device's token; nuclear option in D1:
   `UPDATE tokens SET revoked = 1` (optionally all rows).
4. **Rotate the provider key:** Google AI Studio → delete/recreate the
   key, then §5 again. Old key is dead everywhere instantly.
5. **Remove the Worker entirely:** `npx wrangler delete` (or Cloudflare
   dashboard → Workers → `ausadhiai` → Delete). Dropping staging
   data: `npx wrangler d1 delete aushadhi-gateway`.
6. The app side needs no action: a dead gateway surfaces template errors,
   keeps the user's message, and the on-device demo keeps working.

## 10. After you confirm G2/G3

Report back (no secrets!): deployed commit SHA, Worker URL, and smoke
results (healthz/enroll/analyze/401/409/422 outcomes). Then the agent runs
the connected-synthetic integration suite against **your** staging gateway:
real medicine-packaging photos (fictional packaging), voice notes,
multilingual (en/hi) conversation, contextual clarification, structured
extraction → explicit confirmation → local TTS + offline reminders, and
delivers a connected-mode APK with full evidence. Real patient data,
billing enablement, publishing, and any control weakening remain out of
scope.
