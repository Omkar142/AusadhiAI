// Aushadhi gateway storage. Production uses Cloudflare D1; tests use
// MemoryStore with identical semantics. Only opaque ids, token/invite
// digests, counters, short-lived lease rows and a metadata-only request
// ledger are stored — never prompts, media, proposals or other health data.

export const LEDGER_TTL_MS = 24 * 3600 * 1000;
export const LEASE_TTL_MS = 60 * 1000;
export const MAX_INFLIGHT_KEY = 'inflight:global';

/**
 * @typedef {Object} Reservation
 * @property {string} ledgerKey          ledger + token digest + request id (+ attempt)
 * @property {string} deviceId
 * @property {number} units              estimated maximum cost units for this attempt
 * @property {number} now
 * @property {string} deviceReqKey @property {number} deviceReqLimit
 * @property {string} globalReqKey @property {number} globalReqLimit
 * @property {string} deviceUnitsKey @property {number} deviceUnitsLimit
 * @property {string} globalUnitsKey @property {number} globalUnitsLimit
 * @property {string} leaseKey @property {number} leaseExpiresAt
 * @property {number} globalInflightLimit
 */

export class MemoryStore {
  constructor() {
    this.invites = new Map(); // hash -> {expiresAt, used}
    this.tokens = new Map(); // hash -> {deviceId, expiresAt, revoked}
    this.counters = new Map(); // key -> n
    this.leases = new Map(); // key -> expiresAt
    this.ledger = new Map(); // key -> {deviceId, status, units, expiresAt}
    this._chain = Promise.resolve();
  }

  /** Serialize state transitions to model D1's single-writer atomicity. */
  _serialized(fn) {
    const run = this._chain.then(fn, fn);
    this._chain = run.catch(() => {});
    return run;
  }

  async createInvite(hash, expiresAt) {
    await this._serialized(async () => {
      this.invites.set(hash, { expiresAt, used: false });
    });
  }

  async consumeInvite(hash, now) {
    return this._serialized(async () => {
      const inv = this.invites.get(hash);
      if (!inv || inv.used || inv.expiresAt <= now) return false;
      inv.used = true;
      return true;
    });
  }

  async createToken(hash, deviceId, expiresAt) {
    await this._serialized(async () => {
      this.tokens.set(hash, { deviceId, expiresAt, revoked: false });
    });
  }

  async getToken(hash) {
    const t = this.tokens.get(hash);
    return t ? { ...t } : null;
  }

  async revokeToken(hash) {
    await this._serialized(async () => {
      const t = this.tokens.get(hash);
      if (t) t.revoked = true;
    });
  }

  /** Fixed-window abuse counter (bucket keys carry the window). */
  async hit(key, limit) {
    return this._serialized(async () => {
      const n = this.counters.get(key) || 0;
      if (n >= limit) return false;
      this.counters.set(key, n + 1);
      return true;
    });
  }

  async _activeLeases(now) {
    let count = 0;
    for (const [k, exp] of this.leases) {
      if (exp <= now) this.leases.delete(k);
      else count++;
    }
    return count;
  }

  /** @param {Reservation} r @returns {Promise<{ok:boolean, reason?:string}>} */
  async reserve(r) {
    return this._serialized(async () => {
      const now = r.now;
      for (const [k, row] of this.ledger) if (row.expiresAt <= now) this.ledger.delete(k);

      const existing = this.ledger.get(r.ledgerKey);
      if (existing) {
        return { ok: false, reason: 'duplicate', priorStatus: existing.status };
      }
      const activeLeases = await this._activeLeases(now);
      if (this.leases.has(r.leaseKey) || activeLeases >= r.globalInflightLimit) {
        return { ok: false, reason: 'inflight' };
      }
      const get = (k) => this.counters.get(k) || 0;
      if (get(r.deviceReqKey) + 1 > r.deviceReqLimit) return { ok: false, reason: 'device_daily' };
      if (get(r.globalReqKey) + 1 > r.globalReqLimit) return { ok: false, reason: 'global_daily' };
      if (get(r.deviceUnitsKey) + r.units > r.deviceUnitsLimit) return { ok: false, reason: 'device_units' };
      if (get(r.globalUnitsKey) + r.units > r.globalUnitsLimit) return { ok: false, reason: 'global_units' };

      this.leases.set(r.leaseKey, r.leaseExpiresAt);
      this.counters.set(r.deviceReqKey, get(r.deviceReqKey) + 1);
      this.counters.set(r.globalReqKey, get(r.globalReqKey) + 1);
      this.counters.set(r.deviceUnitsKey, get(r.deviceUnitsKey) + r.units);
      this.counters.set(r.globalUnitsKey, get(r.globalUnitsKey) + r.units);
      this.ledger.set(r.ledgerKey, {
        deviceId: r.deviceId, status: 'inflight', units: r.units,
        expiresAt: now + LEDGER_TTL_MS,
      });
      return { ok: true };
    });
  }

