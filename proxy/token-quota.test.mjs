// Test jeda reset kuota token (ala RPM).
//
// Perilaku yang diuji:
// 1. Token habis -> kuota TIDAK langsung di-reset; 402 + resetAt dikembalikan.
// 2. Kuota baru tersedia setelah `tokenResetDays` HARI sejak token habis.
// 3. Sebelum jeda lewat, kuota tetap nol; setelah jeda lewat, di-reset.
// 4. Penanda jeda dibersihkan saat kuota di-refill admin / belum habis.
//
// Jalankan: node --test proxy/token-quota.test.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const moduleUrl =
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64');
const { default: worker } = await import(moduleUrl);

const ORIGIN = 'http://localhost';
const SESSION = 'session-token-quota-1';
const MODEL_ID = 'qwen-3b:qwen2.5-coder-3b:pro';
const MS_PER_DAY = 24 * 60 * 60 * 1000;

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
  return { store, env: { PB_KV: kv, ADMIN_KEY: 'test-admin' } };
}

function seed(store, account) {
  store.set('mgr_servers', JSON.stringify([
    { id: 'server-1', name: 'VPS 1', enabled: true, baseUrl: 'http://10.0.0.9:9' },
  ]));
  store.set('server_models', JSON.stringify([{
    modelId: MODEL_ID,
    backendModelId: 'qwen.gguf',
    name: 'Qwen 3B',
    serverId: 'server-1',
    tierAccess: ['free', 'pro', 'vip'],
    // Semua harga $0 -> mode token (tidak lewat kredit).
    pricing: { inputPerReq: 0, outputPerReq: 0, inputPer1M: 0, outputPer1M: 0 },
    active: true,
  }]));
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'user',
    tier: 'pro',
    status: 'active',
    tokenBalance: 1000,
    tokenUsed: 1000,
    tokenResetDays: 1,
    creditBalance: 0,
    creditUsed: 0,
    ...account,
  }));
  store.set(`session:${SESSION}`, 'u1');
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

function authHeader(extra = {}) {
  return { Authorization: `Bearer ${SESSION}`, ...extra };
}

test('token habis: tidak langsung di-reset, gateway menolak 402 + resetAt',
  async () => {
    const { store, env } = makeEnv();
    seed(store, { tokenUsed: 1000 });

    const res = await call(env, '/api/gateway/chat/completions', {
      method: 'POST',
      headers: { ...authHeader(), 'Content-Type': 'application/json' },
      body: JSON.stringify({
        model: MODEL_ID,
        messages: [{ role: 'user', content: 'halo' }],
      }),
    });
    const body = await res.json();

    assert.equal(res.status, 402);
    assert.equal(body.billing, 'token');
    assert.ok(body.resetAt > Date.now(), 'resetAt di masa depan');

    // Kuota TIDAK diisi ulang — hanya dicatat waktunya habis.
    const saved = JSON.parse(store.get('account:u1'));
    assert.equal(saved.tokenUsed, 1000);
    assert.ok(saved.tokenExhaustedAt > 0, 'penanda jeda tersimpan');
  });

test('jeda belum lewat: /api/auth/me belum mereset kuota', async () => {
  const { store, env } = makeEnv();
  const now = Date.now();
  seed(store, { tokenExhaustedAt: now - 60 * 1000 }); // baru habis 1 menit lalu

  const res = await call(env, '/api/auth/me', { headers: authHeader() });
  const body = await res.json();

  assert.equal(res.status, 200);
  assert.equal(body.account.tokenUsed, 1000);
  assert.equal(body.account.tokenExhaustedAt, now - 60 * 1000);
});

test('jeda lewat: /api/auth/me mereset kuota otomatis', async () => {
  const { store, env } = makeEnv();
  const longAgo = Date.now() - 2 * MS_PER_DAY; // 2 hari lalu (resetDays = 1)
  seed(store, { tokenExhaustedAt: longAgo });

  const res = await call(env, '/api/auth/me', { headers: authHeader() });
  const body = await res.json();

  assert.equal(res.status, 200);
  assert.equal(body.account.tokenUsed, 0);
  assert.equal(body.account.tokenExhaustedAt, 0);
  assert.ok(body.account.lastReset >= longAgo);
});

test('jeda per akun lebih lama dihormati (tokenResetDays = 7)', async () => {
  const { store, env } = makeEnv();
  const twoDaysAgo = Date.now() - 2 * MS_PER_DAY;
  seed(store, { tokenExhaustedAt: twoDaysAgo, tokenResetDays: 7 });

  const res = await call(env, '/api/auth/me', { headers: authHeader() });
  const body = await res.json();

  assert.equal(res.status, 200);
  assert.equal(body.account.tokenUsed, 1000, 'belum di-reset, jeda 7 hari');
  assert.equal(body.account.tokenExhaustedAt, twoDaysAgo);
});

test('kuota di-refill: penanda jeda dibersihkan', async () => {
  const { store, env } = makeEnv();
  const now = Date.now();
  // tokenUsed < tokenBalance (mis. admin refill) tapi masih ada penanda lama.
  seed(store, { tokenUsed: 10, tokenExhaustedAt: now - MS_PER_DAY });

  const res = await call(env, '/api/auth/me', { headers: authHeader() });
  const body = await res.json();

  assert.equal(res.status, 200);
  assert.equal(body.account.tokenExhaustedAt, 0);
});
