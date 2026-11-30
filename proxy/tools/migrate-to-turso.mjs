// Migrasi state Cloudflare (D1 + KV) ke Turso — tanpa token hardcoded.
//
// Pakai:
//   TURSO_URL='libsql://...' TURSO_AUTH_TOKEN='...' node tools/migrate-to-turso.mjs
//   TURSO_URL='...' TURSO_AUTH_TOKEN='...' node tools/migrate-to-turso.mjs --check
//
// Jalankan dari folder proxy/ (atau sesuaikan PROXY_DIR).
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';

const PROXY_DIR = process.env.PROXY_DIR ||
  path.resolve(new URL('..', import.meta.url).pathname.replace(/^\/([A-Z]:)/, '$1'));
const NPX = process.platform === 'win32' ? 'npx.cmd' : 'npx';
const RAW_URL = String(process.env.TURSO_URL || '').trim();
const TOKEN = String(process.env.TURSO_AUTH_TOKEN || '').trim();
const CHECK_ONLY = process.argv.includes('--check');

if (!RAW_URL || !TOKEN) {
  console.error('Set TURSO_URL dan TURSO_AUTH_TOKEN dulu.');
  process.exit(1);
}

const endpoint = (RAW_URL.startsWith('libsql://')
  ? 'https://' + RAW_URL.slice('libsql://'.length)
  : RAW_URL).replace(/\/$/, '') + '/v2/pipeline';

function wrangler(args, maxBuffer = 20 * 1024 * 1024) {
  return execFileSync(NPX, ['wrangler', ...args], {
    cwd: PROXY_DIR,
    encoding: 'utf8',
    maxBuffer,
    stdio: ['ignore', 'pipe', 'pipe'],
  }).replace(/^\uFEFF/, '');
}

function sqlArg(value) {
  if (value === null || value === undefined) return { type: 'null' };
  if (typeof value === 'number') {
    return Number.isInteger(value)
      ? { type: 'integer', value: String(value) }
      : { type: 'float', value: String(value) };
  }
  return { type: 'text', value: String(value) };
}

async function pipeline(statements) {
  const requests = statements.map((stmt) => ({ type: 'execute', stmt }));
  requests.push({ type: 'close' });
  const res = await fetch(endpoint, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${TOKEN}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ requests }),
    signal: AbortSignal.timeout(60000),
  });
  const raw = await res.text();
  if (!res.ok) throw new Error(`Turso HTTP ${res.status}: ${raw.slice(0, 300)}`);
  const data = JSON.parse(raw);
  const errors = (data.results || []).filter((r) => r.type === 'error');
  if (errors.length) throw new Error(JSON.stringify(errors[0]).slice(0, 400));
  return data.results || [];
}

if (CHECK_ONLY) {
  const results = await pipeline([{ sql:
    "SELECT 'accounts' AS kind, COUNT(*) AS n FROM kv_store WHERE key LIKE 'account:%' " +
    "UNION ALL SELECT 'sessions', COUNT(*) FROM kv_store WHERE key LIKE 'session:%' " +
    "UNION ALL SELECT 'sessions_future', COUNT(*) FROM kv_store " +
    "WHERE key LIKE 'session:%' AND expiresAt > ? " +
    "UNION ALL SELECT 'total', COUNT(*) FROM kv_store",
    args: [sqlArg(Date.now())],
  }]);
  const plain = (v) => v && v.value != null ? v.value : '?';
  for (const r of results[0].response.result.rows) {
    console.log(`${plain(r[0])}=${plain(r[1])}`);
  }
  process.exit(0);
}

await pipeline([{ sql: fs.readFileSync(
  path.join(PROXY_DIR, 'd1-schema.sql'), 'utf8') }]);

const d1Raw = wrangler([
  'd1', 'execute', 'pb-store', '--config', 'wrangler.toml',
  '--remote', '--command', 'SELECT key, value, expiresAt FROM kv_store',
  '--json',
]);
const d1 = JSON.parse(d1Raw)[0].results || [];
const entries = d1.map((r) => ({
  key: String(r.key),
  value: String(r.value),
  expiresAt: r.expiresAt == null ? null : Number(r.expiresAt),
}));
const have = new Set(entries.map((e) => e.key));

const kvRaw = wrangler([
  'kv', 'key', 'list', '--binding', 'PB_KV', '--config', 'wrangler.toml',
]);
const keys = JSON.parse(kvRaw).map((k) => String(k.name));
for (const key of keys) {
  if (have.has(key)) continue;
  const value = wrangler([
    'kv', 'key', 'get', key, '--binding', 'PB_KV',
    '--config', 'wrangler.toml',
  ]);
  entries.push({ key, value, expiresAt: null });
  have.add(key);
}

const UPSERT =
  'INSERT INTO kv_store (key, value, expiresAt) VALUES (?, ?, ?) ' +
  'ON CONFLICT(key) DO UPDATE SET value = excluded.value, ' +
  'expiresAt = excluded.expiresAt';
for (let i = 0; i < entries.length; i += 20) {
  const batch = entries.slice(i, i + 20).map((e) => ({
    sql: UPSERT,
    args: [sqlArg(e.key), sqlArg(e.value), sqlArg(e.expiresAt)],
  }));
  await pipeline(batch);
}
console.log(`migrated=${entries.length}`);
console.log('keys=' + entries.map((e) => e.key).join(', '));
