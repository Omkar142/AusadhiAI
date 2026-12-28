// Aushadhi AI gateway — narrow authenticated AI proxy (Cloudflare Worker).
// Holds the single provider secret; devices never see it. The gateway is a
// stateless relay: prompts, media and proposals are never persisted or
// logged. Storage (D1 in production) holds only invite/token hashes,
// fixed-window counters, short-lived in-flight leases and a metadata-only
// request ledger (opaque digests + status, 24h TTL) used to charge budget
// and reject duplicate request ids without re-invoking the model.

import { GeminiProvider, MockProvider } from './providers.js';
import { D1Store, MemoryStore, LEASE_TTL_MS } from './store.js';
import { MAX_BODY_BYTES, validateAnalyzeBody, validateProposalShape } from './validate.js';

const TOKEN_TTL_MS = 30 * 24 * 3600 * 1000;
const ENROLL_BODY_BYTES = 4096;
const INVITE_RE = /^[A-Za-z0-9_-]{32,128}$/;
const DEVICE_ID_RE = /^[A-Za-z0-9._-]{8,128}$/;

export function resolveConfig(env = {}) {
  const posInt = (v, fallback) => {
    if (v === undefined || v === null || v === '') return fallback;
    const n = Number(v);
    return Number.isInteger(n) && n > 0 ? n : fallback;
  };
  const reqInt = (v) => {
    if (v === undefined || v === null || v === '') return null;
    const n = Number(v);
    return Number.isInteger(n) && n > 0 ? n : null;
  };
  const allowedConsent = new Set(
    String(env.ALLOWED_CONSENT_VERSIONS || 'v1')
      .split(',').map((s) => s.trim()).filter(Boolean),
  );
  return {
    mode: typeof env.MODE === 'string' && env.MODE ? env.MODE : 'local',
    allowedConsent,
    globalDailyCap: reqInt(env.GLOBAL_DAILY_CAP),
    globalDailyUnitCap: reqInt(env.GLOBAL_DAILY_UNIT_CAP),
    deviceDailyCap: posInt(env.DEVICE_DAILY_CAP, 20),
    deviceDailyUnitCap: posInt(env.DEVICE_DAILY_UNIT_CAP, 160),
    globalInflightLimit: posInt(env.GLOBAL_INFLIGHT_LIMIT, 4),
    ipDailyEnrollLimit: posInt(env.IP_DAILY_ENROLL_LIMIT, 10),
    inviteHourlyEnrollLimit: posInt(env.INVITE_HOURLY_ENROLL_LIMIT, 5),
    // One-tap quick-enroll for real users (no Settings/invite typing).
    // Disabled unless the owner sets QUICK_ENROLL=1. Strict per-IP cap.
    quickEnrollEnabled: env.QUICK_ENROLL === '1',
    quickEnrollIpDailyLimit: posInt(env.QUICK_ENROLL_IP_DAILY_LIMIT, 5),
  };
}

/**
 * Estimated maximum provider cost units for one attempt:
 * base text request = 1, each image = +2, each audio clip = +3.
 */
export function estimateUnits(media) {
  let units = 1;
  for (const m of media || []) {
    if (typeof m?.mime !== 'string') continue;
    if (m.mime.startsWith('image/')) units += 2;
    else if (m.mime.startsWith('audio/')) units += 3;
  }
  return units;
}

async function sha256Hex(text) {
  const buf = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function randomToken() {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
}

function json(body, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'x-content-type-options': 'nosniff',
      ...extraHeaders,
    },
  });
}

// 503 bodies carry only a sanitized diagnostic `detail` code (config gate,
// upstream HTTP status class, store failure) — never upstream bodies,
// secrets, or request content. The app maps by `error` alone; `detail`
// exists for owner-side diagnosis via curl/dashboard.
const unavailable = (detail) =>
  json(detail ? { error: 'ai_unavailable', detail } : { error: 'ai_unavailable' }, 503);

