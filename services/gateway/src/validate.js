// Request/media validation for the Aushadhi gateway. All checks are
// deliberately bounded and allocation-light: reject before any inference.

export const MAX_BODY_BYTES = 10 * 1024 * 1024;
export const MAX_TEXT_CHARS = 8000;
export const MAX_IMAGE_BYTES = 2 * 1024 * 1024;
export const MAX_AUDIO_BYTES = 4 * 1024 * 1024;
export const MAX_IMAGES = 2;
export const MAX_AUDIO = 1;
export const MAX_MEDIA = 3;
export const MAX_AUDIO_SECONDS = 60;
export const MAX_IMAGE_PIXELS = 25_000_000;
export const MAX_IMAGE_DIM = 12_000;
export const MAX_CONTEXT_ITEMS = 20;
export const MAX_CONTEXT_CHARS = 600;
export const MAX_REQUEST_ID_CHARS = 128;

export const INTENTS = new Set([
  'capture', 'clarify', 'recall', 'intake_report', 'other', 'urgent_escalation',
]);
export const FLAGS = new Set([
  'uncertain_audio', 'uncertain_image', 'conflict', 'missing_critical',
  'unsupported_regimen', 'unsupported_language', 'suspected_injection',
  'urgent', 'medical_advice_request',
]);
export const FIELDS = new Set([
  'medicine_label', 'printed_strength', 'dose_quantity', 'dose_unit', 'route',
  'frequency', 'weekdays', 'interval_days', 'meal_relation', 'meal',
  'duration_reported', 'start_date', 'end_date', 'ongoing_explicit',
  'alert_preference', 'recurrence_kind', 'administrations',
]);
// Mirrors specs/contracts/proposal.schema.json provenance.field pattern:
// top-level fields or `administrations.<slot_ref>.<slot field>`.
const FIELD_RE = /^(?:medicine_label|printed_strength|dose_quantity|dose_unit|route|frequency|weekdays|interval_days|meal_relation|meal|duration_reported|start_date|end_date|ongoing_explicit|alert_preference|recurrence_kind|administrations|administrations\.[A-Za-z0-9_-]{1,64}\.(?:dose_quantity|dose_unit|route|reported_timing|meal_relation|meal|alert_local_time))$/;
const RECURRENCE = new Set([
  'daily', 'weekdays', 'every_n_days', 'once', 'unsupported', 'unknown',
]);
const ROUTES = new Set([
  'oral', 'inhalation', 'injection', 'nasal', 'topical', 'ophthalmic',
  'otic', 'rectal', 'vaginal', 'sublingual', 'unknown', null,
]);
const MEAL_REL = new Set([
  'before', 'after', 'with', 'none', 'unknown', null,
]);
const IDENTITY = new Set(['readable_label', 'patient_reported', 'unknown', 'conflicting']);
const TIME_RE = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** Decoded byte length of a base64 string, without decoding it. */
export function decodedSize(b64) {
  if (!/^[A-Za-z0-9+/]*={0,2}$/.test(b64) || b64.length % 4 !== 0) return -1;
  const padding = b64.endsWith('==') ? 2 : b64.endsWith('=') ? 1 : 0;
  return Math.floor((b64.length * 3) / 4) - padding;
}

/** Prefix of a base64 string trimmed to a whole number of quad chars. */
function b64prefix(b64, chars) {
  const n = Math.min(b64.length, chars);
  return b64.slice(0, n - (n % 4));
}

function bytes(b64, start, end) {
  // Decode only the prefix needed for sniffing headers.
  const bin = atob(b64prefix(b64, Math.ceil((end * 4) / 3) + 8));
  if (bin.length <= start) return new Uint8Array(0);
  const stop = Math.min(end, bin.length);
  const out = new Uint8Array(stop - start);
  for (let i = 0; i < out.length; i++) out[i] = bin.charCodeAt(start + i);
  return out;
}

const u16be = (b, i) => (b[i] << 8) | b[i + 1];
const u16le = (b, i) => b[i] | (b[i + 1] << 8);
const u32be = (b, i) => ((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]) >>> 0;
const u32le = (b, i) => (b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24)) >>> 0;
const ascii = (b, i, n) => String.fromCharCode(...b.slice(i, i + n));

