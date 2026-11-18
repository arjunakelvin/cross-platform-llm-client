// Regression test untuk log perangkat di dashboard admin.
//
// Yang dijaga:
// 1. Aplikasi (desktop & web) bisa mencatat kunjungan tanpa login ("Tamu").
// 2. Kalau login (Bearer sesi Discord), entri terhubung ke akun + user id.
// 3. IP diambil dari header Cloudflare (CF-Connecting-IP / X-Forwarded-For).
// 4. Kunjungan berulang menambah `visits`, bukan membuat baris baru.
// 5. Data hanya bisa dibaca/dihapus dengan X-Admin-Key.
//
// Jalankan: node --test proxy/device-log.test.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const moduleUrl =
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64');
const { default: worker } = await import(moduleUrl);

const ORIGIN = 'http://localhost';
const ADMIN_KEY = 'test-admin';
const SESSION = 'session-token-1';

function makeEnv() {
  const store = new Map();
  const kv = {
    async get(key) {
      return store.has(key) ? store.get(key) : null;
    },
    async put(key, value) {
      store.set(key, String(value));
    },
    async delete(key) {
      store.delete(key);
    },
    async list({ prefix } = {}) {
      return {
        keys: [...store.keys()]
          .filter((key) => !prefix || key.startsWith(prefix))
          .map((name) => ({ name })),
        list_complete: true,
        cursor: '',
      };
    },
  };
  return { store, env: { PB_KV: kv, ADMIN_KEY } };
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

function visit(env, body, headers = {}) {
  return call(env, '/api/device/visit', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(body),
  });
}

async function readLogs(env) {
  const res = await call(env, '/api/admin/device-logs', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(res.status, 200);
  return (await res.json()).logs;
}

test('tamu bisa mencatat perangkat dengan IP dari Cloudflare', async () => {
  const { env } = makeEnv();

  const res = await visit(env, {
    deviceId: 'dev-guest-1',
    app: 'web',
    platform: 'Android 14',
    browser: 'Chrome 131',
    screen: '1080 × 2400',
  }, { 'CF-Connecting-IP': '203.0.113.7', 'User-Agent': 'UA-Test' });

  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true });

  const logs = await readLogs(env);
  assert.equal(logs.length, 1);
  const entry = logs[0];
  assert.equal(entry.id, 'guest:dev-guest-1');
  assert.equal(entry.user, 'Tamu');
  assert.equal(entry.guest, true);
  assert.equal(entry.ip, '203.0.113.7');
  assert.equal(entry.platform, 'Android 14');
  assert.equal(entry.browser, 'Chrome 131');
  assert.equal(entry.visits, 1);
  assert.equal(entry.userAgent, 'UA-Test');
});

test('X-Forwarded-For dipakai kalau CF-Connecting-IP tidak ada', async () => {
  const { env } = makeEnv();

  await visit(env, { deviceId: 'dev-guest-2' }, {
    'X-Forwarded-For': '198.51.100.9, 10.0.0.1',
  });

  const logs = await readLogs(env);
  assert.equal(logs.length, 1);
  assert.equal(logs[0].ip, '198.51.100.9');
});

test('kunjungan berulang menambah visits dan mempertahankan firstSeen', async () => {
  const { env } = makeEnv();

  await visit(env, { deviceId: 'dev-guest-3' },
    { 'CF-Connecting-IP': '203.0.113.10' });
  const first = (await readLogs(env))[0];

  await visit(env, { deviceId: 'dev-guest-3' },
    { 'CF-Connecting-IP': '203.0.113.11' });
  const logs = await readLogs(env);

  assert.equal(logs.length, 1);
  assert.equal(logs[0].visits, 2);
  assert.equal(logs[0].firstSeen, first.firstSeen);
  assert.equal(logs[0].ip, '203.0.113.11');
});

