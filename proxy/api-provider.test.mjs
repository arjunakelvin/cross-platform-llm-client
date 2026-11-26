// Test provider API eksternal (Cloudflare Workers AI / OpenAI-compatible).
//
// Fitur yang diuji:
// 1. Admin bisa menambah provider hanya dengan base URL + API key.
// 2. Provider tampil di config aplikasi sebagai `api:<id>` tanpa API key.
// 3. Gateway memproksi request dengan Authorization Bearer provider.
// 4. Respons Cloudflare `{result:{response}}` dikonversi ke format OpenAI
//    (non-stream & stream SSE) supaya aplikasi tidak perlu diubah.
// 5. Kuota RPM per model per akun (limit tier free/vip/pro/guest; reset bisa
//    di-set admin: harian atau 7 hari).
// 6. Prompt yang melebihi context provider ditolak 413.
//
// Jalankan: node --test proxy/api-provider.test.mjs

import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const moduleUrl =
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64');
const { default: worker, publicModelAlias } = await import(moduleUrl);

const ORIGIN = 'http://localhost';
const ADMIN_KEY = 'test-admin';
const SESSION = 'session-provider-1';
const PROVIDER_ID = 'cf-kimi';
const MODEL_ID = `api:${PROVIDER_ID}`;
const CF_URL =
  'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/moonshotai/kimi-k2.7-code';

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

function seedAccount(store) {
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'user',
    tier: 'free',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  store.set(`session:${SESSION}`, 'u1');
}

function seedProvider(store, overrides = {}) {
  store.set('api_providers', JSON.stringify([{
    id: PROVIDER_ID,
    name: 'Kimi K2.7 (Cloudflare)',
    baseUrl: CF_URL,
    apiKey: 'cfut_secret',
    model: '@cf/moonshotai/kimi-k2.7-code',
    format: 'auto',
    contextSize: 262144,
    maxOutput: 8192,
    dailyRequestLimit: 0,
    tierAccess: ['free', 'pro', 'vip'],
    pricing: {},
    enabled: true,
    ...overrides,
  }]));
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

function chat(env, body = {}) {
  return call(env, '/api/gateway/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${SESSION}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: MODEL_ID,
      messages: [{ role: 'user', content: 'halo' }],
      ...body,
    }),
  });
}

function mockFetch(handler) {
  const original = globalThis.fetch;
  globalThis.fetch = handler;
  return () => { globalThis.fetch = original; };
}

test('admin bisa menambah provider; API key tidak pernah dibuka', async () => {
  const { store, env } = makeEnv();

  const res = await call(env, '/api/admin/api-providers', {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      name: 'Kimi K2.7',
      baseUrl: CF_URL,
      apiKey: 'cfut_secret',
      model: '@cf/moonshotai/kimi-k2.7-code',
      contextSize: 262144,
      maxOutput: 8192,
      dailyRequestLimit: 20,
    }),
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.provider.apiKey, '');
  assert.equal(body.provider.hasApiKey, true);
  assert.equal(body.provider.dailyRequestLimit, 20);
  assert.equal(body.provider.id, 'kimi-k2-7');

  const saved = JSON.parse(store.get('api_providers'));
  assert.equal(saved.length, 1);
  assert.equal(saved[0].apiKey, 'cfut_secret');

  const list = await (await call(env, '/api/admin/api-providers', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  })).json();
  assert.equal(list.providers.length, 1);
  assert.equal(list.providers[0].apiKey, '');
});

test('Auto limit provider memakai metadata model dari provider', async () => {
  const { env } = makeEnv();
  const restore = mockFetch(async (url) => {
    assert.match(String(url), /\/models$/);
    return new Response(JSON.stringify({
      data: [{
        id: 'gpt-4o-mini',
        context_length: 128000,
        max_completion_tokens: 16384,
      }],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'OpenAI',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'GPT-4o mini',
          modelId: 'gpt-4o-mini',
          contextSize: 0,
          maxOutput: 0,
          limitsAuto: true,
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    const model = body.provider.models[0];
    assert.equal(model.contextSize, 128000, 'context dari metadata');
    assert.equal(model.maxOutput, 16384, 'max output dari metadata');
    assert.equal(model.limitsAuto, true);
  } finally {
    restore();
  }
});

test('Auto limit provider fallback ke katalog saat metadata gagal', async () => {
  const { env } = makeEnv();
  const restore = mockFetch(async () => {
    throw new Error('provider offline');
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Kimi',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'Kimi K2',
          modelId: 'kimi-k2',
          contextSize: 0,
          maxOutput: 0,
          limitsAuto: true,
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    const model = body.provider.models[0];
    assert.equal(model.contextSize, 262144, 'fallback katalog');
    assert.equal(model.maxOutput, 32768, 'fallback katalog');
  } finally {
    restore();
  }
});

test('Auto limit dimatikan mempertahankan context/max manual', async () => {
  const { env } = makeEnv();
  let fetched = 0;
  const restore = mockFetch(async () => {
    fetched++;
    return new Response('{}', { status: 200 });
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Manual',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'Custom',
          modelId: 'custom-model',
          contextSize: 64000,
          maxOutput: 4096,
          limitsAuto: false,
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    const model = body.provider.models[0];
    assert.equal(model.contextSize, 64000);
    assert.equal(model.maxOutput, 4096);
    assert.equal(model.limitsAuto, false);
    assert.equal(fetched, 0, 'model manual tidak memicu fetch metadata');
  } finally {
    restore();
  }
});

test('config aplikasi memuat model provider tanpa API key', async () => {
  const { store, env } = makeEnv();
  seedProvider(store);

  const res = await call(env, '/api/auth/config');
  const body = await res.json();
  const model = body.models.find(
    (m) => m.modelId === publicModelAlias(MODEL_ID));

  assert.equal(res.status, 200);
  assert.ok(model, 'model provider harus muncul di config');
  assert.equal(model.provider, 'external');
  assert.equal(model.contextSize, 262144);
  assert.equal(model.apiKey, undefined);
  assert.equal(JSON.stringify(model).includes('cfut_secret'), false);
});

test('createdAt model provider diisi saat simpan dan dipertahankan saat edit',
  async () => {
    const { store, env } = makeEnv();
    const restore = mockFetch(async () => new Response('{}', { status: 200 }));
    try {
      const payload = {
        name: 'Tanggal Provider',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'Model Satu',
          modelId: 'model-satu',
          contextSize: 16000,
          maxOutput: 2048,
          limitsAuto: false,
        }],
      };
      const first = await call(env, '/api/admin/api-providers', {
        method: 'POST',
        headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });
      assert.equal(first.status, 200);
      const firstModel = (await first.json()).provider.models[0];
      assert.ok(firstModel.createdAt > 0, 'createdAt terisi saat model ditambah');

      // Simpan ulang tanpa createdAt: tanggal lama tidak boleh hilang.
      const second = await call(env, '/api/admin/api-providers', {
        method: 'POST',
        headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          ...payload,
          id: (await (await call(env, '/api/admin/api-providers', {
            headers: { 'X-Admin-Key': ADMIN_KEY },
          })).json()).providers[0].id,
        }),
      });
      assert.equal(second.status, 200);
      const secondModel = (await second.json()).provider.models[0];
      assert.equal(secondModel.createdAt, firstModel.createdAt);

      // Config publik mengirim createdAt supaya app bisa menampilkan tanggal.
      const config = await (await call(env, '/api/auth/config')).json();
      const publicModel = config.models.find(
        (m) => m.name === 'Model Satu');
      assert.ok(publicModel, 'model tampil di config');
      assert.equal(publicModel.createdAt, firstModel.createdAt);
    } finally {
      restore();
    }
  });

test('gateway memproksi ke Cloudflare dan mengubah respons ke format OpenAI', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store);

  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      success: true,
      result: { response: 'Halo dari Kimi' },
      errors: [],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env);
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.choices[0].message.content, 'Halo dari Kimi');
    assert.ok(body.usage.completion_tokens > 0);
    // Upstream menerima Authorization Bearer API key provider.
    assert.equal(captured.url, CF_URL);
    assert.equal(captured.init.headers.get('Authorization'), 'Bearer cfut_secret');
    assert.equal(captured.init.headers.get('X-Secret-Key'), null);
    const sent = JSON.parse(captured.init.body);
    assert.equal(sent.model, '@cf/moonshotai/kimi-k2.7-code');
    assert.ok(sent.max_tokens > 0);
    assert.equal(sent.stream_options, undefined);
  } finally {
    restore();
  }
});

