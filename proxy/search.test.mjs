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

test('GET /api/favicon mengambil favicon domain via worker', async () => {
  const { env } = makeEnv();
  const bad = await call(env, '/api/favicon?domain=http://evil/x');
  assert.equal(bad.status, 400);

  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response(new Uint8Array([1, 2, 3]), {
    status: 200,
    headers: { 'Content-Type': 'image/png' },
  });
  try {
    const res = await call(env, '/api/favicon?domain=example.com');
    assert.equal(res.status, 200);
    assert.match(res.headers.get('content-type') || '', /image\//);
  } finally {
    globalThis.fetch = original;
  }
});

test('GET /api/search tanpa parameter q → 400', async () => {
  const { env } = makeEnv();
  const res = await call(env, '/api/search');
  assert.equal(res.status, 400);
});

function seedUser(store, token = 'search-session') {
  store.set('account:u1', JSON.stringify({
    id: 'u1', name: 'User', tier: 'free', status: 'active',
    tokenBalance: 1000, tokenUsed: 0, creditBalance: 1, creditUsed: 0,
  }));
  store.set(`session:${token}`, 'u1');
  return token;
}

function postSearch(env, payload, token) {
  return call(env, '/api/v1/search', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify(payload),
  });
}

test('POST /api/v1/search butuh auth', async () => {
  const { env } = makeEnv();
  const res = await postSearch(env, { query: 'hello' });
  assert.equal(res.status, 401);
});

test('sanitizer query & konten sumber dipotong 600 char', async () => {
  const { store, env } = makeEnv();
  const token = seedUser(store);
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    const u = String(url);
    if (u.includes('news.google.com/rss')) {
      const desc = 'x'.repeat(1200);
      const xml = '<?xml version="1.0"?><rss><channel><item>' +
        '<title>Berita terbaru presiden</title>' +
        '<link>https://news.example.com/presiden</link>' +
        '<description>' + desc + '</description>' +
        '</item></channel></rss>';
      return new Response(xml, { status: 200 });
    }
    return new Response('blocked', { status: 503 });
  };
  try {
    const res = await postSearch(env, {
      query: '"berita" OR "terbaru" presiden',
      max_results: 4,
    }, token);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.status, 'success');
    assert.equal(body.executed_query, 'berita terbaru presiden');
    assert.ok(!JSON.stringify(body).includes('NVD'));
    assert.ok(body.sources[0].content.length <= 600);
  } finally {
    globalThis.fetch = original;
  }
});

test('berita umum memakai Google News RSS dan punya isi, bukan cuma link',
  async () => {
    const { store, env } = makeEnv();
    const token = seedUser(store);
    const original = globalThis.fetch;
    globalThis.fetch = async (url) => {
      const u = String(url);
      if (u.includes('news.google.com/rss')) {
        const xml = '<?xml version="1.0"?><rss><channel><item>' +
          '<title>Presiden baru diumumkan hari ini</title>' +
          '<link>https://news.example.com/presiden-baru</link>' +
          '<description>Presiden baru diumumkan setelah rapat parlemen.</description>' +
          '</item></channel></rss>';
        return new Response(xml, { status: 200 });
      }
      return new Response('blocked', { status: 503 });
    };
    try {
      const res = await postSearch(env, { query: 'berita terbaru presiden' }, token);
      assert.equal(res.status, 200);
      const body = await res.json();
      assert.equal(body.status, 'success');
      assert.ok(body.sources.some((s) => s.title.includes('Presiden baru')));
      assert.ok(body.sources.every((s) => s.content.length > 0));
    } finally {
      globalThis.fetch = original;
    }
  });

test('POST /api/v1/search mengembalikan empty (bukan 500) saat hulu gagal', async () => {
  const { store, env } = makeEnv();
  const token = seedUser(store);
  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response('blocked', { status: 503 });
  try {
    const res = await postSearch(env, { query: 'topik langka xyzab' }, token);
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.equal(body.status, 'empty');
    assert.deepEqual(body.sources, []);
  } finally {
    globalThis.fetch = original;
  }
});

test('rate limit web search per akun', async () => {
  const { store, env } = makeEnv();
  const token = seedUser(store);
  const minute = Math.floor(Date.now() / 60000);
  store.set(`websearch_rl:u1:${minute}`, '99');
  const res = await postSearch(env, { query: 'berita' }, token);
  assert.equal(res.status, 429);
  assert.equal((await res.json()).code, 'websearch_rate_limit');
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
