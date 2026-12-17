# Aushadhi AI gateway (Cloudflare Worker) — implemented, NOT deployed

Narrow authenticated AI proxy that holds the single provider secret. Devices
never see provider credentials. The gateway is a stateless relay: prompts,
media and proposals are never persisted, cached or logged. Storage (D1 in
production) holds only invite/token hashes, fixed-window counters,
short-lived in-flight leases and a metadata-only request ledger (opaque
digests + status, 24h TTL) used to charge budget and reject duplicate
`request_id`s without re-invoking the model.

Contracts: `specs/API_CONTRACTS.md`, `specs/AI_OUTPUT_AND_TRUST.md`,
`specs/RELEASE_AND_OPERATIONS.md`, `specs/contracts/proposal.schema.json`.
Deployment is owner-gated (gates G2/G3); agents never deploy or handle
secrets.

## Layout

| File | Purpose |
|---|---|
| `src/index.js` | Worker `fetch` handler: routing, enrollment, bearer auth, mode/consent gate, atomic budget reservation, single retry, server-bound echoes, typed errors |
| `src/providers.js` | `GeminiProvider` (official host, strict JSON, timeout/error mapping) and deterministic `MockProvider` |
| `src/store.js` | `MemoryStore` (serialized; tests and `ALLOW_MEMORY_STORE=1` dev) and `D1Store` |
| `src/validate.js` | Body validation, extra-key rejection, media magic-byte/dimension/duration caps, proposal shape validation, provenance field pattern |
| `migrations/0001.sql` | D1 schema (`invites`, `tokens`, `counters`, `leases`, `ledger`) |
| `scripts/create-invite.mjs` | Founder CLI: mint a one-time invite (prints it once + D1 insert) |
| `test/gateway.test.js` | Node 22 test suite (38 tests, zero dependencies) |

## Run tests

```
cd services/gateway
npm test        # node --test (auto-discovers test/*.test.js)
```

## Endpoints

- `GET /healthz` → `{ ok: true }`. No secrets, no stack traces.
- `POST /v1/enroll` — body `{ invite, device_id }`, JSON only, ≤ 4096 bytes.
  Per-hashed-IP daily and per-invite-hourly limits fail closed; the invite is
  consumed atomically at most once; returns an opaque 30-day device token.
  Every failure across invalid invite/device/body/mime is a generic `401`.
- `POST /v1/analyze` — `Authorization: Bearer <device token>`. Request shape
  per `specs/API_CONTRACTS.md`; media capped by magic-byte sniff, pixel/audio
  duration limits and a streamed 10 MiB body cap (Content-Length is never
  trusted). Returns a shape-validated proposal with `schema_version`,
  `draft_revision` and `evidence_snapshot_id` bound server-side. No writes
  to health records.
- `POST /v1/revoke` — authenticated token revocation (`{ ok: true }`).
- `/v1/admin/invites` (and every unknown path) → `404`. Invites are minted
  only through the CLI + D1.

## Error mapping

| Status | Body | When |
|---|---|---|
| 401 | `{error:"unauthorized"}` | Missing/invalid/expired/revoked token; bad enroll attempt |
| 409 | `{error:"duplicate_request"}` | `request_id` already in the ledger (provider not re-invoked) |
| 413 | `{error:"too_large"}` | Streamed body exceeds cap |
| 422 | `{error:"invalid"}` | Malformed body, unsupported extras, bad consent/mode, bad media |
| 429 | `{error:"rate_limited"}` | Enroll IP daily limit (bounded `Retry-After`) |
| 429 | `{error:"busy"}` | Per-device or global in-flight limit (`Retry-After: 5`) |
| 429 | `{error:"quota_exceeded"}` | Device/global daily request or unit budget (`Retry-After` to UTC midnight, 60–86400) |
| 503 | `{error:"ai_unavailable"}` | Provider error, unconfigured provider, unset global caps, invalid `MODE`, missing store |
| 504 | `{error:"ai_timeout"}` | Provider timed out (charged; never retried) |

