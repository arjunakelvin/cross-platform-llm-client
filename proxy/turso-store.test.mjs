// Adapter Turso (libSQL HTTP pipeline): state ditulis ke Turso, KV hanya fallback.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const { default: worker } = await import(
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64'));

const ORIGIN = 'http://localhost';
const ADMIN_KEY = 'test-admin';
const TURSO_URL = 'libsql://pbkv-test.aws-ap-southeast-1.turso.io';
const TURSO_AUTH_TOKEN = 'test-token';

function makeTurso() {
  const rows = new Map();
  const plain = (arg) => arg && arg.value != null ? String(arg.value) : null;
  const run = (stmt) => {
    const sql = String(stmt.sql);
    const args = stmt.args || [];
    if (/^INSERT INTO/i.test(sql)) {
      rows.set(plain(args[0]), {
        value: plain(args[1]),
        expiresAt: args[2] && args[2].type !== 'null'
          ? Number(plain(args[2])) : null,
      });
      return { cols: [], rows: [], affected_row_count: 1 };
    }
    if (/^DELETE/i.test(sql)) {
      rows.delete(plain(args[0]));
      return { cols: [], rows: [], affected_row_count: 1 };
    }
    if (/^SELECT value/i.test(sql)) {
      const row = rows.get(plain(args[0]));
      return {
        cols: [{ name: 'value' }, { name: 'expiresAt' }],
        rows: row ? [[
          { type: 'text', value: row.value },
          row.expiresAt == null ? { type: 'null' }
            : { type: 'integer', value: String(row.expiresAt) },
        ]] : [],
      };
    }
    if (/^SELECT key/i.test(sql)) {
      const prefix = String(plain(args[0]) || '').replace(/%$/, '');
      const now = Number(plain(args[1])) || 0;
      const keys = [...rows.entries()]
        .filter(([k, r]) => k.startsWith(prefix) &&
          (r.expiresAt == null || r.expiresAt > now))
        .sort((a, b) => a[0].localeCompare(b[0]))
        .map(([k]) => [{ type: 'text', value: k }]);
      return { cols: [{ name: 'key' }], rows: keys };
    }
    return { cols: [], rows: [], affected_row_count: 0 };
  };
  return { rows, run };
}

function makeEnv(turso) {
  const kvData = new Map();
  const env = {
    TURSO_URL,
    TURSO_AUTH_TOKEN,
    ADMIN_KEY,
    PB_KV: {
      async get(k) { return kvData.has(k) ? kvData.get(k) : null; },
      async put(k, v) { kvData.set(k, String(v)); },
      async delete(k) { kvData.delete(k); },
      async list() { return { keys: [], list_complete: true, cursor: '' }; },
    },
  };
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    if (String(url).includes('/v2/pipeline')) {
      const body = JSON.parse(init.body);
      const results = body.requests.map((r) => {
        if (r.type !== 'execute') return { type: 'ok', response: { type: 'close' } };
        return { type: 'ok', response: { type: 'execute', result: turso.run(r.stmt) } };
      });
      return new Response(JSON.stringify({ results }), { status: 200 });
    }
    return original(url, init);
  };
  return { env, kvData, original };
}

test('state ditulis ke Turso via pipeline, bukan KV', async () => {
  const turso = makeTurso();
  const { env, kvData, original } = makeEnv(turso);
  try {
    const post = await worker.fetch(new Request(
      `${ORIGIN}/api/device/visit`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Origin: ORIGIN },
        body: JSON.stringify({ deviceId: 'turso-test-device' }),
      }), env, { waitUntil() {} });
    assert.equal(post.status, 200);
    assert.ok(turso.rows.has('device_logs'), 'device_logs masuk ke Turso');
    assert.equal(kvData.has('device_logs'), false, 'KV tidak dipakai');

    const tel = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/telemetry`,
      { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
    assert.equal(tel.status, 200);
    assert.equal((await tel.json()).viewers, 1, 'baca dari Turso berhasil');
  } finally {
    globalThis.fetch = original;
  }
});

test('tanpa secret Turso, state jatuh ke KV', async () => {
  const turso = makeTurso();
  const { env, kvData, original } = makeEnv(turso);
  delete env.TURSO_URL;
  delete env.TURSO_AUTH_TOKEN;
  try {
    const post = await worker.fetch(new Request(
      `${ORIGIN}/api/device/visit`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Origin: ORIGIN },
        body: JSON.stringify({ deviceId: 'kv-fallback-device' }),
      }), env, { waitUntil() {} });
    assert.equal(post.status, 200);
    assert.equal(kvData.has('device_logs'), true);
    assert.equal(turso.rows.has('device_logs'), false);
  } finally {
    globalThis.fetch = original;
  }
});