test('stream Cloudflare dikonversi menjadi delta OpenAI + usage', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store);

  const restore = mockFetch(async () => {
    const encoder = new TextEncoder();
    const stream = new ReadableStream({
      start(controller) {
        controller.enqueue(encoder.encode('data: {"response":"Ha"}\n\n'));
        controller.enqueue(encoder.encode('data: {"response":"lo"}\n\n'));
        controller.enqueue(encoder.encode('data: [DONE]\n\n'));
        controller.close();
      },
    });
    return new Response(stream, {
      status: 200,
      headers: { 'Content-Type': 'text/event-stream' },
    });
  });
  try {
    const res = await chat(env, { stream: true });
    const text = await res.text();
    assert.equal(res.status, 200);
    assert.match(text, /"delta":\{"content":"Ha"\}/);
    assert.match(text, /"delta":\{"content":"lo"\}/);
    assert.match(text, /data: \[DONE\]/);
    assert.match(text, /piercingblow_usage/);
    // Event usage harus datang setelah [DONE] (urutan yang dipakai app).
    assert.ok(text.indexOf('[DONE]') < text.indexOf('piercingblow_usage'));
  } finally {
    restore();
  }
});

test('provider OpenAI-compatible: URL dan respons diteruskan', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store, {
    baseUrl: 'https://api.example.com/v1',
    model: 'contoh-model',
    apiKey: 'sk-test',
  });

  let capturedUrl = '';
  const restore = mockFetch(async (url) => {
    capturedUrl = String(url);
    return new Response(JSON.stringify({
      id: 'chatcmpl-1',
      object: 'chat.completion',
      choices: [{
        index: 0,
        message: { role: 'assistant', content: 'OK' },
        finish_reason: 'stop',
      }],
      usage: { prompt_tokens: 3, completion_tokens: 1, total_tokens: 4 },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env);
    const body = await res.json();
    assert.equal(capturedUrl, 'https://api.example.com/v1/chat/completions');
    assert.equal(body.choices[0].message.content, 'OK');
  } finally {
    restore();
  }
});

test('gambar multimodal (image_url) diteruskan ke provider OpenAI-compatible',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedProvider(store, {
      baseUrl: 'https://api.example.com/v1',
      model: 'gemini-2.5-flash',
      apiKey: 'sk-test',
    });

    let captured = null;
    const restore = mockFetch(async (url, init) => {
      captured = JSON.parse(init.body);
      return new Response(JSON.stringify({
        choices: [{
          index: 0,
          message: { role: 'assistant', content: 'ada kucing oranye' },
        }],
        usage: { prompt_tokens: 10, completion_tokens: 3 },
      }), { status: 200, headers: { 'Content-Type': 'application/json' } });
    });
    try {
      const res = await chat(env, {
        messages: [{
          role: 'user',
          content: [
            { type: 'text', text: 'apa isi gambar ini?' },
            {
              type: 'image_url',
              image_url: {
                url: 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==',
              },
            },
          ],
        }],
      });
      assert.equal(res.status, 200);
      const userMessage = captured.messages.find((m) => m.role === 'user');
      const content = userMessage.content;
      assert.equal(content[1].type, 'image_url');
      assert.match(content[1].image_url.url, /^data:image\/png;base64,/);
    } finally {
      restore();
    }
  });

test('batas RPM tier free (default 15 per model) — reset periode', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store);
  // Admin menyimpan RPM per tier (default free 15 per model).
  store.set('config', JSON.stringify({ rpm: { free: 15 }, rpmResetDays: 1 }));

  const counter = { calls: 0 };
  const restore = okProviderFetch(counter);
  try {
    for (let i = 0; i < 15; i++) {
      const res = await chat(env);
      assert.equal(res.status, 200, `request ke-${i + 1} harus lolos`);
    }
    // RPM habis → 429 sampai periode reset (bukan reset langsung).
    const next = await chat(env);
    assert.equal(next.status, 429, 'RPM habis → ditolak 429');
    const body = await next.json();
    assert.match(String(body.error || ''), /RPM/);
    assert.equal(counter.calls, 15);
    const state = JSON.parse(store.get('rpm:u1'));
    assert.equal(state.models[publicModelAlias(MODEL_ID)], 15);
    assert.equal(state.period, new Date().toISOString().slice(0, 10));
  } finally {
    restore();
  }
});

