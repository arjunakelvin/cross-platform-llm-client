// Regression test untuk endpoint API key di Cloudflare Worker.
//
// Bug yang pernah lolos: handleApiKey() memakai `account` padahal variabel
// itu tidak pernah didefinisikan (harusnya `session.account`), sehingga
// POST /api/auth/api-key selalu 500 "Worker error: ReferenceError".
//
// Jalankan: node --test proxy/api-key.test.mjs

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

function seedSession(store, token = 'test-session') {
  const account = {
    id: 'acc-test',
    name: 'Tester',
    tier: 'free',
    status: 'active',
    tokenBalance: 1000,
    tokenUsed: 0,
    creditBalance: 0,
    creditUsed: 0,
  };
  store.set(`account:${account.id}`, JSON.stringify(account));
  store.set(`session:${token}`, account.id);
  return { account, token };
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

test('POST /api/auth/api-key membuat key tanpa error 500', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);

  const res = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
  });
  const body = await res.json();

  assert.equal(res.status, 200, JSON.stringify(body));
  assert.equal(body.ok, true);
  assert.match(body.apiKey, /^pb_[0-9a-f]{32}$/);
  assert.equal(body.prefix, body.apiKey.slice(0, 8));

  // Key disimpan sebagai hash (key mentah tidak pernah masuk KV).
  const hash = await crypto.subtle.digest(
    'SHA-256', new TextEncoder().encode(body.apiKey));
  const keyHash = Array.from(new Uint8Array(hash))
    .map((b) => b.toString(16).padStart(2, '0')).join('');
  assert.ok(store.has(`apikey:${keyHash}`));

  // Log audit ikut tercatat lengkap dengan nama akun.
  const logs = JSON.parse(store.get('apikey_logs'));
  assert.equal(logs.length, 1);
  assert.equal(logs[0].accountId, 'acc-test');
  assert.equal(logs[0].accountName, 'Tester');
  assert.equal(logs[0].action, 'create');
});