function failureDetail(failure) {
  if (!failure) return 'provider_error';
  if (failure.code === 'provider_not_configured') return 'key_missing';
  if (failure.code === 'malformed_output') {
    // Sanitized sub-stage only (parse stage / first shape-error field code);
    // never upstream text or values. Lets the owner tell json_parse apart
    // from shape failures from the 503 detail alone.
    const stageOk = typeof failure.malformedStage === 'string'
      && /^[A-Za-z0-9_]+$/.test(failure.malformedStage);
    const subOk = typeof failure.shapeError === 'string'
      && /^[A-Za-z0-9_]+$/.test(failure.shapeError);
    if (!stageOk) return 'malformed_output';
    return `malformed_output:${failure.malformedStage}${subOk ? `:${failure.shapeError}` : ''}`;
  }
  if (failure.status === 504 || failure.code === 'ai_timeout') return 'provider_timeout';
  if (failure.network === true) {
    return typeof failure.errName === 'string' && /^[A-Za-z0-9_]+$/.test(failure.errName)
      ? `provider_network:${failure.errName}`
      : 'provider_network';
  }
  if (Number.isInteger(failure.upstreamStatus)) return `provider_http_${failure.upstreamStatus}`;
  return 'provider_error';
}
const genericAuthError = () => json({ error: 'unauthorized' }, 401);

function mediaType(request) {
  const ct = request.headers.get('content-type') || '';
  return ct.split(';')[0].trim().toLowerCase();
}

function utcDay(now) {
  return new Date(now).toISOString().slice(0, 10);
}

function utcHour(now) {
  return new Date(now).toISOString().slice(0, 13);
}

function secondsUntilUtcMidnight(now) {
  const d = new Date(now);
  const next = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
  const secs = Math.ceil((next - now) / 1000);
  return Math.min(86400, Math.max(60, secs));
}

/**
 * Reads a request body while enforcing a hard byte cap. Never trusts the
 * declared Content-Length alone (it may be absent or wrong).
 * Returns {text} | {tooLarge:true} | {error:true}.
 */
export async function readBodyLimited(request, maxBytes) {
  const declared = Number(request.headers.get('content-length') || 0);
  if (Number.isFinite(declared) && declared > maxBytes) return { tooLarge: true };
  if (!request.body) {
    let text;
    try { text = await request.text(); } catch { return { error: true }; }
    if (new TextEncoder().encode(text).byteLength > maxBytes) return { tooLarge: true };
    return { text };
  }
  const reader = request.body.getReader();
  const chunks = [];
  let total = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        try { await reader.cancel(); } catch { /* already closed */ }
        return { tooLarge: true };
      }
      chunks.push(value);
    }
  } catch {
    return { error: true };
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.byteLength;
  }
  return { text: new TextDecoder().decode(out) };
}

function shapeFailure(shapeError) {
  const e = new Error('malformed_output');
  e.code = 'malformed_output';
  e.status = 503;
  e.retryable = true;
  // No argument: provider returned a non-object. With a shape-error code:
  // proposal parsed as JSON but failed validateProposalShape (first code).
  e.malformedStage = shapeError ? 'shape' : 'non_object';
  if (shapeError) e.shapeError = shapeError;
  return e;
}

function reservationFailure(res, now) {
  switch (res.reason) {
    case 'duplicate':
      return json({ error: 'duplicate_request' }, 409);
    case 'inflight':
      return json({ error: 'busy' }, 429, { 'retry-after': '5' });
    case 'device_daily':
    case 'global_daily':
    case 'device_units':
    case 'global_units':
    case 'quota_exceeded':
      return json({ error: 'quota_exceeded' }, 429, {
        'retry-after': String(secondsUntilUtcMidnight(now)),
      });
    default:
      return unavailable(res.reason === 'store' ? 'store_error' : 'reservation_failed');
  }
}

/**
 * @param {{store: object|null, provider: object|null, config?: object}} deps
 *   `store === null` fail-closes every authenticated route (503). `config`
 *   is the output of resolveConfig(); when omitted the fail-closed defaults
 *   apply (mode local, global caps unset).
 */
