// Test untuk endpoint admin discover-models (auto-fill daftar model provider).

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url),
  'utf8',
);
const moduleUrl =
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64');
const { default: worker } = await import(moduleUrl);

const ORIGIN = 'http://localhost';
const ADMIN_KEY = 'test-admin';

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
  return { env: { PB_KV: kv, ADMIN_KEY } };
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: {
      Origin: ORIGIN,
      'X-Admin-Key': ADMIN_KEY,
      'Content-Type': 'application/json',
      ...(options.headers || {}),
    },
  }), env);
}

test('POST /api/admin/api-providers/discover-models mengembalikan semua model upstream', async () => {
  const { env } = makeEnv();
  const originalFetch = globalThis.fetch;
  const seen = [];
  globalThis.fetch = async (url, init) => {
    seen.push({ url: String(url), headers: init.headers });
    return new Response(JSON.stringify({
      object: 'list',
      data: [
        { id: 'llama-3.3-70b-versatile' },
        { id: 'mixtral-8x7b' },
        { id: 'llama-3.3-70b-versatile' },
      ],
    }), { status: 200, headers: { 'content-type': 'application/json' } });
  };
  try {
    const res = await call(
      env,
      '/api/admin/api-providers/discover-models',
      {
        method: 'POST',
        body: JSON.stringify({
          baseUrl: 'https://api.groq.com/openai/v1',
          apiKey: 'sk-test',
          format: 'openai',
        }),
      },
    );
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.deepEqual(body.models, [
      'llama-3.3-70b-versatile',
      'mixtral-8x7b',
    ]);
    assert.ok(seen.some((r) => r.url.includes('/v1/models')));
    const auth = seen[0].headers.get('Authorization');
    assert.equal(auth, 'Bearer sk-test');
  } finally {
    globalThis.fetch = originalFetch;
  }
});

test('discover-models menolak request tanpa admin key', async () => {
  const { env } = makeEnv();
  const res = await worker.fetch(
    new Request(`${ORIGIN}/api/admin/api-providers/discover-models`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ baseUrl: 'https://x.test', apiKey: 'k' }),
    }),
    env,
  );
  assert.equal(res.status, 401);
});

test('discover-models butuh base URL & API key', async () => {
  const { env } = makeEnv();
  const res = await call(
    env,
    '/api/admin/api-providers/discover-models',
    { method: 'POST', body: JSON.stringify({ baseUrl: '', apiKey: '' }) },
  );
  assert.equal(res.status, 400);
});
