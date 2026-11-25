// Skill per-model dari file Markdown (admin only, mode UPLOAD otomatis).
//
// Yang diuji:
// 1. Admin upload MD → kategori dibaca SERVER dari nama file/folder.
// 2. File SKILL.md generik (Claude-BugHunter) → kategori claude.
// 3. Skill lama tidak ditimpa; upload ulang tidak menduplikat.
// 4. Skill disuntikkan server-side tanpa menimpa system prompt, dan hanya
//    dipakai model dengan vendor/nama yang cocok.
// 5. Isi file MD tidak pernah muncul di endpoint publik.
//
// Jalankan: node --test proxy/model-skills.test.mjs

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
const SESSION = 'session-skills-1';
const CLAUDE_ID = 'api:claude-test';
const SKILL_MD = [
  '---',
  'name: hunt-brute-force',
  'description: contoh skill privat',
  '---',
  'Selalu periksa rate limit sebelum menguji endpoint.',
].join('\n');

function makeEnv() {
  const store = new Map();
  const kv = {
    async get(key) { return store.has(key) ? store.get(key) : null; },
    async put(key, value) { store.set(key, String(value)); },
    async delete(key) { store.delete(key); },
  };
  return { store, env: { PB_KV: kv, ADMIN_KEY } };
}

function seed(store) {
  store.set('account:u1', JSON.stringify({
    id: 'u1', name: 'user', tier: 'free', status: 'active',
    tokenBalance: 1000000, tokenUsed: 0, creditBalance: 5, creditUsed: 0,
  }));
  store.set(`session:${SESSION}`, 'u1');
  store.set('api_providers', JSON.stringify([{
    id: 'claude-test',
    name: 'Claude Sonnet 4.6',
    baseUrl: 'https://api.anthropic.com/v1',
    apiKey: 'sk-ant-test',
    model: 'claude-sonnet-4-6',
    format: 'auto',
    contextSize: 200000,
    maxOutput: 8192,
    tierAccess: ['free', 'vip', 'pro'],
    pricing: {},
    enabled: true,
  }]));
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

function upload(env, filename, md = SKILL_MD) {
  return call(env, '/api/admin/model-skills', {
    method: 'POST',
    headers: {
      'X-Admin-Key': ADMIN_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ filename, md }),
  });
}

function mockFetch(handler) {
  const original = globalThis.fetch;
  globalThis.fetch = handler;
  return () => { globalThis.fetch = original; };
}

function chat(env, { model = CLAUDE_ID, system = 'Instruksi bawaan aplikasi.' } = {}) {
  return call(env, '/api/gateway/chat/completions', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${SESSION}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model,
      messages: [
        { role: 'system', content: system },
        { role: 'user', content: 'halo' },
      ],
    }),
  });
}

