// Test vendor/perusahaan model (logo di aplikasi) + kemampuan terdeteksi
// otomatis — admin tidak perlu (dan tidak bisa) mencentang manual.
//
// "seed" = model provider API (Cloudflare/OpenAI-compatible, lewat form
// Provider API di dashboard). Server models = Local AI VPS. Keduanya harus:
//   - vendor tersimpan (eksplisit dari dropdown, atau 'auto' dari nama);
//   - kemampuan (capabilities) diisi dari metadata/nama model sendiri.
// Jalankan: node --test proxy/vendor.test.mjs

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

function adminPost(env, path, body) {
  return call(env, path, {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

const deepSeekProvider = {
  name: 'DeepSeek',
  baseUrl: 'https://api.deepseek.com/v1',
  apiKey: 'sk-deepseek',
  format: 'openai',
  tierAccess: ['free', 'pro', 'vip'],
  models: [
    {
      name: 'DeepSeek R1',
      modelId: 'deepseek/deepseek-r1',
      contextSize: 65536,
      maxOutput: 8192,
      pricing: {},
      rpmEnabled: true,
      enabled: true,
      // Tidak ada field capabilities/vendor — harus terdeteksi otomatis.
    },
  ],
};

test('provider API: vendor & kemampuan terdeteksi dari nama model', async () => {
  const { store, env } = makeEnv();

  const res = await adminPost(env, '/api/admin/api-providers', deepSeekProvider);
  const body = await res.json();
  assert.equal(res.status, 200);
  const model = body.provider.models[0];
  assert.equal(model.vendor, 'deepseek', 'vendor dari nama model');
  assert.deepEqual(model.capabilities, ['text'], 'r1 = teks');

  // Terbit ke config publik yang dipakai aplikasi (logo di Model List).
  const pub = await (await call(env, '/api/auth/config')).json();
  const entry = (pub.models || []).find((m) => m.vendor === 'deepseek');
  assert.ok(entry, 'entri deepseek ada di config publik');
  assert.equal(entry.vendor, 'deepseek');
});

test('provider API: vendor eksplisit dari dropdown menang', async () => {
  const { store, env } = makeEnv();

  const res = await adminPost(env, '/api/admin/api-providers', {
    ...deepSeekProvider,
    models: [{
      ...deepSeekProvider.models[0],
      vendor: 'openai', // admin memilih OpenAI di dropdown
      name: 'Custom GPT',
      modelId: 'internal-x-model',
    }],
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.provider.models[0].vendor, 'openai',
    'pilihan eksplisit admin dipertahankan');

  const pub = await (await call(env, '/api/auth/config')).json();
  const entry = (pub.models || []).find((m) => m.name === 'Custom GPT');
  assert.ok(entry);
  assert.equal(entry.vendor, 'openai');
});

test('provider API: kemampuan multimodal terdeteksi (flux = gambar)', async () => {
  const { store, env } = makeEnv();

  const res = await adminPost(env, '/api/admin/api-providers', {
    ...deepSeekProvider,
    name: 'Image House',
    models: [{
      name: 'FLUX.1 Schnell',
      modelId: 'black-forest-labs/flux-schnell',
      pricing: {},
      rpmEnabled: true,
      enabled: true,
    }],
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.deepEqual(body.provider.models[0].capabilities, ['image'],
    'flux terdeteksi sebagai gambar');

  const pub = await (await call(env, '/api/auth/config')).json();
  const entry = (pub.models || [])
    .find((m) => m.name === 'FLUX.1 Schnell');
  assert.ok(entry, 'flux masuk config publik');
  assert.deepEqual(entry.capabilities, ['image']);
});

test('provider API: transisi multimodal terdeteksi dari nama model', async () => {
  const { env } = makeEnv();

  const res = await adminPost(env, '/api/admin/api-providers', {
    ...deepSeekProvider,
    name: 'Transition House',
    models: [
      { name: 'SDXL Turbo Text-to-Image', modelId: 'sdxl-turbo', pricing: {},
        rpmEnabled: true, enabled: true },
      { name: 'Sora Image-to-Video', modelId: 'sora-i2v', pricing: {},
        rpmEnabled: true, enabled: true },
      { name: 'Whisper Text-to-Voice', modelId: 'whisper-tts', pricing: {},
        rpmEnabled: true, enabled: true },
    ],
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  const caps = Object.fromEntries(
    body.provider.models.map((m) => [m.name, m.capabilities]));
  assert.deepEqual(caps['SDXL Turbo Text-to-Image'],
    ['image', 'text-to-image']);
  assert.deepEqual(caps['Sora Image-to-Video'],
    ['video', 'image-to-video']);
  assert.deepEqual(caps['Whisper Text-to-Voice'],
    ['audio', 'text-to-voice']);
});

test('server models: vendor & vision terdeteksi saat admin menyimpan', async () => {
  const { store, env } = makeEnv();
  store.set('mgr_servers', JSON.stringify([
    { id: 'server-1', name: 'VPS 1', enabled: true },
  ]));

  const res = await adminPost(env, '/api/admin/server-models', {
    modelId: 'qwen2.5-vl-7b-instruct',
    backendModelId: 'qwen2.5-vl-7b-instruct',
    daemonId: 'd1',
    name: 'Qwen2.5 VL 7B',
    serverId: 'server-1',
    apiUrl: 'http://127.0.0.1:8080',
    contextSize: 32768,
    maxOutput: 4096,
    tierAccess: ['free', 'pro', 'vip'],
    pricing: {},
    // Tidak mengirim capabilities/vendor — harus terdeteksi otomatis.
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.model.vendor, 'qwen');
  assert.deepEqual(body.model.capabilities, ['text', 'vision']);
  assert.equal(body.model.capabilitiesAuto, true);

  const pub = await (await call(env, '/api/auth/config')).json();
  const entry = (pub.models || [])
    .find((m) => m.backendModelId === 'qwen2.5-vl-7b-instruct');
  assert.ok(entry, 'model server masuk config publik');
  assert.equal(entry.vendor, 'qwen');
  assert.deepEqual(entry.capabilities, ['text', 'vision']);
});

test("server models: admin 'auto' di-resolve dari nama model", async () => {
  const { store, env } = makeEnv();

  const res = await adminPost(env, '/api/admin/server-models', {
    modelId: 'server1/minimax-m2-text',
    backendModelId: 'minimax-m2-text',
    daemonId: '',
    name: 'MiniMax M2',
    serverId: 'server-1',
    apiUrl: 'http://127.0.0.1:8080',
    tierAccess: ['free'],
    pricing: {},
    vendor: 'auto',
  });
  const body = await res.json();
  assert.equal(res.status, 200);
  assert.equal(body.model.vendor, 'minimax');
});