test('batas RPM akun guest = 5 per model — reset periode', async () => {
  const { store, env } = makeEnv();
  store.set('session:' + SESSION, 'u1');
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'guest-user',
    tier: 'guest',
    status: 'active',
    tokenBalance: 10000000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  store.set('config', JSON.stringify({ rpm: { guest: 5 } }));
  seedProvider(store);

  const counter = { calls: 0 };
  const restore = okProviderFetch(counter);
  try {
    for (let i = 0; i < 5; i++) {
      const res = await chat(env, { model: MODEL_ID });
      assert.equal(res.status, 200, `request ke-${i + 1} harus lolos`);
    }
    const next = await chat(env, { model: MODEL_ID });
    assert.equal(next.status, 429, 'RPM guest habis → ditolak 429');
    assert.equal(counter.calls, 5);
    const state = JSON.parse(store.get('rpm:u1'));
    assert.equal(state.models[publicModelAlias(MODEL_ID)], 5);
  } finally {
    restore();
  }
});

test('RPM per model: tiap model punya jatah sendiri', async () => {
  const { store, env } = makeEnv();
  store.set('session:' + SESSION, 'u1');
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'user',
    tier: 'vip',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  store.set('api_providers', JSON.stringify([{
    id: 'cf-kimi',
    name: 'Kimi K2.7 (Cloudflare)',
    baseUrl: CF_URL,
    apiKey: 'cfut_secret',
    format: 'auto',
    contextSize: 262144,
    maxOutput: 8192,
    tierAccess: ['free', 'pro', 'vip'],
    pricing: {},
    enabled: true,
    models: [
      { key: 'm1', modelId: '@cf/moonshotai/kimi-k2.7-code', name: 'Kimi K2.7', pricing: {}, enabled: true },
      { key: 'm2', modelId: '@cf/moonshotai/kimi-k2.6-code', name: 'Kimi K2.6', pricing: {}, enabled: true },
    ],
  }]));
  store.set('config', JSON.stringify({
    rpm: { vip: 2, free: 15, pro: 45, guest: 5 },
    rpmResetDays: 1,
  }));

  const restore = mockFetch(async () => new Response(JSON.stringify({
    success: true,
    result: { response: 'ok' },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } }));
  try {
    let res = await chat(env, { model: 'api:cf-kimi:m1' });
    assert.equal(res.status, 200, 'pemakaian RPM model 1 #1 lolos');
    res = await chat(env, { model: 'api:cf-kimi:m1' });
    assert.equal(res.status, 200, 'pemakaian RPM model 1 #2 lolos');
    // Model berbeda → jatah RPM-nya sendiri, tidak ketimpa model 1.
    res = await chat(env, { model: 'api:cf-kimi:m2' });
    assert.equal(res.status, 200, 'pemakaian RPM model 2 lolos');
    // Ketiga pemakaian di model 1 → 429 (model 2 tetap punya jatah sendiri).
    res = await chat(env, { model: 'api:cf-kimi:m1' });
    assert.equal(res.status, 429, 'RPM model 1 habis → ditolak');
  } finally {
    restore();
  }
});

test('reset token hanya setelah jeda sejak kuota habis, tanpa menambah batas akun', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  const account = JSON.parse(store.get('account:u1'));
  account.tokenBalance = 100000;
  account.tokenUsed = 100000;
  store.set('account:u1', JSON.stringify(account));

  const res = await call(env, '/api/auth/me', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  // Jeda belum lewat: kuota belum di-reset, hanya dicatat waktunya habis.
  assert.equal(body.account.tokenUsed, 100000, 'token habis menunggu jeda');
  assert.ok(body.account.tokenExhaustedAt > 0, 'waktu habis tercatat');
  assert.equal(body.account.tokenBalance, 100000, 'batas akun tidak bertambah');
  const saved = JSON.parse(store.get('account:u1'));
  assert.equal(saved.tokenBalance, 100000);
  assert.equal(saved.tokenUsed, 100000);
  assert.ok(saved.tokenExhaustedAt > 0);

  // Setelah jeda lewat, auth/me mereset kuota tanpa menambah batas akun.
  saved.tokenExhaustedAt = Date.now() - 2 * 24 * 60 * 60 * 1000;
  saved.tokenResetDays = 1;
  store.set('account:u1', JSON.stringify(saved));

  const res2 = await call(env, '/api/auth/me', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const body2 = await res2.json();
  assert.equal(body2.account.tokenUsed, 0, 'jeda lewat direset');
  assert.equal(body2.account.tokenExhaustedAt, 0);
  assert.equal(body2.account.tokenBalance, 100000, 'batas akun tidak bertambah');
  const saved2 = JSON.parse(store.get('account:u1'));
  assert.equal(saved2.tokenUsed, 0);
  assert.equal(saved2.tokenBalance, 100000);
});

test('token yang belum habis tidak direset', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  const account = JSON.parse(store.get('account:u1'));
  account.tokenBalance = 100000;
  account.tokenUsed = 99999;
  store.set('account:u1', JSON.stringify(account));

  const res = await call(env, '/api/auth/me', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.account.tokenUsed, 99999);
  assert.equal(body.account.tokenBalance, 100000);
});

test('RPM akun VIP dari tier (2 per model) — limit tier', async () => {
  const { store, env } = makeEnv();
  store.set('session:' + SESSION, 'u1');
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'vip-user',
    tier: 'vip',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  store.set('api_providers', JSON.stringify([{
    id: 'cf-kimi',
    name: 'Kimi K2.7 (Cloudflare)',
    baseUrl: CF_URL,
    apiKey: 'cfut_secret',
    model: '@cf/moonshotai/kimi-k2.7-code',
    format: 'auto',
    contextSize: 262144,
    maxOutput: 8192,
    dailyRequestLimit: 0,
    tierAccess: ['free', 'pro', 'vip'],
    pricing: {},
    enabled: true,
  }]));
  store.set('config', JSON.stringify({ rpm: { vip: 2, free: 15, pro: 45, guest: 5 } }));

  const restore = mockFetch(async () => new Response(JSON.stringify({
    success: true,
    result: { response: 'ok' },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } }));
  try {
    let ok = await chat(env);
    assert.equal(ok.status, 200, 'RPM #1 vip lolos');
    ok = await chat(env);
    assert.equal(ok.status, 200, 'RPM #2 vip lolos');
    const next = await chat(env);
    assert.equal(next.status, 429, 'RPM vip habis → 429');
    const state = JSON.parse(store.get('rpm:u1'));
    assert.equal(state.models[publicModelAlias(MODEL_ID)], 2);
  } finally {
    restore();
  }
});