export function createHandler({ store = null, provider = null, config }) {
  const cfg = config || resolveConfig({});

  async function handleEnroll(request, now) {
    if (mediaType(request) !== 'application/json') return genericAuthError();
    const read = await readBodyLimited(request, ENROLL_BODY_BYTES);
    if (read.tooLarge) return json({ error: 'too_large' }, 413);
    if (read.error) return genericAuthError();
    let body;
    try { body = JSON.parse(read.text); } catch { return genericAuthError(); }
    if (!body || typeof body !== 'object' || Array.isArray(body)) return genericAuthError();
    const invite = typeof body.invite === 'string' ? body.invite : '';
    const deviceId = typeof body.device_id === 'string' ? body.device_id : '';
    if (!INVITE_RE.test(invite) || !DEVICE_ID_RE.test(deviceId)) return genericAuthError();

    const ip = (request.headers.get('cf-connecting-ip') || 'unknown').trim() || 'unknown';
    try {
      const ipBucket = await sha256Hex(ip + ':' + utcDay(now));
      const ipOk = await store.hit('enroll:ip:' + ipBucket, cfg.ipDailyEnrollLimit);
      if (!ipOk) {
        return json({ error: 'rate_limited' }, 429, {
          'retry-after': String(secondsUntilUtcMidnight(now)),
        });
      }
      const inviteHash = await sha256Hex(invite);
      const invOk = await store.hit(
        'enroll:inv:' + inviteHash + ':' + utcHour(now), cfg.inviteHourlyEnrollLimit);
      if (!invOk) return genericAuthError();
      const consumed = await store.consumeInvite(inviteHash, now);
      if (!consumed) return genericAuthError();
      const token = randomToken();
      const tokenHash = await sha256Hex(token);
      const expiresAt = now + TOKEN_TTL_MS;
      await store.createToken(tokenHash, deviceId, expiresAt);
      return json({ token, expires_at: expiresAt });
    } catch {
      return unavailable('store_error');
    }
  }

  async function authenticate(request, now) {
    const header = request.headers.get('authorization') || '';
    const bearer = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    if (bearer.length < 20 || bearer.length > 256) return { response: genericAuthError() };
    const tokenHash = await sha256Hex(bearer);
    let row;
    try { row = await store.getToken(tokenHash); } catch { return { response: unavailable('store_error') }; }
    if (!row || row.revoked || row.expiresAt <= now) return { response: genericAuthError() };
    return { tokenHash, deviceId: row.deviceId };
  }

  async function handleQuickEnroll(request, now) {
    // One-tap connect: no invite, no Settings. Owner-flag-gated
    // (QUICK_ENROLL=1) and capped far stricter than invite enroll.
    // Full analyze caps/consent/mode gates still apply afterwards.
    if (!cfg.quickEnrollEnabled) return json({ error: 'not_found' }, 404);
    if (mediaType(request) !== 'application/json') return genericAuthError();
    const read = await readBodyLimited(request, 1024);
    if (read.tooLarge) return json({ error: 'too_large' }, 413);
    if (read.error) return genericAuthError();
    let body;
    try { body = JSON.parse(read.text); } catch { return genericAuthError(); }
    if (!body || typeof body !== 'object' || Array.isArray(body)) return genericAuthError();
    const deviceId = typeof body.device_id === 'string' ? body.device_id : '';
    if (!DEVICE_ID_RE.test(deviceId)) return genericAuthError();
    const ip = (request.headers.get('cf-connecting-ip') || 'unknown').trim() || 'unknown';
    try {
      const ipBucket = await sha256Hex(ip + ':' + utcDay(now));
      const ok = await store.hit('quick-enroll:ip:' + ipBucket, cfg.quickEnrollIpDailyLimit);
      if (!ok) {
        return json({ error: 'rate_limited' }, 429, {
          'retry-after': String(secondsUntilUtcMidnight(now)),
        });
      }
      const token = randomToken();
      const tokenHash = await sha256Hex(token);
      const expiresAt = now + TOKEN_TTL_MS;
      await store.createToken(tokenHash, deviceId, expiresAt);
      return json({ token, expires_at: expiresAt });
    } catch {
      return unavailable('store_error');
    }
  }

  async function handleRevoke(auth) {
    try {
      await store.revokeToken(auth.tokenHash);
    } catch {
      return unavailable('store_error');
    }
    return json({ ok: true });
  }

  async function handleAnalyze(request, now, auth) {
    if (cfg.mode !== 'synthetic' && cfg.mode !== 'approved_real') return unavailable('mode_invalid');
    if (cfg.globalDailyCap == null || cfg.globalDailyUnitCap == null) return unavailable('caps_unset');
    if (!provider || provider.configured === false) {
      const detail = !provider
        ? 'provider_unavailable'
        : provider.invalidModel
          ? 'model_invalid'
          : 'key_missing';
      return unavailable(detail);
    }
    if (mediaType(request) !== 'application/json') return json({ error: 'invalid' }, 422);

    const read = await readBodyLimited(request, MAX_BODY_BYTES);
    if (read.tooLarge) return json({ error: 'too_large' }, 413);
    if (read.error) return json({ error: 'invalid' }, 422);
    let body;
    try { body = JSON.parse(read.text); } catch { return json({ error: 'invalid' }, 422); }

    const v = validateAnalyzeBody(body, {
      allowedConsent: cfg.allowedConsent,
      serverMode: cfg.mode,
    });
    if (v.error) {
      return json(v.detail ? { error: v.error, detail: v.detail } : { error: v.error }, v.status || 422);
    }

    const dayKey = utcDay(now);
    const rid = await sha256Hex(v.requestId);
    const ledgerKey = await sha256Hex('ledger:' + auth.tokenHash + ':' + rid);
    const leaseKey = await sha256Hex('lease:' + auth.tokenHash);
    const units = estimateUnits(v.media);
    const reservation = {
      ledgerKey,
      deviceId: auth.tokenHash,
      units,
      now,
      deviceReqKey: `dev:${auth.tokenHash}:${dayKey}:req`,
      deviceReqLimit: cfg.deviceDailyCap,
      globalReqKey: `global:${dayKey}:req`,
      globalReqLimit: cfg.globalDailyCap,
      deviceUnitsKey: `dev:${auth.tokenHash}:${dayKey}:units`,
      deviceUnitsLimit: cfg.deviceDailyUnitCap,
      globalUnitsKey: `global:${dayKey}:units`,
      globalUnitsLimit: cfg.globalDailyUnitCap,
      leaseKey,
      leaseExpiresAt: now + LEASE_TTL_MS,
      globalInflightLimit: cfg.globalInflightLimit,
    };

    let reserved;
    try { reserved = await store.reserve(reservation); } catch { return unavailable('store_error'); }
    if (!reserved.ok) return reservationFailure(reserved, now);

    const providerReq = {
      request_id: v.requestId,
      draft_revision: v.draftRevision,
      evidence_snapshot_id: v.snapshotId,
      locale_hint: v.localeHint,
      text: v.text,
      media: v.media,
      context: v.context,
    };
    const evidenceIds = new Set(v.media.map((m) => m.evidence_id));
    evidenceIds.add('text:' + v.requestId);

    let activeKey = ledgerKey;
    try {
      let attempt = 1;
      for (;;) {
        let raw = null;
        let failure = null;
        try {
          raw = await provider.analyze(providerReq);
        } catch (err) {
          failure = err || new Error('provider_failed');
        }
        if (!failure) {
          if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
            failure = shapeFailure();
          } else {
            // Bind echoes server-side: never trust provider-supplied
            // revision ids or schema version.
            raw.schema_version = '1.1';
            raw.draft_revision = v.draftRevision;
            raw.evidence_snapshot_id = v.snapshotId;
            const shapeErrors = validateProposalShape(raw, {
              draftRevision: v.draftRevision,
              snapshotId: v.snapshotId,
              evidenceIds,
            });
            if (shapeErrors.length === 0) {
              try { await store.finalizeLedger(activeKey, 'done'); } catch { /* metadata only */ }
              return json(raw, 200);
            }
            failure = shapeFailure(shapeErrors[0]);
          }
        }

        // At most one retry, only for malformed provider structure.
        const retryable = failure.retryable === true && attempt === 1;
        if (!retryable) {
          const timedOut = failure.status === 504;
          try {
            await store.finalizeLedger(activeKey, 'error:' + (failure.code || 'shape'));
          } catch { /* metadata only */ }
          return json(
            timedOut
              ? { error: 'ai_timeout', detail: 'provider_timeout' }
              : { error: 'ai_unavailable', detail: failureDetail(failure) },
            timedOut ? 504 : 503);
        }

        // The retry is a separate provider attempt and is charged units
        // under its own ledger entry; it never re-counts request quota.
        const retryKey = await sha256Hex('ledger:' + auth.tokenHash + ':' + rid + ':2');
        let retryRes;
        try {
          retryRes = await store.reserveAttempt({
            ...reservation, ledgerKey: retryKey, now: Date.now(),
          });
        } catch {
          retryRes = { ok: false, reason: 'store' };
        }
        if (!retryRes.ok) {
          const timedOut = failure.status === 504;
          try {
            await store.finalizeLedger(activeKey, 'error:' + (failure.code || 'shape'));
          } catch { /* metadata only */ }
          return json(
            timedOut
              ? { error: 'ai_timeout', detail: 'provider_timeout' }
              : { error: 'ai_unavailable', detail: failureDetail(failure) },
            timedOut ? 504 : 503);
        }
        try {
          await store.finalizeLedger(activeKey, 'error:' + (failure.code || 'shape'));
        } catch { /* metadata only */ }
        activeKey = retryKey;
        attempt = 2;
      }
    } finally {
      try { await store.releaseLease(leaseKey); } catch { /* lease expires on its own */ }
    }
  }

  return async function handle(request) {
    const url = new URL(request.url);
    const path = url.pathname;
    const method = request.method;
    const now = Date.now();

    if (method === 'GET' && path === '/healthz') return json({ ok: true });
    if (path === '/v1/admin/invites') return json({ error: 'not_found' }, 404);

    if (!store) {
      if (path === '/v1/enroll' || path === '/v1/quick-enroll' || path === '/v1/analyze' || path === '/v1/revoke') {
        return unavailable('store_missing');
      }
      return json({ error: 'not_found' }, 404);
    }

    if (method === 'POST' && path === '/v1/enroll') return handleEnroll(request, now);
    if (method === 'POST' && path === '/v1/quick-enroll') return handleQuickEnroll(request, now);

    if (method === 'POST' && (path === '/v1/analyze' || path === '/v1/revoke')) {
      const auth = await authenticate(request, now);
      if (auth.response) return auth.response;
      if (path === '/v1/revoke') return handleRevoke(auth);
      return handleAnalyze(request, now, auth);
    }

    return json({ error: 'not_found' }, 404);
  };
}

function buildProvider(env) {
  if ((env.PROVIDER || 'mock') === 'mock') return new MockProvider();
  try {
    return new GeminiProvider({
      apiKey: env.GEMINI_API_KEY,
      model: env.GEMINI_MODEL || undefined,
    });
  } catch {
    // Invalid model id: distinguishable from a missing key at the gate.
    return {
      configured: false,
      invalidModel: true,
      async analyze() {
        const e = new Error('invalid_model_id');
        e.code = 'invalid_model_id';
        e.status = 503;
        e.retryable = false;
        throw e;
      },
    };
  }
}

let memoryFallback = null;

export function createDeps(env = {}) {
  let store = null;
  if (env.DB) store = new D1Store(env.DB);
  else if (env.ALLOW_MEMORY_STORE === '1') {
    store = memoryFallback || (memoryFallback = new MemoryStore());
  }
  return { store, provider: buildProvider(env), config: resolveConfig(env) };
}

export default {
  async fetch(request, env) {
    const handler = createHandler(createDeps(env));
    return handler(request);
  },
};
