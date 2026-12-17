-- Aushadhi gateway D1 schema. Metadata only: no prompts, media, proposals,
-- health content or raw credentials are ever stored in these tables.
-- Apply with: npx wrangler d1 migrations apply aushadhi-gateway --remote

CREATE TABLE IF NOT EXISTS invites (
  hash TEXT PRIMARY KEY,
  expires_at INTEGER NOT NULL,
  used INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS tokens (
  hash TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  revoked INTEGER NOT NULL DEFAULT 0
);

-- Fixed-window counters and the global in-flight counter. The CHECK makes
-- an over-limit increment (CASE ... THEN -1) abort the whole batch.
CREATE TABLE IF NOT EXISTS counters (
  key TEXT PRIMARY KEY,
  n INTEGER NOT NULL CHECK (n >= 0)
);

-- Short-lived in-flight leases keyed by token digest.
CREATE TABLE IF NOT EXISTS leases (
  key TEXT PRIMARY KEY,
  expires_at INTEGER NOT NULL
);

-- Metadata-only request ledger (opaque digests, status, estimated units).
CREATE TABLE IF NOT EXISTS ledger (
  key TEXT PRIMARY KEY,
  device_id TEXT NOT NULL,
  status TEXT NOT NULL,
  units INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_ledger_expires ON ledger(expires_at);
CREATE INDEX IF NOT EXISTS idx_leases_expires ON leases(expires_at);
CREATE INDEX IF NOT EXISTS idx_invites_expires ON invites(expires_at);
CREATE INDEX IF NOT EXISTS idx_tokens_expires ON tokens(expires_at);
