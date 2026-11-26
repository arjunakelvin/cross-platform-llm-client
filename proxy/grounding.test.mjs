// Jalur B — pipeline grounding dinamis: dekomposisi query, filter domain,
// Jina reader + reranker. Zero-hardcode topik.
//
// Jalankan: node --test proxy/grounding.test.mjs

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
const TOKEN = 'grounding-session';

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
    id: 'u1', name: 'User', tier: 'pro', status: 'active',
    tokenBalance: 1000000, tokenUsed: 0, creditBalance: 10, creditUsed: 0,
  }));
  store.set(`session:${TOKEN}`, 'u1');
  store.set('config', JSON.stringify({
    searchProvider: 'serper', searchApiKey: 'serper-test-key',
  }));
}

function post(env, payload, token = TOKEN) {
  return worker.fetch(new Request(`${ORIGIN}/api/grounding`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(payload),
  }), env);
}

test('POST /api/grounding butuh auth', async () => {
  const { env } = makeEnv();
  assert.equal((await post(env, { query: 'halo' }, '')).status, 401);
});

test('dekomposisi + filter 1 URL/domain + Jina reranker', async () => {
  const { store, env } = makeEnv();
  seed(store);
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init) => {
    const u = String(url);
    if (u.includes('google.serper.dev')) {
      const body = JSON.parse(init.body);
      return new Response(JSON.stringify({
        organic: [
          {
            title: 'Resep rendang asli',
            link: 'https://resep.example.com/rendang',
            snippet: 'Bahan dan langkah rendang.',
          },
          {
            title: 'Rendang versi lain',
            link: 'https://resep.example.com/rendang-2',
            snippet: 'Duplikat domain yang harus dibuang.',
          },
          { title: 'Maskulin', link: 'https://pinterest.com/pin/1',
            snippet: 'Harus diblacklist.' },
        ],
      }), { status: 200, headers: { 'Content-Type': 'application/json' } });
    }
    if (u.includes('r.jina.ai')) {
      return new Response('Paragraf umum tanpa kata kunci.\n\n' +
        'Rendang dimasak dengan santan dan bumbu rendang selama berjam-jam.',
        { status: 200 });
    }
    return new Response('blocked', { status: 503 });
  };
  try {
    const res = await post(env, {
      query: 'coba resep rendang dan cara masaknya',
      max_results: 4,
    });
    const text = await res.text();
    assert.equal(res.status, 200, text.slice(0, 1000));
    const body = JSON.parse(text);
    assert.equal(body.engine, 'local');
    assert.equal(body.status, 'success');
    assert.ok(body.executed_query.includes(' · '), 'query dipecah jadi beberapa');
    assert.equal(body.sources.length, 1, 'maks 1 URL per root domain');
    assert.match(body.sources[0].url, /resep\.example\.com/);
    assert.match(body.sources[0].content, /Rendang dimasak/);
  } finally {
    globalThis.fetch = original;
  }
});