test('prompt melebihi context provider ditolak 413', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store, { contextSize: 100, maxOutput: 50 });

  const res = await chat(env, {
    messages: [{ role: 'user', content: 'x'.repeat(400) }],
  });
  const body = await res.json();
  assert.equal(res.status, 413);
  assert.match(body.error, /context/i);
  assert.ok(body.promptTokens > 100);
});

test('tes koneksi provider mengembalikan status upstream', async () => {
  const { store, env } = makeEnv();
  seedProvider(store);
  const restore = mockFetch(async () => new Response(
    JSON.stringify({ success: true, result: { response: 'pong' } }),
    { status: 200, headers: { 'Content-Type': 'application/json' } },
  ));
  try {
    const res = await call(env, '/api/admin/api-providers/test', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ id: PROVIDER_ID }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(body.ok, true);
    assert.equal(body.status, 200);
  } finally {
    restore();
  }
});

test('banyak model per provider: id unik, harga & context per model', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  store.set('api_providers', JSON.stringify([{
    id: 'cf',
    name: 'Cloudflare Workers AI',
    baseUrl: 'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run',
    apiKey: 'cfut_secret',
    format: 'auto',
    tierAccess: ['free', 'pro', 'vip'],
    enabled: true,
    models: [
      {
        key: 'kimi',
        modelId: '@cf/moonshotai/kimi-k2.7-code',
        name: 'Kimi K2.7 Code',
        contextSize: 131072,
        maxOutput: 4096,
        dailyRequestLimit: 5,
        pricing: { inputPer1M: 2, outputPer1M: 4 },
        enabled: true,
      },
      {
        key: 'llama',
        modelId: '@cf/meta/llama-3.1-8b-instruct',
        name: 'Llama 3.1 8B',
        contextSize: 8192,
        maxOutput: 1024,
        pricing: { inputPerReq: 0.01, outputPerReq: 0.02 },
        enabled: false,
      },
    ],
  }]));

  const config = await (await call(env, '/api/auth/config')).json();
  const kimi = config.models.find(
    (m) => m.modelId === publicModelAlias('api:cf:kimi'));
  const llama = config.models.find(
    (m) => m.modelId === publicModelAlias('api:cf:llama'));

  assert.ok(kimi, 'model pertama memakai id api:<provider>:<key>');
  assert.equal(kimi.name, 'Kimi K2.7 Code');
  // Nama provider tidak boleh tampil ke user.
  assert.equal(kimi.serverName, 'AI API');
  assert.equal(JSON.stringify(kimi).includes('Cloudflare Workers AI'), false);
  assert.equal(kimi.contextSize, 131072);
  assert.equal(kimi.dailyRequestLimit, 5);
  assert.equal(llama, undefined, 'model yang dimatikan tidak tampil');

  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      success: true,
      result: { response: 'ok' },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, { model: 'api:cf:kimi' });
    assert.equal(res.status, 200);
    // Base URL /ai/run + model ID ditempel otomatis.
    assert.equal(
      captured.url,
      'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run/@cf/moonshotai/kimi-k2.7-code',
    );
    assert.equal(JSON.parse(captured.init.body).model,
      '@cf/moonshotai/kimi-k2.7-code');

    const blocked = await chat(env, { model: 'api:cf:llama' });
    assert.equal(blocked.status, 403, 'model nonaktif ditolak gateway');
  } finally {
    restore();
  }
});

test('harga per model provider dipakai untuk tagihan kredit', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  store.set('api_providers', JSON.stringify([{
    id: 'paid',
    name: 'Paid Provider',
    baseUrl: 'https://api.example.com/v1',
    apiKey: 'sk-test',
    format: 'openai',
    tierAccess: ['pro'],
    enabled: true,
    models: [{
      key: 'm',
      modelId: 'paid-model',
      name: 'Paid Model',
      contextSize: 4096,
      maxOutput: 512,
      pricing: { inputPerReq: 0.5, outputPerReq: 0.5 },
      enabled: true,
    }],
  }]));
  // Akun pro dengan kredit pas untuk satu request.
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'pro',
    tier: 'pro',
    status: 'active',
    tokenBalance: 1000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  const restore = mockFetch(async () => new Response(JSON.stringify({
    success: true,
    result: { response: 'halo' },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } }));
  try {
    // Harga per request 1.0 > saldo 1? Saldo 1 cukup (tidak boleh minus),
    // lalu saldo turun.
    const first = await chat(env, { model: 'api:paid:m' });
    assert.equal(first.status, 200);
    const account = JSON.parse(store.get('account:u1'));
    assert.ok(Number(account.creditBalance) < 1, 'kredit terpotong');
    const second = await chat(env, { model: 'api:paid:m' });
    assert.equal(second.status, 402, 'saldo habis ditolak');
  } finally {
    restore();
  }
});

// -- Cloudflare REST universal + Anthropic -------------------------------
// Endpoint baru Cloudflare: POST /ai/run dengan body { model, input }.
// Model pihak ketiga memakai nama `openai/...`, `anthropic/...`, dst.

function seedCloudProvider(store, provider) {
  store.set('api_providers', JSON.stringify([{
    id: 'cf',
    name: 'Cloudflare',
    apiKey: 'cfut_secret',
    format: 'auto',
    tierAccess: ['free', 'pro', 'vip'],
    enabled: true,
    ...provider,
  }]));
}

