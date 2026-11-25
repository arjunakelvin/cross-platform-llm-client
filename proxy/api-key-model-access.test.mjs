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

async function createKey(env) {
  const res = await call(env, '/api/auth/api-key', {
    method: 'POST',
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  return (await res.json()).apiKey;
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
