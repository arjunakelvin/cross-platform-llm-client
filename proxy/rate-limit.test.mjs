// Regression test untuk limiter burst gateway.
//
// Bug yang pernah terjadi: limiter memakai **IP** untuk semua request, jadi
// banyak user login yang keluar lewat satu IP publik (kantor/kampus/warnet/
// CGNAT operator) berbagi jatah 30 req/menit dan saling memblokir dengan
// pesan "Terlalu banyak request dari alamat ini", padahal RPM masing-masing
// masih longgar.
//
// Sekarang: akun login dibatasi per akun, tamu per IP, plus backstop IP
// berbatas tinggi.
//
// Jalankan: node --test proxy/rate-limit.test.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const moduleUrl =
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64');
const { default: worker } = await import(moduleUrl);

const ORIGIN = 'http://localhost';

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
  return { store, env: { PB_KV: kv } };
}

function seedGateway(store) {
  store.set('mgr_servers', JSON.stringify([{
    id: 'srv-test',
    name: 'VPS Uji',
    baseUrl: 'http://10.0.0.5:8080',
    runtime: 'llama',
    enabled: true,
  }]));
  store.set('server_models', JSON.stringify([{
    modelId: 'uji:model-uji:free',
    backendModelId: 'model-uji',
    name: 'Model Uji',
    serverId: 'srv-test',
    serverUrl: '',
    apiUrl: '',
    runtime: 'llama',
    tierAccess: ['free', 'pro', 'vip'],
    pricing: {},
    enabled: true,
    active: true,
    contextSize: 8192,
    maxOutput: 1024,
    capabilities: ['text'],
    // Matikan RPM supaya test hanya menguji limiter burst (bukan kuota rpm).
    rpmEnabled: false,
    createdAt: Date.now(),
  }]));
}

function seedAccount(store, id, token, extra = {}) {
  const account = {
    id,
    name: id,
    tier: 'free',
    status: 'active',
    tokenBalance: 1000,
    tokenUsed: 0,
    creditBalance: 0,
    creditUsed: 0,
    ...extra,
  };
  store.set(`account:${id}`, JSON.stringify(account));
  store.set(`session:${token}`, id);
  return account;
}

function call(env, path, { ip = '203.0.113.9', ...options } = {}) {
  const headers = { Origin: ORIGIN, 'cf-connecting-ip': ip, ...(options.headers || {}) };
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers,
  }), env);
}

async function chat(env, token, ip) {
  return call(env, '/api/gateway/v1/chat/completions', {
    ip,
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: 'uji:model-uji:free',
      messages: [{ role: 'user', content: 'ping' }],
    }),
  });
}

function stubUpstream() {
  return async () => new Response(JSON.stringify({
    id: 'c1',
    object: 'chat.completion',
    choices: [{
      index: 0,
      message: { role: 'assistant', content: 'pong' },
      finish_reason: 'stop',
    }],
    usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } });
}

test('dua akun dari IP yang sama tidak saling memblokir', async () => {
  const { store, env } = makeEnv();
  seedGateway(store);
  seedAccount(store, 'acc-a', 'tok-a');
  seedAccount(store, 'acc-b', 'tok-b');
  const original = globalThis.fetch;
  globalThis.fetch = stubUpstream();
  try {
    // Dulu dengan limiter per-IP, 20 request dari IP yang sama sudah
    // memblokir akun kedua di request ke-11.
    for (let i = 0; i < 20; i++) {
      const res = await chat(env, 'tok-a', '203.0.113.9');
      assert.equal(res.status, 200, `akun A request ${i} harus lolos`);
    }
    const other = await chat(env, 'tok-b', '203.0.113.9');
    assert.equal(other.status, 200,
      'akun B di IP yang sama tetap boleh meski akun A sudah banyak request');
  } finally {
    globalThis.fetch = original;
  }
});

test('tamu di satu IP tetap dibatasi lebih ketat', async () => {
  const { store, env } = makeEnv();
  seedGateway(store);
  const guest = seedAccount(store, 'acc-guest', 'tok-guest', { tier: 'guest' });
  const original = globalThis.fetch;
  globalThis.fetch = stubUpstream();
  try {
    let lastStatus = 0;
    let lastBody = {};
    for (let i = 0; i < 21; i++) {
      const res = await chat(env, 'tok-guest', '198.51.100.7');
      lastStatus = res.status;
      lastBody = await res.json();
    }
    assert.equal(lastStatus, 429);
    assert.equal(lastBody.code, 'ip_rate_limit');
    assert.match(lastBody.error, /alamat ini/);

    // IP lain tidak terpengaruh.
    const other = await chat(env, 'tok-guest', '198.51.100.8');
    assert.equal(other.status, 200, 'guest di IP lain tetap bisa');
  } finally {
    globalThis.fetch = original;
  }
});

test('backstop IP berbatas tinggi tidak memotong pemakaian normal', async () => {
  const { store, env } = makeEnv();
  seedGateway(store);
  seedAccount(store, 'acc-a', 'tok-a', { tier: 'pro' });
  const original = globalThis.fetch;
  globalThis.fetch = stubUpstream();
  try {
    // 40 request beruntun dari satu IP: jauh di bawah backstop 600/menit dan
    // masih di bawah RPM tier pro (45), jadi semuanya harus lolos.
    for (let i = 0; i < 40; i++) {
      const res = await chat(env, 'tok-a', '192.0.2.44');
      assert.equal(res.status, 200, `request ${i} harus lolos`);
    }
  } finally {
    globalThis.fetch = original;
  }
});