function jpegDims(b64) {
  const total = decodedSize(b64);
  const bin = atob(b64);
  const at = (i) => bin.charCodeAt(i);
  if (at(0) !== 0xff || at(1) !== 0xd8 || at(2) !== 0xff) return { ok: false };
  let i = 2;
  while (i + 9 < bin.length && i < 65536) {
    if (at(i) !== 0xff) { i++; continue; }
    const marker = at(i + 1);
    if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) { i += 2; continue; }
    const len = (at(i + 2) << 8) | at(i + 3);
    if (len < 2) break;
    const isSof = marker >= 0xc0 && marker <= 0xcf &&
      marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc;
    if (isSof) {
      const h = (at(i + 5) << 8) | at(i + 6);
      const w = (at(i + 7) << 8) | at(i + 8);
      return { ok: true, width: w, height: h, total };
    }
    i += 2 + len;
  }
  return { ok: true, width: null, height: null, total };
}

function pngDims(b64) {
  const b = bytes(b64, 0, 64);
  const sig = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  for (let i = 0; i < 8; i++) if (b[i] !== sig[i]) return { ok: false };
  if (ascii(b, 12, 4) !== 'IHDR') return { ok: true, width: null, height: null };
  return { ok: true, width: u32be(b, 16), height: u32be(b, 20), total: decodedSize(b64) };
}

function webpDims(b64) {
  const b = bytes(b64, 0, 64);
  if (ascii(b, 0, 4) !== 'RIFF' || ascii(b, 8, 4) !== 'WEBP') return { ok: false };
  const chunk = ascii(b, 12, 4);
  if (chunk === 'VP8X') {
    const w = 1 + (b[24] | (b[25] << 8) | (b[26] << 16));
    const h = 1 + (b[27] | (b[28] << 8) | (b[29] << 16));
    return { ok: true, width: w, height: h, total: decodedSize(b64) };
  }
  if (chunk === 'VP8 ') {
    if (b[23] !== 0x9d || b[24] !== 0x01 || b[25] !== 0x2a) return { ok: true, width: null, height: null };
    return {
      ok: true, width: u16le(b, 26) & 0x3fff, height: u16le(b, 28) & 0x3fff,
      total: decodedSize(b64),
    };
  }
  if (chunk === 'VP8L') {
    if (b[20] !== 0x2f) return { ok: true, width: null, height: null };
    const bits = b[21] | (b[22] << 8) | (b[23] << 16) | (b[24] << 24);
    return {
      ok: true, width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1,
      total: decodedSize(b64),
    };
  }
  return { ok: true, width: null, height: null };
}

function mp4Duration(b64) {
  // Find the top-level `moov/mvhd` box without decoding the whole payload.
  const bin = atob(b64prefix(b64, 700 * 1024));
  const idx = bin.indexOf('mvhd');
  if (idx < 0) return null;
  const ver = bin.charCodeAt(idx + 4);
  const at = (i) => bin.charCodeAt(i);
  if (ver === 0 && idx + 24 < bin.length) {
    const timescale = (at(idx + 16) << 24) | (at(idx + 17) << 16) | (at(idx + 18) << 8) | at(idx + 19);
    const duration = ((at(idx + 20) << 24) | (at(idx + 21) << 16) | (at(idx + 22) << 8) | at(idx + 23)) >>> 0;
    return timescale > 0 ? duration / timescale : null;
  }
  if (ver === 1 && idx + 36 < bin.length) {
    const ts = (at(idx + 28) << 24) | (at(idx + 29) << 16) | (at(idx + 30) << 8) | at(idx + 31);
    let dur = 0;
    for (let i = 0; i < 8; i++) dur = dur * 256 + at(idx + 32 + i);
    return ts > 0 ? dur / ts : null;
  }
  return null;
}