test('Cloudflare /ai/run: model pihak ketiga memakai envelope model+input', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    baseUrl: 'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run',
    gatewayId: 'default',
    models: [{
      key: 'gpt41',
      modelId: 'openai/gpt-4.1',
      name: 'GPT 4.1',
      contextSize: 128000,
      maxOutput: 1024,
      pricing: {},
      enabled: true,
    }],
  });

  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      success: true,
      result: {
        id: 'chatcmpl-x',
        choices: [{
          index: 0,
          message: { role: 'assistant', content: 'Halo GPT' },
          finish_reason: 'stop',
        }],
        usage: { prompt_tokens: 11, completion_tokens: 3 },
      },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, { model: 'api:cf:gpt41' });
    const body = await res.json();
    assert.equal(res.status, 200);
    // Base URL /ai/run dipanggil apa adanya (bukan ditambah nama model).
    assert.equal(captured.url,
      'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run');
    const sent = JSON.parse(captured.init.body);
    assert.equal(sent.model, 'openai/gpt-4.1');
    assert.equal(sent.messages, undefined, 'universal memakai input, bukan messages');
    assert.equal(sent.input.messages[0].content, 'halo');
    assert.ok(sent.input.max_tokens > 0);
    assert.equal(captured.init.headers.get('cf-aig-gateway-id'), 'default');
    // Respons { result: {...OpenAI...} } dirapikan ke chat.completion.
    assert.equal(body.choices[0].message.content, 'Halo GPT');
    assert.equal(body.usage.prompt_tokens, 11);
    assert.equal(body.usage.completion_tokens, 3);
  } finally {
    restore();
  }
});

test('Cloudflare universal: model @cf/ otomatis memakai gateway default', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    baseUrl: 'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run',
    format: 'cloudflare-universal',
    models: [{
      key: 'llama',
      modelId: '@cf/meta/llama-3.1-8b-instruct',
      name: 'Llama 3.1 8B',
      contextSize: 8192,
      maxOutput: 512,
      pricing: {},
      enabled: true,
    }],
  });

  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      success: true,
      result: { response: 'ok universal' },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, { model: 'api:cf:llama' });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(captured.url,
      'https://api.cloudflare.com/client/v4/accounts/acc123/ai/run');
    assert.equal(captured.init.headers.get('cf-aig-gateway-id'), 'default');
    const sent = JSON.parse(captured.init.body);
    assert.equal(sent.model, '@cf/meta/llama-3.1-8b-instruct');
    assert.ok(Array.isArray(sent.input.messages));
    assert.equal(body.choices[0].message.content, 'ok universal');
  } finally {
    restore();
  }
});

test('Anthropic native: body, header, dan respons dikonversi ke OpenAI', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    id: 'claude',
    name: 'Anthropic',
    baseUrl: 'https://api.anthropic.com/v1',
    apiKey: 'sk-ant-secret',
    models: [{
      key: 'sonnet',
      modelId: 'claude-sonnet-4-20250514',
      name: 'Claude Sonnet 4',
      contextSize: 200000,
      maxOutput: 4096,
      pricing: {},
      enabled: true,
    }],
  });

  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      id: 'msg_1',
      type: 'message',
      role: 'assistant',
      content: [{ type: 'text', text: 'Halo Claude' }],
      usage: { input_tokens: 9, output_tokens: 4 },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, {
      model: 'api:claude:sonnet',
      messages: [
        { role: 'system', content: 'Kamu asisten ringkas.' },
        { role: 'user', content: 'halo' },
      ],
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(captured.url, 'https://api.anthropic.com/v1/messages');
    assert.equal(captured.init.headers.get('x-api-key'), 'sk-ant-secret');
    assert.equal(captured.init.headers.get('anthropic-version'), '2023-06-01');
    assert.equal(captured.init.headers.get('Authorization'), null);
    const sent = JSON.parse(captured.init.body);
    assert.equal(sent.model, 'claude-sonnet-4-20250514');
    assert.match(sent.system, /Kamu asisten ringkas/);
    assert.equal(sent.messages.length, 1);
    assert.ok(sent.max_tokens > 0);
    assert.equal(body.choices[0].message.content, 'Halo Claude');
    assert.equal(body.usage.prompt_tokens, 9);
    assert.equal(body.usage.completion_tokens, 4);
  } finally {
    restore();
  }
});

test('Google Gemini (v1beta): body, header & respons dikonversi ke OpenAI', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    id: 'gemini',
    name: 'Google Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    apiKey: 'AIza-test',
    models: [{
      key: 'hydrogen',
      modelId: 'gemini-4-hydrogen',
      name: 'Gemini 4 Hydrogen',
      contextSize: 1048576,
      maxOutput: 65536,
      pricing: {},
      enabled: true,
    }],
  });

  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      candidates: [{
        content: { parts: [{ text: 'Halo dari Gemini 4 Hydrogen' }] },
        finishReason: 'STOP',
      }],
      usageMetadata: {
        promptTokenCount: 13,
        candidatesTokenCount: 7,
        totalTokenCount: 20,
      },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, {
      model: 'api:gemini:hydrogen',
      messages: [
        { role: 'system', content: 'Kamu asisten ringkas.' },
        { role: 'user', content: 'halo' },
      ],
    });
    const body = await res.json();
    assert.equal(res.status, 200, `status ${res.status}`);
    assert.equal(
      captured.url,
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-4-hydrogen:generateContent',
    );
    assert.equal(captured.init.headers.get('x-goog-api-key'), 'AIza-test');
    assert.equal(captured.init.headers.get('Authorization'), null);
    const sent = JSON.parse(captured.init.body);
    assert.match(sent.systemInstruction.parts[0].text, /Kamu asisten ringkas/);
    // Gemini harus diberi instruksi ekstra supaya tidak cuma balas link.
    assert.match(sent.systemInstruction.parts[0].text, /JANGAN hanya/);
    assert.equal(sent.contents[0].role, 'user');
    assert.equal(sent.contents[0].parts[0].text, 'halo');
    assert.ok(sent.generationConfig.maxOutputTokens > 0);
    assert.ok(sent.tools && sent.tools[0].google_search,
      'Gemini memakai native Google Search grounding');
    assert.equal(body.choices[0].message.content, 'Halo dari Gemini 4 Hydrogen');
    assert.equal(body.usage.prompt_tokens, 13);
    assert.equal(body.usage.completion_tokens, 7);
  } finally {
    restore();
  }
});