test('GET lalu DELETE /api/auth/api-key memakai sesi yang sama', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);

  const created = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
  });
  const { apiKey, prefix } = await created.json();

  const check = await call(env, '/api/auth/api-key', {
    headers: { Authorization: `Bearer ${token}` },
  });
  const status = await check.json();
  assert.equal(check.status, 200);
  assert.equal(status.hasKey, true);
  assert.equal(status.prefix, prefix);

  const removed = await call(env, '/api/auth/api-key', {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` },
  });
  const deleteBody = await removed.json();
  assert.equal(removed.status, 200);
  assert.ok(deleteBody.deleteAt > Date.now());

  const after = await call(env, '/api/auth/api-key', {
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal((await after.json()).hasKey, false);

  // Key yang dijadwalkan hapus tidak boleh dipakai di gateway.
  const gateway = await call(env, '/api/gateway/models', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  const gatewayBody = await gateway.json();
  assert.equal(gateway.status, 403);
  assert.equal(gatewayBody.error, 'API key is pending deletion.');
});

test('endpoint API key menolak request tanpa sesi', async () => {
  const { env } = makeEnv();
  for (const method of ['GET', 'POST', 'DELETE']) {
    const res = await call(env, '/api/auth/api-key', { method });
    assert.equal(res.status, 401);
    assert.equal(
      (await res.json()).error,
      'Login required to manage API keys.',
    );
  }
});

test('API key buatan user bisa dipakai untuk chat lewat gateway', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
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
    createdAt: Date.now(),
  }]));

  const created = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
  });
  const { apiKey } = await created.json();
  assert.equal(created.status, 200);

  // 1) Daftar model harus bisa dibaca dengan API key.
  const listRes = await call(env, '/api/gateway/models', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  const listBody = await listRes.json();
  assert.equal(listRes.status, 200, JSON.stringify(listBody));
  const modelId = listBody.data[0]?.id;
  assert.ok(modelId, 'gateway mengembalikan minimal satu model');

  // 2) Chat lewat gateway dengan model tersebut tidak boleh 503.
  let captured = null;
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      id: 'chatcmpl-test',
      object: 'chat.completion',
      choices: [{
        index: 0,
        message: { role: 'assistant', content: 'pong' },
        finish_reason: 'stop',
      }],
      usage: { prompt_tokens: 3, completion_tokens: 1, total_tokens: 4 },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  };
  try {
    const chatRes = await call(env, '/api/gateway/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: modelId,
        messages: [{ role: 'user', content: 'ping' }],
      }),
    });
    const chatBody = await chatRes.json();
    assert.equal(chatRes.status, 200, JSON.stringify(chatBody));
    assert.equal(chatBody.choices[0].message.content, 'pong');
    assert.ok(captured, 'request diteruskan ke backend');
    assert.equal(captured.url, 'http://10.0.0.5:8080/v1/chat/completions');
  } finally {
    globalThis.fetch = original;
  }
});

function seedGatewayModel(store) {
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
    createdAt: Date.now(),
  }]));
}

async function createKey(env, token) {
  const res = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
  });
  assert.equal(res.status, 200);
  return (await res.json()).apiKey;
}

test('key menyimpan nama, masa berlaku, dan model yang diizinkan', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  const expiresAt = Date.now() + 86400000;
  const created = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({
      name: 'CLI laptop',
      expiresAt,
      allowedModels: ['uji:model-satu:free', 'uji:model-dua:free'],
    }),
  });
  const body = await created.json();
  assert.equal(created.status, 200, JSON.stringify(body));
  assert.equal(body.name, 'CLI laptop');
  assert.equal(body.expiresAt, expiresAt);
  assert.deepEqual(body.allowedModels,
    ['uji:model-satu:free', 'uji:model-dua:free']);

  const list = await call(env, '/api/auth/api-key', {
    headers: { Authorization: `Bearer ${token}` },
  });
  const status = await list.json();
  assert.equal(status.keys.length, 1);
  assert.equal(status.keys[0].name, 'CLI laptop');
  assert.equal(status.keys[0].expiresAt, expiresAt);
  assert.equal(status.keys[0].allowedModels.length, 2);
  assert.equal(status.keys[0].id, body.id);
});

test('membuat key dengan masa berlaku lampau ditolak', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  const res = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ name: 'Basi', expiresAt: Date.now() - 1000 }),
  });
  assert.equal(res.status, 400);
  assert.match((await res.json()).error, /masa depan|never/i);
});

test('key kedaluwarsa ditolak gateway lalu dihapus', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  seedGatewayModel(store);
  const apiKey = await createKey(env, token);
  const keyEntry = [...store.entries()]
    .find(([k]) => k.startsWith('apikey:'));
  assert.ok(keyEntry, 'key tersimpan di KV');
  const keyData = JSON.parse(keyEntry[1]);
  keyData.expiresAt = Date.now() - 1;
  store.set(keyEntry[0], JSON.stringify(keyData));

  const res = await call(env, '/api/gateway/models', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  const body = await res.json();
  assert.equal(res.status, 401, JSON.stringify(body));
  assert.equal(body.code, 'api_key_expired');
  assert.equal(store.has(keyEntry[0]), false, 'key kedaluwarsa dibersihkan');
});

test('DELETE memilih key lewat id, bukan selalu key pertama', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  const first = await call(env, '/api/auth/api-key', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ name: 'pertama' }),
  });
  const second = await call(env, '/api/auth/api-key', {
    method: 'POST', headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ name: 'kedua' }),
  });
  const firstBody = await first.json();
  const secondBody = await second.json();

  const removed = await call(env, '/api/auth/api-key', {
    method: 'DELETE',
    headers: { Authorization: `Bearer ${token}` },
    body: JSON.stringify({ id: secondBody.id }),
  });
  assert.equal(removed.status, 200);

  const list = await call(env, '/api/auth/api-key', {
    headers: { Authorization: `Bearer ${token}` },
  });
  const status = await list.json();
  assert.equal(status.count, 1);
  assert.equal(status.keys[0].id, firstBody.id);
});

test('maksimal 3 API key aktif per akun', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);

  for (let i = 0; i < 3; i++) {
    await createKey(env, token);
  }
  const list = await call(env, '/api/auth/api-key', {
    headers: { Authorization: `Bearer ${token}` },
  });
  const listBody = await list.json();
  assert.equal(listBody.count, 3);
  assert.equal(listBody.limit, 3);
  assert.equal(listBody.remaining, 0);
  assert.equal(listBody.keys.length, 3);

  const fourth = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${token}` },
  });
  const fourthBody = await fourth.json();
  assert.equal(fourth.status, 429);
  assert.equal(fourthBody.limit, 3);
  assert.match(fourthBody.error, /maksimal 3 API key/i);
});