## Budget and retry semantics

- Request quota is counted when the reservation succeeds; in-flight leases
  expire after 60 s.
- Provider cost units are reserved for the maximum single attempt:
  base text = 1, each image = +2, each audio clip = +3. Timeouts consume
  reserved units (no refund).
- At most one retry, only for malformed provider structure (bad JSON, shape
  failures, unreadable 2xx body). The retry is charged units under its own
  ledger key via `reserveAttempt` and never re-counts request quota.
- No cross-provider fallback. Client retries reuse no state.

## Mode and consent gate

- `consent_version` must be in `ALLOWED_CONSENT_VERSIONS` (default `v1`).
- `MODE` must be `synthetic` or `approved_real`; anything else (`local`,
  unset) fails closed with `503` before any reservation.
- `synthetic` server rejects body `mode:"approved_real"` (`422`);
  `approved_real` accepts both modes (synthetic input is strictly less
  risky).
- `GLOBAL_DAILY_CAP` and `GLOBAL_DAILY_UNIT_CAP` are REQUIRED for
  `/v1/analyze`; while unset the worker returns `503` with zero provider
  calls.

## Configuration (`wrangler.toml` vars / secrets)

| Name | Meaning |
|---|---|
| `MODE` | `synthetic` \| `approved_real` (anything else fails closed) |
| `ALLOWED_CONSENT_VERSIONS` | Comma-separated accepted consent versions (default `v1`) |
| `PROVIDER` | `gemini` (production) or `mock` (explicit dev only) |
| `GEMINI_API_KEY` | Worker secret via `wrangler secret put` — never in git or chat |
| `GEMINI_MODEL` | Model id override (default pinned `gemini-3.5-flash-lite`; server-side only — changing it never requires an app rebuild, D14) |
| `GLOBAL_DAILY_CAP` | Required global requests/day (set after owner price review) |
| `GLOBAL_DAILY_UNIT_CAP` | Required global cost units/day |
| `DEVICE_DAILY_CAP` | Per-device requests/day (default 20) |
| `DEVICE_DAILY_UNIT_CAP` | Per-device units/day (default 160) |
| `GLOBAL_INFLIGHT_LIMIT` | Concurrent provider calls (default 4) |
| `IP_DAILY_ENROLL_LIMIT` | Hashed-IP enroll attempts/day (default 10) |
| `INVITE_HOURLY_ENROLL_LIMIT` | Per-invite-hash enroll attempts/hour (default 5) |
| `ALLOW_MEMORY_STORE` | `1` enables in-memory store for local dev only |
| `DB` | D1 binding; without it (and without `ALLOW_MEMORY_STORE=1`) auth routes return `503` |

## Owner-gated deployment (G2/G3 — not yet done)

The repository is deploy-ready but nothing has been deployed. Owner steps:

1. `npx wrangler login` (G2).
2. `npx wrangler d1 create aushadhi-gateway`, put `database_id` in
   `wrangler.toml`, apply `migrations/0001.sql` with `--remote`.
3. After price review, set `GLOBAL_DAILY_CAP` / `GLOBAL_DAILY_UNIT_CAP`
   (staging guidance for the free tier: 400 requests and 2000 units/day —
   below the 500 RPD provider free limit for `gemini-3.5-flash-lite`).
4. `npx wrangler secret put GEMINI_API_KEY` in the owner terminal (G3).
5. `npx wrangler deploy`; verify `GET /healthz`.
6. Mint an invite with `npm run invite` and insert its hash via the printed
   D1 command.

App-side seam: `AiProvider.analyze(AnalyzeRequest)` in
`apps/mobile/lib/domain/models.dart`; connected mode swaps `MockAiProvider`
for the gateway client behind the identical interface, with
enrollment-token auth (OS secure storage), bounded media, typed errors and
fail-closed behaviour.