test('perangkat yang login tercatat atas nama akun Discord', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'kelvin',
    discordId: '987654321',
    tier: 'free',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
  }));
  store.set(`session:${SESSION}`, 'u1');

  const res = await visit(env, {
    deviceId: 'dev-desk-1',
    app: 'desktop',
    platform: 'Windows 11',
    cpuModel: 'AMD Ryzen 7',
    gpuModel: 'NVIDIA RTX 3060',
    architecture: 'x64',
  }, {
    Authorization: `Bearer ${SESSION}`,
    'CF-Connecting-IP': '203.0.113.20',
  });
  assert.equal(res.status, 200);

  const logs = await readLogs(env);
  assert.equal(logs.length, 1);
  const entry = logs[0];
  assert.equal(entry.id, 'acc:u1:dev-desk-1');
  assert.equal(entry.accountId, 'u1');
  assert.equal(entry.user, 'kelvin');
  assert.equal(entry.userId, '987654321');
  assert.equal(entry.guest, false);
  assert.equal(entry.app, 'desktop');
  assert.equal(entry.ip, '203.0.113.20');
  assert.equal(entry.cpuModel, 'AMD Ryzen 7');
});

test('sesi tidak valid tetap dicatat sebagai tamu', async () => {
  const { env } = makeEnv();

  await visit(env, { deviceId: 'dev-nosession' }, {
    Authorization: 'Bearer token-palsu',
    'CF-Connecting-IP': '203.0.113.30',
  });

  const logs = await readLogs(env);
  assert.equal(logs.length, 1);
  assert.equal(logs[0].id, 'guest:dev-nosession');
  assert.equal(logs[0].guest, true);
});

test('deviceId wajib diisi', async () => {
  const { env } = makeEnv();

  const res = await visit(env, { app: 'web' }, {});
  assert.equal(res.status, 400);
  assert.match((await res.json()).error, /deviceId/i);
  assert.equal((await readLogs(env)).length, 0);
});

test('hanya menerima POST', async () => {
  const { env } = makeEnv();

  const res = await call(env, '/api/device/visit', { method: 'GET' });
  assert.equal(res.status, 405);
});

test('log perangkat hanya bisa dibaca dengan admin key', async () => {
  const { env } = makeEnv();
  await visit(env, { deviceId: 'dev-admin' }, {});

  const anon = await call(env, '/api/admin/device-logs');
  assert.equal(anon.status, 401);

  const logs = await readLogs(env);
  assert.equal(logs.length, 1);
});

test('admin bisa menghapus satu perangkat atau semua', async () => {
  const { env } = makeEnv();
  await visit(env, { deviceId: 'dev-a' }, {});
  await visit(env, { deviceId: 'dev-b' }, {});

  const del = await call(env, '/api/admin/device-logs', {
    method: 'DELETE',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ id: 'guest:dev-a' }),
  });
  assert.equal(del.status, 200);
  assert.equal((await del.json()).removed, 1);
  assert.deepEqual((await readLogs(env)).map((l) => l.id), ['guest:dev-b']);

  const noId = await call(env, '/api/admin/device-logs', {
    method: 'DELETE',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({}),
  });
  assert.equal(noId.status, 400);

  const all = await call(env, '/api/admin/device-logs', {
    method: 'DELETE',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ all: true }),
  });
  assert.equal(all.status, 200);
  assert.equal((await readLogs(env)).length, 0);
});

test('daftar perangkat diurutkan dari kunjungan terbaru', async () => {
  const { store, env } = makeEnv();
  await visit(env, { deviceId: 'dev-old' }, {});
  await visit(env, { deviceId: 'dev-new' }, {});

  // Geser waktu entri lama supaya urutannya jelas.
  const logs = JSON.parse(store.get('device_logs'));
  logs.find((l) => l.id === 'guest:dev-old').lastSeen = 1000;
  logs.find((l) => l.id === 'guest:dev-new').lastSeen = 5000;
  store.set('device_logs', JSON.stringify(logs));

  const list = await readLogs(env);
  assert.deepEqual(list.map((l) => l.id),
    ['guest:dev-new', 'guest:dev-old']);
});