test('pemakaian sukses tercatat untuk chart Settings', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  seedGatewayModel(store);
  const apiKey = await createKey(env, token);

  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify({
    id: 'chatcmpl-usage',
    object: 'chat.completion',
    choices: [{
      index: 0,
      message: { role: 'assistant', content: 'pong' },
      finish_reason: 'stop',
    }],
    usage: { prompt_tokens: 120, completion_tokens: 30, total_tokens: 150 },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  try {
    const chat = await call(env, '/api/gateway/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: 'uji:model-uji:free',
        messages: [{ role: 'user', content: 'ping' }],
      }),
    });
    assert.equal(chat.status, 200);
  } finally {
    globalThis.fetch = original;
  }

  const usage = await call(env, '/api/auth/usage', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  const body = await usage.json();
  assert.equal(usage.status, 200, JSON.stringify(body));
  assert.equal(body.totals.requests, 1);
  assert.equal(body.totals.promptTokens, 120);
  assert.equal(body.totals.completionTokens, 30);
  assert.equal(body.totals.tokens, 150);
  assert.equal(body.totals.errors, 0);
  assert.equal(body.days.length, 14);
  assert.equal(body.models[0].modelId, 'uji:model-uji:free');
  assert.equal(body.models[0].requests, 1);
  assert.equal(body.events[0].ok, true);
  assert.equal(body.events[0].modelName, 'Model Uji');
  assert.equal(body.events[0].promptTokens, 120);
});

test('503 sementara di penyedia di-retry otomatis sebelum menyerah', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  seedGatewayModel(store);
  const apiKey = await createKey(env, token);
  const original = globalThis.fetch;
  let attempts = 0;
  globalThis.fetch = async () => {
    attempts++;
    if (attempts === 1) {
      return new Response(
        JSON.stringify({ error: { message: 'Every model we tried was busy' } }),
        { status: 503, headers: { 'Content-Type': 'application/json' } });
    }
    return new Response(JSON.stringify({
      id: 'c1', object: 'chat.completion',
      choices: [{ index: 0,
        message: { role: 'assistant', content: 'OK pulih' },
        finish_reason: 'stop' }],
      usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  };
  try {
    const chat = await call(env, '/api/gateway/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: 'uji:model-uji:free',
        messages: [{ role: 'user', content: 'ping' }],
      }),
    });
    assert.equal(chat.status, 200);
    assert.equal(attempts, 2, 'gateway mencoba ulang setelah 503');
    assert.match((await chat.json()).choices[0].message.content, /OK pulih/);
  } finally {
    globalThis.fetch = original;
  }
});

test('503 upstream diterjemahkan dan dicatat sebagai log error', async () => {
  const { store, env } = makeEnv();
  const { token } = seedSession(store);
  seedGatewayModel(store);
  const apiKey = await createKey(env, token);

  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response(
    JSON.stringify({ error: { message: 'upstream overloaded' } }),
    { status: 503, headers: { 'Content-Type': 'application/json' } });
  let chatBody;
  try {
    const chat = await call(env, '/api/gateway/v1/chat/completions', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiKey}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        model: 'uji:model-uji:free',
        messages: [{ role: 'user', content: 'ping' }],
      }),
    });
    assert.equal(chat.status, 503);
    chatBody = await chat.json();
  } finally {
    globalThis.fetch = original;
  }
  assert.equal(chatBody.code, 'upstream_error');
  assert.equal(chatBody.upstreamStatus, 503);
  assert.match(chatBody.error, /Model Uji/);
  assert.match(chatBody.error, /tidak tersedia \(503/);
  assert.match(chatBody.error, /upstream overloaded/);

  const usage = await call(env, '/api/auth/usage', {
    headers: { Authorization: `Bearer ${apiKey}` },
  });
  const body = await usage.json();
  assert.equal(usage.status, 200);
  assert.equal(body.totals.errors, 1);
  assert.equal(body.events[0].ok, false);
  assert.equal(body.events[0].status, 503);
  assert.match(body.events[0].error, /upstream overloaded/);
});