function wavDuration(b64) {
  const b = bytes(b64, 0, 64);
  if (ascii(b, 0, 4) !== 'RIFF' || ascii(b, 8, 4) !== 'WAVE') return { ok: false };
  // Walk chunks with random access into the base64-decoded prefix window only.
  const bin = atob(b64prefix(b64, 128 * 1024));
  const at = (i) => bin.charCodeAt(i);
  const u16 = (j) => at(j) | (at(j + 1) << 8);
  const u32 = (j) => (at(j) | (at(j + 1) << 8) | (at(j + 2) << 16) | (at(j + 3) << 24)) >>> 0;
  let i = 12, byteRate = 0, dataLen = 0;
  let sampleRate = 0, channels = 0, bitsPerSample = 0;
  while (i + 8 <= bin.length) {
    const id = bin.slice(i, i + 4);
    const len = at(i + 4) | (at(i + 5) << 8) | (at(i + 6) << 16) | (at(i + 7) << 24);
    if (id === 'fmt ' && i + 24 <= bin.length) {
      sampleRate = u32(i + 12);
      channels = u16(i + 10);
      byteRate = u32(i + 16);
      bitsPerSample = u16(i + 22);
    }
    if (id === 'data') { dataLen = len; break; }
    i += 8 + len + (len % 2);
  }
  // Some encoders leave byteRate=0. Fall back to the canonical PCM
  // rate so duration stays measurable without a client declaration.
  if (!(byteRate > 0) && sampleRate > 0 && channels > 0 && bitsPerSample > 0) {
    byteRate = (sampleRate * channels * bitsPerSample) / 8;
  }
  if (byteRate > 0) return { ok: true, seconds: dataLen / byteRate };
  return { ok: true, seconds: null };
}

/**
 * Inspects magic bytes for the declared MIME. Returns
 * {ok, seconds?, width?, height?, total?} — `ok:false` means mismatch.
 */
export function sniffMedia(mime, b64) {
  const b = bytes(b64, 0, 16);
  switch (mime) {
    case 'image/jpeg': {
      const r = jpegDims(b64);
      return r;
    }
    case 'image/png':
      return pngDims(b64);
    case 'image/webp':
      return webpDims(b64);
    case 'audio/mp4':
    case 'audio/m4a':
    case 'audio/x-m4a': {
      if (ascii(b, 4, 4) !== 'ftyp') return { ok: false };
      return { ok: true, seconds: mp4Duration(b64) };
    }
    case 'audio/mpeg': {
      const isId3 = ascii(b, 0, 3) === 'ID3';
      const isFrame = b[0] === 0xff && (b[1] & 0xe0) === 0xe0;
      return { ok: isId3 || isFrame };
    }
    case 'audio/ogg':
      return { ok: ascii(b, 0, 4) === 'OggS' };
    case 'audio/wav':
      return wavDuration(b64);
    case 'audio/flac':
      return { ok: ascii(b, 0, 4) === 'fLaC' };
    case 'audio/aac':
      return { ok: b[0] === 0xff && (b[1] & 0xf6) === 0xf0 };
    default:
      return { ok: false };
  }
}

const BODY_KEYS = new Set([
  'schema_version', 'request_id', 'draft_revision', 'evidence_snapshot_id',
  'locale_hint', 'mode', 'text', 'media', 'context', 'consent_version',
]);
const MEDIA_KEYS = new Set(['evidence_id', 'mime', 'base64', 'duration_seconds']);
const CONTEXT_KEYS = new Set(['local_record_ref', 'relevant_fields']);

function hasOnlyKeys(obj, allowed) {
  for (const k of Object.keys(obj)) if (!allowed.has(k)) return false;
  return true;
}

/**
 * Validates the analyze body shape and all client-side caps.
 * Returns {error, status} or the normalized fields.
 */
