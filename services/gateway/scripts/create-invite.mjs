#!/usr/bin/env node
// Founder CLI: mint a one-time enrollment invite. Prints the invite ONCE
// (only its SHA-256 hash is stored) plus the D1 insert statement. Zero
// dependencies; no network access.

import { createHash, randomBytes, randomUUID } from 'node:crypto';

const TTL_HOURS = Number(process.env.INVITE_TTL_HOURS || 24);
if (!Number.isFinite(TTL_HOURS) || TTL_HOURS <= 0 || TTL_HOURS > 24 * 30) {
  console.error('INVITE_TTL_HOURS must be between 1 and 720');
  process.exit(1);
}

const invite = randomBytes(32).toString('base64url');
const hash = createHash('sha256').update(invite).digest('hex');
const expiresAt = Date.now() + TTL_HOURS * 3600 * 1000;
const id = randomUUID();

console.log('Aushadhi enrollment invite (shown once — do not store in git or chat):');
console.log(`  invite      ${invite}`);
console.log(`  invite id   ${id}`);
console.log(`  expires_at  ${new Date(expiresAt).toISOString()} (epoch ms ${expiresAt})`);
console.log('');
console.log('D1 statement (local: --local, staging/production: --remote):');
console.log(`  npx wrangler d1 execute aushadhi-gateway --remote --command "INSERT INTO invites(hash, expires_at, used) VALUES ('${hash}', ${expiresAt}, 0)"`);
console.log('');
console.log(`hash (safe to keep for audit): ${hash}`);