test('Gemini 2.5: thinking budget dibatasi supaya jawaban tidak cuma link',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedCloudProvider(store, {
      id: 'gemini25',
      name: 'Gemini 2.5',
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
      apiKey: 'AIza-test',
      models: [{
        key: 'flash',
        modelId: 'gemini-2.5-flash',
        name: 'Gemini 2.5 Flash',
        contextSize: 1048576,
        maxOutput: 65536,
        pricing: {},
        enabled: true,
      }],
    });
    let sent = null;
    const restore = mockFetch(async (_url, init) => {
      sent = JSON.parse(init.body);
      return new Response(JSON.stringify({
        candidates: [{ content: { parts: [{ text: 'Jawaban lengkap.' }] },
          finishReason: 'STOP' }],
      }), { status: 200, headers: { 'Content-Type': 'application/json' } });
    });
    try {
      const res = await chat(env, {
        model: 'api:gemini25:flash',
        messages: [{ role: 'user', content: 'halo' }],
      });
      assert.equal(res.status, 200);
      assert.equal(sent.generationConfig.thinkingConfig.thinkingBudget, 2048);
    } finally {
      restore();
    }
  });

test('Google Gemini (v1beta) stream: SSE dinormalisasi ke delta OpenAI', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    id: 'gemini',
    name: 'Google Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
    apiKey: 'AIza-test',
    models: [{
      key: 'hydrogen',
      modelId: 'gemini-4-hydrogen',
      name: 'Gemini 4 Hydrogen',
      contextSize: 1048576,
      maxOutput: 65536,
      pricing: {},
      enabled: true,
    }],
  });

  const encoder = new TextEncoder();
  const sse =
    'data: {"candidates":[{"content":{"parts":[{"text":"Halo"}]}}]}\n\n' +
    'data: {"candidates":[{"content":{"parts":[{"text":" Gemini"}]}}]}\n\n' +
    'data: {"candidates":[{"content":{"parts":[{"text":"!"}]},"finishReason":"STOP"}],"usageMetadata":{"promptTokenCount":11,"candidatesTokenCount":3,"totalTokenCount":14}}\n\n' +
    'data: [DONE]\n\n';
  let capturedUrl = '';
  const restore = mockFetch(async (url) => {
    capturedUrl = String(url);
    return new Response(encoder.encode(sse), {
      status: 200,
      headers: { 'Content-Type': 'text/event-stream' },
    });
  });
  try {
    const res = await chat(env, { model: 'api:gemini:hydrogen', stream: true });
    const text = await res.text();
    assert.equal(res.status, 200, `status ${res.status}`);
    assert.match(capturedUrl, /:streamGenerateContent\?alt=sse$/);
    assert.match(text, /"delta":\{"content":"Halo"/);
    assert.match(text, /"delta":\{"content":" Gemini"/);
    assert.match(text, /"delta":\{"content":"!"/);
    assert.match(text, /data: \[DONE\]/);
  } finally {
    restore();
  }
});

test('Gemini groundingChunk diteruskan sebagai event sitasi ke Flutter',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedCloudProvider(store, {
      id: 'gemini',
      name: 'Google Gemini',
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
      apiKey: 'AIza-test',
      models: [{
        key: 'flash', modelId: 'gemini-2.5-flash', name: 'Gemini 2.5 Flash',
        contextSize: 1048576, maxOutput: 65536, pricing: {}, enabled: true,
      }],
    });
    const encoder = new TextEncoder();
    const chunk = {
      candidates: [{
        content: { parts: [{ text: 'Jawaban' }] },
        groundingMetadata: {
          groundingChunks: [{
            web: { title: 'Sumber A', uri: 'https://a.example.com/x' },
          }],
        },
      }],
    };
    const sse = 'data: ' + JSON.stringify(chunk) + '\n\ndata: [DONE]\n\n';
    const restore = mockFetch(async () => new Response(encoder.encode(sse), {
      status: 200,
      headers: { 'Content-Type': 'text/event-stream' },
    }));
    try {
      const res = await chat(env, { model: 'api:gemini:flash', stream: true });
      const text = await res.text();
      assert.equal(res.status, 200);
      assert.match(text, /piercingblow_citations/);
      assert.match(text, /a\.example\.com/);
      assert.match(text, /"engine":"gemini"/);
    } finally {
      restore();
    }
  });

test('Cloudflare /ai/v1 + model anthropic memakai Bearer dan /ai/v1/messages', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    baseUrl: 'https://api.cloudflare.com/client/v4/accounts/acc123/ai/v1',
    models: [{
      key: 'claude',
      modelId: 'anthropic/claude-sonnet-4',
      name: 'Claude Sonnet 4',
      contextSize: 200000,
      maxOutput: 2048,
      pricing: {},
      enabled: true,
    }],
  });
  let captured = null;
  const restore = mockFetch(async (url, init) => {
    captured = { url: String(url), init };
    return new Response(JSON.stringify({
      content: [{ type: 'text', text: 'via cloudflare' }],
      usage: { input_tokens: 5, output_tokens: 2 },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, { model: 'api:cf:claude' });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.equal(captured.url,
      'https://api.cloudflare.com/client/v4/accounts/acc123/ai/v1/messages');
    assert.equal(captured.init.headers.get('Authorization'), 'Bearer cfut_secret');
    assert.equal(captured.init.headers.get('x-api-key'), null);
    assert.equal(body.choices[0].message.content, 'via cloudflare');
  } finally {
    restore();
  }
});

test('stream Anthropic dikonversi menjadi delta OpenAI + usage', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedCloudProvider(store, {
    id: 'claude',
    baseUrl: 'https://api.anthropic.com/v1',
    apiKey: 'sk-ant-secret',
    models: [{
      key: 'sonnet',
      modelId: 'claude-sonnet-4-20250514',
      name: 'Claude Sonnet 4',
      contextSize: 200000,
      maxOutput: 2048,
      pricing: {},
      enabled: true,
    }],
  });

  const events = [
    'data: {"type":"message_start","message":{"usage":{"input_tokens":12,"output_tokens":1}}}',
    'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Ha"}}',
    'data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"lo"}}',
    'data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":5}}',
    'data: [DONE]',
  ];
  const restore = mockFetch(async () => {
    const encoder = new TextEncoder();
    const stream = new ReadableStream({
      start(controller) {
        for (const line of events) {
          controller.enqueue(encoder.encode(line + '\n\n'));
        }
        controller.close();
      },
    });
    return new Response(stream, {
      status: 200,
      headers: { 'Content-Type': 'text/event-stream' },
    });
  });
  try {
    const res = await chat(env, { model: 'api:claude:sonnet', stream: true });
    const text = await res.text();
    assert.equal(res.status, 200);
    assert.match(text, /"delta":\{"content":"Ha"\}/);
    assert.match(text, /"delta":\{"content":"lo"\}/);
    assert.match(text, /data: \[DONE\]/);
    assert.match(text, /"prompt_tokens":12/);
    assert.match(text, /"completion_tokens":5/);
    assert.ok(text.indexOf('[DONE]') < text.indexOf('piercingblow_usage'));
  } finally {
    restore();
  }
});