export function validateAnalyzeBody(body, { allowedConsent, serverMode }) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return { error: 'invalid', status: 422 };
  if (!hasOnlyKeys(body, BODY_KEYS)) return { error: 'invalid', status: 422 };
  if (body.schema_version !== '1.1') return { error: 'invalid', status: 422 };
  if (serverMode !== 'synthetic' && serverMode !== 'approved_real') {
    return { error: 'ai_unavailable', status: 503, detail: 'mode_invalid' };
  }
  if (body.mode !== 'synthetic' && body.mode !== 'approved_real') return { error: 'invalid', status: 422 };
  if (serverMode === 'synthetic' && body.mode !== 'synthetic') return { error: 'invalid', status: 422 };
  if (typeof body.consent_version !== 'string' || !allowedConsent.has(body.consent_version)) {
    return { error: 'invalid', status: 422 };
  }
  if (typeof body.request_id !== 'string' ||
      body.request_id.length < 8 || body.request_id.length > MAX_REQUEST_ID_CHARS) {
    return { error: 'invalid', status: 422 };
  }
  const revision = body.draft_revision;
  if (!Number.isInteger(revision) || revision < 0 || revision > 1_000_000) {
    return { error: 'invalid', status: 422 };
  }
  if (typeof body.evidence_snapshot_id !== 'string' || body.evidence_snapshot_id.length > 128) {
    return { error: 'invalid', status: 422 };
  }
  const text = typeof body.text === 'string' ? body.text : '';
  if (text.length > MAX_TEXT_CHARS) return { error: 'too_large', status: 413 };
  const localeHint = typeof body.locale_hint === 'string' && body.locale_hint.length <= 16
    ? body.locale_hint : 'en';

  const mediaIn = body.media === undefined ? [] : body.media;
  if (!Array.isArray(mediaIn) || mediaIn.length > MAX_MEDIA) return { error: 'too_large', status: 413 };
  if (text.trim().length === 0 && mediaIn.length === 0) return { error: 'invalid', status: 422 };
  const seenIds = new Set();
  let images = 0, audios = 0;
  const media = [];
  for (const m of mediaIn) {
    if (!m || typeof m !== 'object' || !hasOnlyKeys(m, MEDIA_KEYS)) {
      return { error: 'invalid', status: 422 };
    }
    if (typeof m.evidence_id !== 'string' || m.evidence_id.length < 1 || m.evidence_id.length > 128) {
      return { error: 'invalid', status: 422 };
    }
    if (seenIds.has(m.evidence_id)) return { error: 'invalid', status: 422 };
    seenIds.add(m.evidence_id);
    if (typeof m.mime !== 'string' || typeof m.base64 !== 'string') return { error: 'invalid', status: 422 };
    const size = decodedSize(m.base64);
    if (size < 0) return { error: 'invalid', status: 422 };
    const isImage = m.mime === 'image/jpeg' || m.mime === 'image/png' || m.mime === 'image/webp';
    const isAudio = ['audio/mp4', 'audio/m4a', 'audio/x-m4a', 'audio/mpeg', 'audio/ogg',
      'audio/wav', 'audio/flac', 'audio/aac'].includes(m.mime);
    if (!isImage && !isAudio) return { error: 'invalid', status: 422 };
    if (isImage) {
      images++;
      if (size > MAX_IMAGE_BYTES) return { error: 'too_large', status: 413 };
    } else {
      audios++;
      if (size > MAX_AUDIO_BYTES) return { error: 'too_large', status: 413 };
      if (m.duration_seconds !== undefined &&
          (typeof m.duration_seconds !== 'number' || !(m.duration_seconds >= 0))) {
        return { error: 'invalid', status: 422 };
      }
      if (typeof m.duration_seconds === 'number' && m.duration_seconds > MAX_AUDIO_SECONDS) {
        return { error: 'too_large', status: 413 };
      }
    }
    const sniff = sniffMedia(m.mime, m.base64);
    if (!sniff.ok) return { error: 'invalid', status: 422 };
    if (isImage && sniff.width != null && sniff.height != null) {
      if (sniff.width > MAX_IMAGE_DIM || sniff.height > MAX_IMAGE_DIM ||
          sniff.width * sniff.height > MAX_IMAGE_PIXELS) {
        return { error: 'too_large', status: 413 };
      }
    }
    let seconds = null;
    if (isAudio) {
      if (typeof sniff.seconds === 'number') {
        seconds = sniff.seconds;
        if (seconds > MAX_AUDIO_SECONDS) return { error: 'too_large', status: 413 };
      } else if (typeof m.duration_seconds !== 'number') {
        // Container we cannot measure: require the client-declared duration.
        return { error: 'invalid', status: 422 };
      } else {
        seconds = m.duration_seconds;
      }
    }
    const normalized = { evidence_id: m.evidence_id, mime: m.mime, base64: m.base64 };
    if (seconds != null) normalized.duration_seconds = seconds;
    media.push(normalized);
  }
  if (images > MAX_IMAGES || audios > MAX_AUDIO) return { error: 'too_large', status: 413 };

  const contextIn = body.context === undefined ? [] : body.context;
  if (!Array.isArray(contextIn) || contextIn.length > MAX_CONTEXT_ITEMS) {
    return { error: 'invalid', status: 422 };
  }
  const context = [];
  for (const c of contextIn) {
    if (!c || typeof c !== 'object' || !hasOnlyKeys(c, CONTEXT_KEYS) ||
        typeof c.local_record_ref !== 'string' || c.local_record_ref.length > 128) {
      return { error: 'invalid', status: 422 };
    }
    if (typeof c.relevant_fields === 'string' && c.relevant_fields.length > MAX_CONTEXT_CHARS) {
      return { error: 'invalid', status: 422 };
    }
    context.push({
      local_record_ref: c.local_record_ref,
      relevant_fields: typeof c.relevant_fields === 'string' ? c.relevant_fields : '',
    });
  }
  return {
    requestId: body.request_id,
    draftRevision: revision,
    snapshotId: body.evidence_snapshot_id,
    localeHint,
    text,
    media,
    context,
  };
}