test('upload SKILL.md generik → kategori claude; skill lama tidak ditimpa', async () => {
  const { store, env } = makeEnv();
  seed(store);

  const first = await upload(env, 'SKILL.md');
  assert.equal(first.status, 200);
  const saved = await first.json();
  assert.equal(saved.skills.length, 1);
  assert.equal(saved.skills[0].name, 'hunt-brute-force');
  assert.equal(saved.skills[0].category, 'claude');
  assert.equal(saved.skills[0].filename, 'SKILL.md');

  const second = await upload(env, 'kedua.md',
    '---\nname: kedua\n---\nSkill kedua.');
  assert.equal((await second.json()).skills.length, 2);

  const duplicate = await upload(env, 'SKILL.md');
  const dupBody = await duplicate.json();
  assert.equal(dupBody.duplicate, true);
  assert.equal(dupBody.skills.length, 2);

  const listed = await call(env, '/api/admin/model-skills', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(listed.status, 200);
  assert.equal((await listed.json()).skills.length, 2);
});

test('kategori dibaca otomatis dari nama file/folder vendor', async () => {
  const { store, env } = makeEnv();
  seed(store);

  const cases = [
    ['deepseek-chat.md', 'deepseek'],
    ['gpt-5-skill.md', 'gpt'],
    ['gemini.md', 'gemini'],
    ['Claude-BugHunter/skills/hunt-xss/SKILL.md', 'claude'],
  ];
  for (const [filename, expected] of cases) {
    const res = await upload(env, filename,
      `---\nname: ${expected}-skill\n---\nInstruksi ${expected}.`);
    assert.equal(res.status, 200, filename);
    const body = await res.json();
    assert.equal(body.skills[body.skills.length - 1].category, expected, filename);
  }
});

test('skill disuntikkan ke system prompt upstream tanpa menimpa prompt lama', async () => {
  const { store, env } = makeEnv();
  seed(store);
  await upload(env, 'SKILL.md');

  let sent = null;
  const restore = mockFetch(async (_url, init) => {
    sent = JSON.parse(init.body);
    return new Response(JSON.stringify({
      content: [{ type: 'text', text: 'Baik' }],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env);
    assert.equal(res.status, 200);
    assert.ok(sent, 'upstream harus menerima body');
    assert.match(sent.system, /Instruksi bawaan aplikasi/);
    assert.match(sent.system, /pb-skill name="hunt-brute-force"/);
    assert.match(sent.system, /Selalu periksa rate limit/);
  } finally {
    restore();
  }
});

test('skill kategori claude tidak dipakai model lain', async () => {
  const { store, env } = makeEnv();
  seed(store);
  await upload(env, 'SKILL.md');

  store.set('api_providers', JSON.stringify([{
    id: 'ds', name: 'DeepSeek V3', baseUrl: 'https://api.deepseek.com/v1',
    apiKey: 'sk-ds', model: 'deepseek-chat', format: 'auto',
    contextSize: 131072, maxOutput: 8192, enabled: true,
  }]));

  let sent = null;
  const restore = mockFetch(async (_url, init) => {
    sent = JSON.parse(init.body);
    return new Response(JSON.stringify({
      choices: [{ message: { role: 'assistant', content: 'Baik' },
        finish_reason: 'stop' }],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, { model: 'api:ds' });
    assert.equal(res.status, 200);
    assert.ok(sent);
    const system = (sent.messages || []).find((m) => m.role === 'system');
    assert.match(system.content, /Instruksi bawaan aplikasi/);
    assert.doesNotMatch(system.content, /pb-skill/);
  } finally {
    restore();
  }
});

test('skill deepseek otomatis dipakai model DeepSeek', async () => {
  const { store, env } = makeEnv();
  seed(store);
  await upload(env, 'deepseek-chat.md',
    '---\nname: ds-rule\n---\nGunakan gaya DeepSeek.');
  store.set('api_providers', JSON.stringify([{
    id: 'ds', name: 'DeepSeek V3', baseUrl: 'https://api.deepseek.com/v1',
    apiKey: 'sk-ds', model: 'deepseek-chat', format: 'auto',
    contextSize: 131072, maxOutput: 8192, enabled: true,
  }]));

  let sent = null;
  const restore = mockFetch(async (_url, init) => {
    sent = JSON.parse(init.body);
    return new Response(JSON.stringify({
      choices: [{ message: { role: 'assistant', content: 'Baik' },
        finish_reason: 'stop' }],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  });
  try {
    const res = await chat(env, { model: 'api:ds' });
    assert.equal(res.status, 200);
    assert.match(JSON.stringify(sent), /Gunakan gaya DeepSeek/);
  } finally {
    restore();
  }
});

test('isi skill tidak bocor ke endpoint publik', async () => {
  const { store, env } = makeEnv();
  seed(store);
  await upload(env, 'SKILL.md');

  const config = await call(env, '/api/auth/config');
  const configText = await config.text();
  assert.doesNotMatch(configText, /hunt-brute-force/);
  assert.doesNotMatch(configText, /Selalu periksa rate limit/);

  const models = await call(env, '/api/gateway/models', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const modelsText = await models.text();
  assert.doesNotMatch(modelsText, /hunt-brute-force/);
  assert.doesNotMatch(modelsText, /Selalu periksa rate limit/);
});