  /**
   * Charges a retry attempt: new ledger entry + unit counters only. Request
   * counters and the in-flight lease belong to the original reservation.
   * @param {Reservation} r
   */
  async reserveAttempt(r) {
    return this._serialized(async () => {
      const now = r.now;
      for (const [k, row] of this.ledger) if (row.expiresAt <= now) this.ledger.delete(k);
      if (this.ledger.has(r.ledgerKey)) return { ok: false, reason: 'duplicate' };
      const get = (k) => this.counters.get(k) || 0;
      if (get(r.deviceUnitsKey) + r.units > r.deviceUnitsLimit) return { ok: false, reason: 'device_units' };
      if (get(r.globalUnitsKey) + r.units > r.globalUnitsLimit) return { ok: false, reason: 'global_units' };
      this.counters.set(r.deviceUnitsKey, get(r.deviceUnitsKey) + r.units);
      this.counters.set(r.globalUnitsKey, get(r.globalUnitsKey) + r.units);
      this.ledger.set(r.ledgerKey, {
        deviceId: r.deviceId, status: 'inflight', units: r.units,
        expiresAt: now + LEDGER_TTL_MS,
      });
      return { ok: true };
    });
  }

  async releaseLease(leaseKey) {
    await this._serialized(async () => {
      this.leases.delete(leaseKey);
    });
  }

  /** Metadata-only status update; never stores a response. */
  async finalizeLedger(ledgerKey, status) {
    await this._serialized(async () => {
      const row = this.ledger.get(ledgerKey);
      if (row) row.status = status;
    });
  }
}

/**
 * D1 adapter. Every multi-row transition runs in one `db.batch()` which D1
 * executes as a single transaction (auto-rollback on any statement error).
 * Limit breaches are turned into a deliberate CHECK(n >= 0) violation
 * (CASE ... THEN -1) so an over-limit reservation aborts the whole batch.
 */
export class D1Store {
  constructor(db) {
    this.db = db;
  }

  async createInvite(hash, expiresAt) {
    await this.db
      .prepare('INSERT OR REPLACE INTO invites(hash, expires_at, used) VALUES (?, ?, 0)')
      .bind(hash, expiresAt).run();
  }

  async consumeInvite(hash, now) {
    const res = await this.db
      .prepare('UPDATE invites SET used = 1 WHERE hash = ? AND used = 0 AND expires_at > ?')
      .bind(hash, now).run();
    return (res.meta?.changes || 0) > 0;
  }

  async createToken(hash, deviceId, expiresAt) {
    await this.db
      .prepare('INSERT OR REPLACE INTO tokens(hash, device_id, expires_at, revoked) VALUES (?, ?, ?, 0)')
      .bind(hash, deviceId, expiresAt).run();
  }

  async getToken(hash) {
    const row = await this.db
      .prepare('SELECT device_id, expires_at, revoked FROM tokens WHERE hash = ?')
      .bind(hash).first();
    return row ? { deviceId: row.device_id, expiresAt: row.expires_at, revoked: !!row.revoked } : null;
  }

  async revokeToken(hash) {
    await this.db.prepare('UPDATE tokens SET revoked = 1 WHERE hash = ?').bind(hash).run();
  }

  async hit(key, limit) {
    const res = await this.db
      .prepare('UPDATE counters SET n = n + 1 WHERE key = ? AND n < ? RETURNING n')
      .bind(key, limit).run();
    if ((res.meta?.changes || 0) > 0) return true;
    const ins = await this.db
      .prepare('INSERT INTO counters(key, n) VALUES (?, 1) ON CONFLICT(key) DO NOTHING')
      .bind(key).run();
    return (ins.meta?.changes || 0) > 0 && limit >= 1;
  }

  async _diagnose(r, now) {
    try {
      const led = await this.db.prepare('SELECT status FROM ledger WHERE key = ?')
        .bind(r.ledgerKey).first();
      if (led) return { ok: false, reason: 'duplicate', priorStatus: led.status };
      const lease = await this.db.prepare('SELECT 1 AS x FROM leases WHERE key = ?')
        .bind(r.leaseKey).first();
      if (lease) return { ok: false, reason: 'inflight' };
      const row = async (k) => {
        const x = await this.db.prepare('SELECT n FROM counters WHERE key = ?').bind(k).first();
        return x ? x.n : 0;
      };
      if ((await row(r.deviceReqKey)) + 1 > r.deviceReqLimit) return { ok: false, reason: 'device_daily' };
      if ((await row(r.globalReqKey)) + 1 > r.globalReqLimit) return { ok: false, reason: 'global_daily' };
      if ((await row(r.deviceUnitsKey)) + r.units > r.deviceUnitsLimit) return { ok: false, reason: 'device_units' };
      if ((await row(r.globalUnitsKey)) + r.units > r.globalUnitsLimit) return { ok: false, reason: 'global_units' };
    } catch { /* fall through */ }
    return { ok: false, reason: 'quota_exceeded' };
  }