/** Server-side shape gate mirroring the app's strict proposal validator. */
export function validateProposalShape(p, { draftRevision, snapshotId, evidenceIds }) {
  const e = [];
  if (!p || typeof p !== 'object' || Array.isArray(p)) return ['not_object'];
  if (p.schema_version !== '1.1') e.push('schema_version');
  if (!INTENTS.has(p.intent)) e.push('intent');
  if (p.draft_revision !== draftRevision) e.push('draft_revision');
  if (p.evidence_snapshot_id !== snapshotId) e.push('evidence_snapshot_id');
  if (p.detected_locale !== null && p.detected_locale !== undefined && typeof p.detected_locale !== 'string') {
    e.push('detected_locale');
  }
  if (typeof p.reply !== 'string') e.push('reply');
  if (!Array.isArray(p.clarifications)) e.push('clarifications');
  if (!Array.isArray(p.flags)) e.push('flags');
  else for (const f of p.flags) if (!FLAGS.has(f)) e.push('flag');
  if (!Array.isArray(p.drafts) || p.drafts.length > 10) {
    e.push('drafts');
    return e;
  }
  if (p.intent === 'urgent_escalation' && p.drafts.length > 0) e.push('urgent_drafts');
  for (const d of p.drafts) {
    if (!d || typeof d !== 'object' || !d.fields || typeof d.fields !== 'object') {
      e.push('draft');
      continue;
    }
    if (!IDENTITY.has(d.identity_status)) e.push('identity_status');
    if (!Array.isArray(d.provenance)) e.push('provenance');
    else {
      for (const pr of d.provenance) {
        if (!pr || typeof pr !== 'object' || typeof pr.field !== 'string' || !FIELD_RE.test(pr.field) ||
            typeof pr.evidence_id !== 'string' || !evidenceIds.has(pr.evidence_id) ||
            typeof pr.excerpt !== 'string') {
          e.push('provenance');
        }
      }
    }
    if (!Array.isArray(d.missing_fields)) e.push('missing_fields');
    if (!Array.isArray(d.conflicts)) e.push('conflicts');
    const f = d.fields;
    if (!RECURRENCE.has(f.recurrence_kind)) e.push('recurrence_kind');
    if (!ROUTES.has(f.route === undefined ? null : f.route)) e.push('route');
    if (!MEAL_REL.has(f.meal_relation === undefined ? null : f.meal_relation)) e.push('meal_relation');
    for (const k of ['start_date', 'end_date']) {
      if (f[k] != null && (typeof f[k] !== 'string' || !DATE_RE.test(f[k]))) e.push(k);
    }
    const admins = f.administrations;
    if (!Array.isArray(admins) || admins.length > 12) e.push('administrations');
    else {
      const slots = new Set();
      for (const a of admins) {
        if (!a || typeof a !== 'object') { e.push('slot'); continue; }
        if (typeof a.slot_ref !== 'string' || a.slot_ref.length > 32 || slots.has(a.slot_ref)) {
          e.push('slot');
        } else {
          slots.add(a.slot_ref);
        }
        if (!Array.isArray(a.evidence_ids) || a.evidence_ids.length === 0 ||
            !a.evidence_ids.every((id) => evidenceIds.has(id))) {
          e.push('slot_evidence');
        }
        if (a.alert_local_time != null &&
            (typeof a.alert_local_time !== 'string' || !TIME_RE.test(a.alert_local_time))) {
          e.push('alert_time');
        }
        if (!ROUTES.has(a.route === undefined ? null : a.route)) e.push('slot_route');
        if (!MEAL_REL.has(a.meal_relation === undefined ? null : a.meal_relation)) e.push('slot_meal');
      }
    }
  }
  return e;
}
