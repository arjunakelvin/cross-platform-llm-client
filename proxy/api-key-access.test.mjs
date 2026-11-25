// Akses model per API key: admin bisa membatasi model yang diizinkan.
// Session login (web) tidak terkena pembatasan. Hash/API key tidak bocor.
//
// Jalankan: node --test proxy/api-key-access.test.mjs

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
const SESSION = 'session-access-1';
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

test('admin mengatur model yang diizinkan untuk API key', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const apiKey = await createKey(env);

  const adminList = await call(env, '/api/admin/api-key-access', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(adminList.status, 200);
  const listed = (await adminList.json()).keys;
  assert.equal(listed.length, 1);
  assert.ok(listed[0].prefix, 'prefix ditampilkan');
  assert.ok(!JSON.stringify(listed).includes(apiKey), 'API key tidak bocor');
  assert.ok(!Object.values(listed[0]).some(
    (v) => typeof v === 'string' && v.includes('hash')), 'hash tidak bocor');

  const saved = await call(env, '/api/admin/api-key-access', {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      prefix: listed[0].prefix,
      modelRestricted: true,
      allowedModels: [ALLOWED],
    }),
  });
  assert.equal(saved.status, 200);

  const restore = mockUpstream();
  try {
    const blocked = await chat(env, BLOCKED, apiKey);
    const blockedBody = await blocked.json();
    assert.equal(blocked.status, 403, JSON.stringify(blockedBody));
    assert.equal(blockedBody.code, 'api_key_model_not_allowed');

    const allowed = await chat(env, ALLOWED, apiKey);
    assert.equal(allowed.status, 200);

    // Web (session login) tidak terkena pembatasan API key.
    const web = await chat(env, BLOCKED, SESSION);
    assert.equal(web.status, 200);
  } finally {
    restore();
  }
});
