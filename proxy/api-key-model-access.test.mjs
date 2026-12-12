// Satu pengaturan global membatasi model untuk SEMUA API key user.
// Session login (web) tidak terkena pembatasan.
//
// Jalankan: node --test proxy/api-key-model-access.test.mjs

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
const SESSION = 'session-model-access-1';
const ALLOWED = 'uji:model-satu:free';
const BLOCKED = 'uji:model-dua:free';

function makeEnv() {
  const store = new Map();
  const kv = {
    async get(key) { return store.has(key) ? store.get(key) : null; },
    async put(key, value) { store.set(key, String(value)); },
    async delete(key) { store.delete(key); },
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

function seed(store) {
  store.set('account:u1', JSON.stringify({
    id: 'u1', name: 'Tester', tier: 'free', status: 'active',
    tokenBalance: 1000000, tokenUsed: 0, creditBalance: 5, creditUsed: 0,
  }));
  store.set(`session:${SESSION}`, 'u1');
  store.set('mgr_servers', JSON.stringify([{
    id: 'srv', name: 'VPS', baseUrl: 'http://10.0.0.5:8080', enabled: true,
  }]));
  store.set('server_models', JSON.stringify([ALLOWED, BLOCKED].map((modelId, i) => ({
    modelId,
    backendModelId: `model-${i + 1}`,
    name: `Model ${i + 1}`,
    serverId: 'srv',
    tierAccess: ['free', 'pro', 'vip'],
    pricing: {},
    enabled: true,
    active: true,
    contextSize: 8192,
    maxOutput: 1024,
  }))));
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

async function createKeyWith(env, body) {
  const res = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${SESSION}` },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return res.json();
}

async function createKey(env) {
  return (await createKeyWith(env)).apiKey;
}

function mockUpstream() {
  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify({
    id: 'chatcmpl-test',
    object: 'chat.completion',
    choices: [{
      index: 0,
      message: { role: 'assistant', content: 'pong' },
      finish_reason: 'stop',
    }],
    usage: { prompt_tokens: 3, completion_tokens: 1, total_tokens: 4 },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  return () => { globalThis.fetch = original; };
}

function chat(env, model, bearer) {
  return call(env, '/api/gateway/v1/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${bearer}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model,
      messages: [{ role: 'user', content: 'ping' }],
    }),
  });
}

test('daftar model per key hanya membatasi key itu sendiri', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const keyA = (await createKeyWith(env, {
    name: 'Key terbatas',
    allowedModels: [ALLOWED],
  })).apiKey;
  const keyB = (await createKeyWith(env, { name: 'Key bebas' })).apiKey;

  const restore = mockUpstream();
  try {
    assert.equal((await chat(env, ALLOWED, keyA)).status, 200);
    const blocked = await chat(env, BLOCKED, keyA);
    const body = await blocked.json();
    assert.equal(blocked.status, 403, JSON.stringify(body));
    assert.equal(body.code, 'api_key_model_not_allowed');
    assert.equal(body.scope, 'key');
    assert.equal((await chat(env, BLOCKED, keyB)).status, 200);
  } finally {
    restore();
  }
});

test('id model dari /api/auth/config cocok dengan pembatasan', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const apiKey = await createKey(env);

  const cfgRes = await call(env, '/api/auth/config');
  const cfg = await cfgRes.json();
  const ids = (cfg.models || []).map((m) => String(m.modelId));
  assert.ok(ids.length >= 2, 'config mengembalikan model');
  const allowed = ids[0];
  const blocked = ids.find((id) => id !== allowed);

  const saved = await call(env, '/api/admin/config', {
    method: 'PATCH',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      apiKeyModelsRestricted: true,
      apiKeyAllowedModels: [allowed],
    }),
  });
  assert.equal(saved.status, 200);

  const restore = mockUpstream();
  try {
    assert.equal((await chat(env, allowed, apiKey)).status, 200,
      'alias dari config diizinkan');
    const blockedRes = await chat(env, blocked, apiKey);
    assert.equal(blockedRes.status, 403, JSON.stringify(await blockedRes.json()));
  } finally {
    restore();
  }
});

test('log API key hanya menampilkan key yang masih ada', async () => {
  const { store, env } = makeEnv();
  seed(store);
  await createKeyWith(env, { name: 'satu' });
  await createKeyWith(env, { name: 'dua' });

  // Data lama: duplikat entri dan log untuk key yang sudah tidak ada.
  const logs = JSON.parse(store.get('apikey_logs'));
  logs.push({ ...logs[0] });
  logs.push({
    id: 'stale', accountId: 'u1', action: 'create', keyPrefix: 'pb_stale',
  });
  store.set('apikey_logs', JSON.stringify(logs));

  const res = await call(env, '/api/admin/api-key-logs', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.logs.length, 2, 'duplikat & key hantu tidak ditampilkan');
  assert.ok(!body.logs.some((l) => l.keyPrefix === 'pb_stale'));
});

test('satu setting global membatasi semua API key; web tetap bebas', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const apiKey = await createKey(env);

  const saved = await call(env, '/api/admin/config', {
    method: 'PATCH',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      apiKeyModelsRestricted: true,
      apiKeyAllowedModels: [ALLOWED],
    }),
  });
  assert.equal(saved.status, 200);

  const config = await call(env, '/api/admin/config', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  const cfg = await config.json();
  assert.equal(cfg.apiKeyModelsRestricted, true);
  assert.deepEqual(cfg.apiKeyAllowedModels, [ALLOWED]);
  assert.ok(!JSON.stringify(cfg).includes(apiKey), 'API key tidak bocor');

  const restore = mockUpstream();
  try {
    const blocked = await chat(env, BLOCKED, apiKey);
    const body = await blocked.json();
    assert.equal(blocked.status, 403, JSON.stringify(body));
    assert.equal(body.code, 'api_key_model_not_allowed');

    assert.equal((await chat(env, ALLOWED, apiKey)).status, 200);
    // Sesi web tidak dibatasi.
    assert.equal((await chat(env, BLOCKED, SESSION)).status, 200);
  } finally {
    restore();
  }
});

test('sumber pemakaian tercatat: API untuk API key, WEB untuk sesi', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const apiKey = await createKey(env);
  const restore = mockUpstream();
  try {
    assert.equal((await chat(env, ALLOWED, apiKey)).status, 200);
    assert.equal((await chat(env, ALLOWED, SESSION)).status, 200);
  } finally {
    restore();
  }
  const logs = JSON.parse(store.get('usage_logs') || '[]');
  const sources = logs.map((l) => l.source);
  assert.ok(sources.includes('API'), JSON.stringify(sources));
  assert.ok(sources.includes('WEB'), JSON.stringify(sources));
});

test('admin bisa melihat dan mencabut API key per akun', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const created = await createKeyWith(env, { name: 'Key admin' });
  const listRes = await call(env, '/api/admin/api-keys', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(listRes.status, 200);
  const list = await listRes.json();
  const row = (list.keys || []).find((k) => k.id === created.id);
  assert.ok(row, JSON.stringify(list.keys));
  assert.equal(row.name, 'Key admin');
  assert.equal(row.accountName, 'Tester');
  assert.equal(row.status, 'active');
  assert.equal(row.expiresAt, 0, 'never digambarkan 0');

  const delRes = await call(env, '/api/admin/api-keys', {
    method: 'DELETE',
    headers: { 'X-Admin-Key': ADMIN_KEY },
    body: JSON.stringify({ id: created.id }),
  });
  assert.equal(delRes.status, 200);
  assert.equal((await delRes.json()).removed, 1);
  const after = await (await call(env, '/api/admin/api-keys', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  })).json();
  assert.equal((after.keys || []).length, 0);
});

test('ringkasan status & pemakaian per user memisahkan API dan WEB', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const apiKey = await createKey(env);
  const restore = mockUpstream();
  try {
    await chat(env, ALLOWED, apiKey);
    await chat(env, ALLOWED, SESSION);
  } finally {
    restore();
  }
  const res = await call(env, '/api/admin/account-usage', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(res.status, 200);
  const data = await res.json();
  const row = (data.rows || []).find((r) => r.accountId === 'u1');
  assert.ok(row, JSON.stringify(data.rows));
  assert.equal(row.sources.API, 1);
  assert.equal(row.sources.WEB, 1);
  assert.equal(row.status, 'active');
});
