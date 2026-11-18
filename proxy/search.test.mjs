// Test untuk GET /api/search — hasil pencarian global (cache di KV).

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

test('GET /api/search mengembalikan hasil dari cache KV (tanpa jaringan)', async () => {
  const { store, env } = makeEnv();
  store.set('websearch:golang', JSON.stringify({
    query: 'golang',
    results: [
      { title: 'The Go Programming Language',
        url: 'https://go.dev/',
        snippet: 'Go is an open source programming language' },
    ],
  }));
  const res = await call(env, '/api/search?q=golang');
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.query, 'golang');
  assert.equal(body.results.length, 1);
  assert.equal(body.results[0].url, 'https://go.dev/');
});

test('GET /api/search tanpa parameter q → 400', async () => {
  const { env } = makeEnv();
  const res = await call(env, '/api/search');
  assert.equal(res.status, 400);
});

test('GET /api/search menebalkan query panjang & tetap menerima cache', async () => {
  const { store, env } = makeEnv();
  const q = 'a'.repeat(500);
  const key = 'websearch:' + q.slice(0, 160);
  store.set(key, JSON.stringify({ query: q.slice(0, 200), results: [] }));
  const res = await call(env, '/api/search?q=' + encodeURIComponent(q));
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.ok(typeof body.query === 'string');
  assert.ok(body.query.length <= 200);
});