test('stream Cloudflare yang dibungkus result tetap jadi delta OpenAI', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store);

  const restore = mockFetch(async () => {
    const encoder = new TextEncoder();
    const stream = new ReadableStream({
      start(controller) {
        // Workers AI baru membungkus chunk OpenAI di `result`.
        controller.enqueue(encoder.encode(
          'data: {"result":{"choices":[{"index":0,"delta":{"content":"Ha"}}]}}\n\n'));
        controller.enqueue(encoder.encode(
          'data: {"result":{"choices":[{"index":0,"delta":{"content":"lo"}}]}}\n\n'));
        controller.enqueue(encoder.encode('data: [DONE]\n\n'));
        controller.close();
      },
    });
    return new Response(stream, {
      status: 200,
      headers: { 'Content-Type': 'text/event-stream' },
    });
  });
  try {
    const res = await chat(env, { stream: true });
    const text = await res.text();
    assert.equal(res.status, 200);
    assert.match(text, /"delta":\{"content":"Ha"\}/);
    assert.match(text, /"delta":\{"content":"lo"\}/);
    assert.doesNotMatch(text, /"result"/);
    assert.match(text, /data: \[DONE\]/);
  } finally {
    restore();
  }
});

// ── Kuota RPM per model + grafik cache per model ───────────────────────────

function okProviderFetch(counter) {
  return mockFetch(async () => {
    if (counter) counter.calls++;
    return new Response(JSON.stringify({
      success: true,
      result: { response: 'ok' },
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
}

test('model Local AI (server) tetap memakai kuota RPM per model', async () => {
  const { store, env } = makeEnv();
  store.set('session:' + SESSION, 'u1');
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'user',
    tier: 'pro',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  store.set('mgr_servers', JSON.stringify([
    { id: 'server-1', name: 'VPS 1', enabled: true, baseUrl: 'http://127.0.0.1:8080' },
  ]));
  store.set('server_models', JSON.stringify([{
    modelId: 'qwen-3b:qwen2.5-coder-3b:pro',
    backendModelId: 'qwen2.5-coder-3b',
    name: 'Qwen 3B',
    serverId: 'server-1',
    tierAccess: ['pro', 'vip'],
    pricing: { inputPerReq: 0 },
    active: true,
  }]));
  store.set('config', JSON.stringify({ rpm: { pro: 3 }, rpmResetDays: 1 }));

  const restore = okProviderFetch();
  try {
    for (let i = 0; i < 3; i++) {
      const res = await chat(env, { model: 'qwen-3b:qwen2.5-coder-3b:pro' });
      assert.equal(res.status, 200, `request ke-${i + 1} harus lolos`);
    }
    // Jatah RPM pro (3) habis → 429.
    const next = await chat(env, { model: 'qwen-3b:qwen2.5-coder-3b:pro' });
    assert.equal(next.status, 429, 'RPM pro habis → 429');
    const state = JSON.parse(store.get('rpm:u1'));
    assert.equal(state.models[publicModelAlias('qwen-3b:qwen2.5-coder-3b:pro')], 3);
  } finally {
    restore();
  }
});

test('endpoint request-quota mengembalikan sisa RPM per model', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store, { dailyRequestLimit: 5 });

  const restore = okProviderFetch();
  try {
    await chat(env);
    await chat(env);
  } finally {
    restore();
  }

  const res = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.limit, 15, 'akun free default 15 RPM per model');
  const alias = publicModelAlias(MODEL_ID);
  assert.equal(body.models[alias].used, 2);
  assert.equal(body.models[alias].remaining, 13);
  assert.equal(body.resetDays, 1);
  assert.equal(body.date, new Date().toISOString().slice(0, 10));
  assert.ok(body.resetAt > Date.now());
  assert.equal(String(body.tier || '').toLowerCase(), 'free');
});

test('request-quota menolak request tanpa sesi/API key', async () => {
  const { env } = makeEnv();
  const res = await call(env, '/api/auth/request-quota');
  assert.equal(res.status, 401);
});

test('statistik cache per model memuat grafik 24 jam', async () => {
  const { store, env } = makeEnv();
  const hourKey = new Date().toISOString().slice(0, 13);
  store.set('model_stats', JSON.stringify({
    [MODEL_ID]: {
      requests: 3,
      hits: 2,
      misses: 1,
      promptTokens: 30,
      cachedTokens: 20,
      completionTokens: 5,
      tokensPerSec: 12,
      lastUsedAt: Date.now(),
      hours: { [hourKey]: { hits: 2, misses: 1 } },
    },
  }));

  const res = await call(env, '/api/auth/cache-stats');
  const body = await res.json();
  const row = body.models.find((m) => m.modelId === MODEL_ID);
  assert.ok(row, 'baris statistik model harus ada');
  assert.equal(row.hours.length, 24);
  const current = row.hours[row.hours.length - 1];
  assert.equal(current.hits, 2);
  assert.equal(current.misses, 1);
  assert.equal(current.hitRate, 66.7);
  // Bucket lama tetap kosong (grafik tidak bolong).
  assert.equal(row.hours[0].hits, 0);
});

test('token cache provider dicatat untuk grafik per model', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedProvider(store);

  const restore = mockFetch(async () => new Response(JSON.stringify({
    choices: [{
      index: 0,
      message: { role: 'assistant', content: 'hi' },
      finish_reason: 'stop',
    }],
    usage: {
      prompt_tokens: 10,
      completion_tokens: 2,
      prompt_tokens_details: { cached_tokens: 6 },
    },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } }));
  try {
    const res = await chat(env);
    assert.equal(res.status, 200);
  } finally {
    restore();
  }

  const stats = JSON.parse(store.get('model_stats'));
  const entry = stats[publicModelAlias(MODEL_ID)];
  assert.equal(entry.cachedTokens, 6);
  assert.equal(entry.hits, 1);
  assert.equal(entry.misses, 0);
  const hourKey = new Date().toISOString().slice(0, 13);
  assert.equal(entry.hours[hourKey].hits, 1);
});


test('model dengan RPM dimatikan admin TIDAK memotong RPM akun', async () => {
  const { store, env } = makeEnv();
  seedAccount(store); // tier free, jatah RPM 15/model (default)
  // Admin mematikan RPM untuk model ini di dashboard.
  store.set('config', JSON.stringify({ rpm: { free: 2 }, rpmResetDays: 1 }));
  seedProvider(store, {
    models: [{
      key: 'kimi-free',
      modelId: '@cf/moonshotai/kimi-k2.7-code',
      name: 'Kimi Free',
      rpmEnabled: false,
      enabled: true,
    }],
  });

  const counter = { calls: 0 };
  const restore = okProviderFetch(counter);
  try {
    for (let i = 0; i < 5; i++) {
      const res = await chat(env, { model: 'api:cf-kimi:kimi-free' });
      assert.equal(res.status, 200,
        'request ke-' + (i + 1) + ' harus lolos meski RPM dimatikan');
    }
  } finally {
    restore();
  }
  assert.equal(counter.calls, 5);
  assert.equal(store.has('rpm:u1'), false,
    'counter RPM tidak boleh dipakai untuk model bebas RPM');
});

test('config publik mengirim flag rpmEnabled ke aplikasi (provider + server model)', async () => {
  const { store, env } = makeEnv();
  store.set('session:' + SESSION, 'u1');
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'user',
    tier: 'pro',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
  }));
  seedProvider(store, {
    models: [{
      key: 'kimi-free',
      modelId: '@cf/moonshotai/kimi-k2.7-code',
      name: 'Kimi Free',
      rpmEnabled: false,
      enabled: true,
    }],
  });
  store.set('mgr_servers', JSON.stringify([
    { id: 'server-1', name: 'VPS 1', enabled: true, baseUrl: 'http://127.0.0.1:8080' },
  ]));
  store.set('server_models', JSON.stringify([{
    modelId: 'qwen-3b:qwen2.5-coder-3b:pro',
    backendModelId: 'qwen2.5-coder-3b',
    name: 'Qwen 3B',
    serverId: 'server-1',
    tierAccess: ['pro', 'vip'],
    pricing: { inputPerReq: 0 },
    rpmEnabled: false,
    active: true,
  }]));

  const res = await call(env, '/api/auth/config');
  assert.equal(res.status, 200);
  const body = await res.json();
  const providerModel = body.models.find(
    (m) => m.modelId === publicModelAlias('api:cf-kimi:kimi-free'));
  const serverModel = body.models.find(
    (m) => m.modelId === publicModelAlias('qwen-3b:qwen2.5-coder-3b:pro'));
  assert.ok(providerModel, 'model provider tampil di config');
  assert.ok(serverModel, 'model server tampil di config');
  assert.equal(providerModel.rpmEnabled, false, 'flag rpmEnabled provider ikut');
  assert.equal(serverModel.rpmEnabled, false, 'flag rpmEnabled server ikut');
});