  /** @param {Reservation} r */
  async reserve(r) {
    const now = r.now;
    const expiry = now + LEDGER_TTL_MS;
    const stmt = (sql, ...args) => this.db.prepare(sql).bind(...args);
    const inc = (key, delta, limit) => [
      stmt('INSERT INTO counters(key, n) VALUES (?, 0) ON CONFLICT(key) DO NOTHING', key),
      stmt('UPDATE counters SET n = CASE WHEN n + ? > ? THEN -1 ELSE n + ? END WHERE key = ?',
        delta, limit, delta, key),
    ];
    const batch = [
      stmt('DELETE FROM ledger WHERE expires_at <= ?', now),
      stmt('DELETE FROM leases WHERE expires_at <= ?', now),
      stmt('INSERT INTO counters(key, n) VALUES (?, 0) ON CONFLICT(key) DO NOTHING', MAX_INFLIGHT_KEY),
      stmt('UPDATE counters SET n = (SELECT COUNT(*) FROM leases) WHERE key = ?', MAX_INFLIGHT_KEY),
      stmt('UPDATE counters SET n = CASE WHEN n >= ? THEN -1 ELSE n + 1 END WHERE key = ?',
        r.globalInflightLimit, MAX_INFLIGHT_KEY),
      stmt('INSERT INTO leases(key, expires_at) VALUES (?, ?)', r.leaseKey, r.leaseExpiresAt),
      ...inc(r.deviceReqKey, 1, r.deviceReqLimit),
      ...inc(r.globalReqKey, 1, r.globalReqLimit),
      ...inc(r.deviceUnitsKey, r.units, r.deviceUnitsLimit),
      ...inc(r.globalUnitsKey, r.units, r.globalUnitsLimit),
      stmt('INSERT INTO ledger(key, device_id, status, units, expires_at) VALUES (?, ?, ?, ?, ?)',
        r.ledgerKey, r.deviceId, 'inflight', r.units, expiry),
    ];
    try {
      await this.db.batch(batch);
      return { ok: true };
    } catch {
      return this._diagnose(r, now);
    }
  }

  /** @param {Reservation} r */
  async reserveAttempt(r) {
    const now = r.now;
    const expiry = now + LEDGER_TTL_MS;
    const stmt = (sql, ...args) => this.db.prepare(sql).bind(...args);
    const inc = (key, delta, limit) => [
      stmt('INSERT INTO counters(key, n) VALUES (?, 0) ON CONFLICT(key) DO NOTHING', key),
      stmt('UPDATE counters SET n = CASE WHEN n + ? > ? THEN -1 ELSE n + ? END WHERE key = ?',
        delta, limit, delta, key),
    ];
    const batch = [
      stmt('DELETE FROM ledger WHERE expires_at <= ?', now),
      ...inc(r.deviceUnitsKey, r.units, r.deviceUnitsLimit),
      ...inc(r.globalUnitsKey, r.units, r.globalUnitsLimit),
      stmt('INSERT INTO ledger(key, device_id, status, units, expires_at) VALUES (?, ?, ?, ?, ?)',
        r.ledgerKey, r.deviceId, 'inflight', r.units, expiry),
    ];
    try {
      await this.db.batch(batch);
      return { ok: true };
    } catch {
      try {
        const led = await this.db.prepare('SELECT 1 AS x FROM ledger WHERE key = ?')
          .bind(r.ledgerKey).first();
        if (led) return { ok: false, reason: 'duplicate' };
        const row = async (k) => {
          const x = await this.db.prepare('SELECT n FROM counters WHERE key = ?').bind(k).first();
          return x ? x.n : 0;
        };
        if ((await row(r.deviceUnitsKey)) + r.units > r.deviceUnitsLimit) {
          return { ok: false, reason: 'device_units' };
        }
        if ((await row(r.globalUnitsKey)) + r.units > r.globalUnitsLimit) {
          return { ok: false, reason: 'global_units' };
        }
      } catch { /* fall through */ }
      return { ok: false, reason: 'quota_exceeded' };
    }
  }

  async releaseLease(leaseKey) {
    try {
      await this.db.batch([
        this.db.prepare('DELETE FROM leases WHERE key = ?').bind(leaseKey),
        this.db.prepare('UPDATE counters SET n = (SELECT COUNT(*) FROM leases) WHERE key = ?')
          .bind(MAX_INFLIGHT_KEY),
      ]);
    } catch { /* lease expiry reaps it eventually */ }
  }

  async finalizeLedger(ledgerKey, status) {
    try {
      await this.db.prepare('UPDATE ledger SET status = ? WHERE key = ?')
        .bind(status, ledgerKey).run();
    } catch { /* metadata only */ }
  }
}