test('Auto-deteksi kemampuan dari metadata provider (output_modalities)', async () => {
  const { env } = makeEnv();
  const restore = mockFetch(async (url) => {
    assert.match(String(url), /\/models$/);
    return new Response(JSON.stringify({
      data: [
        {
          id: 'openai/sora-2',
          context_length: 128000,
          max_completion_tokens: 16384,
          architecture: { input_modalities: ['text'], output_modalities: ['video'] },
        },
      ],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Video Provider',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'Sora 2',
          modelId: 'openai/sora-2',
          contextSize: 0,
          maxOutput: 0,
          limitsAuto: true,
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.deepEqual(body.provider.models[0].capabilities, ['video'],
      'kemampuan dari output_modalities provider');
    assert.equal(body.provider.models[0].capabilitiesAuto, true);
  } finally {
    restore();
  }
});

test('Auto-deteksi kemampuan dari nama model (tanpa metadata)', async () => {
  const { env } = makeEnv();
  const restore = mockFetch(async () => {
    throw new Error('provider offline');
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Image Provider',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'Recraft V4',
          modelId: 'recraft-v4-1-flash-v2-free',
          contextSize: 0,
          maxOutput: 0,
          limitsAuto: true,
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.deepEqual(body.provider.models[0].capabilities, ['image'],
      'kemampuan recraft terdeteksi dari nama');
  } finally {
    restore();
  }
});

test('Kemampuan yang diset admin tidak ditimpa auto-deteksi', async () => {
  const { env } = makeEnv();
  const restore = mockFetch(async (url) => {
    assert.match(String(url), /\/models$/);
    return new Response(JSON.stringify({
      data: [{
        id: 'some-model',
        context_length: 128000,
        max_completion_tokens: 16384,
        architecture: { output_modalities: ['video'] },
      }],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Manual Caps',
        baseUrl: 'https://api.example.com/v1',
        apiKey: 'sk-test',
        format: 'openai',
        models: [{
          name: 'Model Tools',
          modelId: 'some-model',
          contextSize: 0,
          maxOutput: 0,
          limitsAuto: true,
          capabilities: ['tools'],
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.deepEqual(body.provider.models[0].capabilities, ['tools'],
      'kemampuan manual admin dipertahankan');
    assert.equal(body.provider.models[0].capabilitiesAuto, false);
  } finally {
    restore();
  }
});

test('Hydrogen terdeteksi teks + gambar + video', async () => {
  const { env } = makeEnv();
  const restore = mockFetch(async () => {
    throw new Error('metadata unavailable');
  });
  try {
    const res = await call(env, '/api/admin/api-providers', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        name: 'Gemini',
        baseUrl: 'https://generativelanguage.googleapis.com/v1beta',
        apiKey: 'AIza-test',
        format: 'google',
        models: [{
          name: 'Gemini 4 Hydrogen',
          modelId: 'gemini-4-hydrogen',
          contextSize: 1048576,
          maxOutput: 65536,
          limitsAuto: true,
        }],
      }),
    });
    const body = await res.json();
    assert.equal(res.status, 200);
    assert.deepEqual(body.provider.models[0].capabilities, ['text', 'image', 'video']);
  } finally {
    restore();
  }
});
