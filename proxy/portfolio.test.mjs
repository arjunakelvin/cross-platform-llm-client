// Portofolio: teks & foto dari admin, nama tetap, foto divalidasi.
// Jalankan: node --test proxy/portfolio.test.mjs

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
    async get(key) { return store.has(key) ? store.get(key) : null; },
    async put(key, value) { store.set(key, String(value)); },
    async delete(key) { store.delete(key); },
  };
  return { store, env: { PB_KV: kv, ADMIN_KEY } };
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

function adminPatch(env, portfolio) {
  return call(env, '/api/admin/config', {
    method: 'PATCH',
    headers: {
      'X-Admin-Key': ADMIN_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ portfolio }),
  });
}

test('config publik memuat portofolio dengan nama tetap', async () => {
  const { env } = makeEnv();
  const res = await call(env, '/api/auth/config');
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.portfolio.name, 'Arjuna Kelvin Pratama');
  assert.equal(body.portfolio.tagline, '');
  assert.equal(body.portfolio.about, '');
  assert.equal(body.portfolio.photoUrl, '');
});

test('admin menyimpan teks & foto; nama tidak bisa diubah', async () => {
  const { env } = makeEnv();
  const saved = await adminPatch(env, {
    name: 'Nama Lain',
    tagline: 'Creative Developer',
    about: 'Halo, ini portofolio saya.',
    photoUrl: 'https://instagram.com/foto.jpg',
  });
  assert.equal(saved.status, 200);

  const config = await call(env, '/api/auth/config');
  const body = await config.json();
  assert.equal(body.portfolio.name, 'Arjuna Kelvin Pratama');
  assert.equal(body.portfolio.tagline, 'Creative Developer');
  assert.match(body.portfolio.about, /portofolio saya/);
  assert.equal(body.portfolio.photoUrl, 'https://instagram.com/foto.jpg');

  const admin = await call(env, '/api/admin/config', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal((await admin.json()).portfolio.tagline, 'Creative Developer');
});

test('foto data URL diterima, skema berbahaya ditolak', async () => {
  const { env } = makeEnv();
  const dataUrl = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==';
  await adminPatch(env, { photoUrl: dataUrl });
  let body = await (await call(env, '/api/auth/config')).json();
  assert.equal(body.portfolio.photoUrl, dataUrl);

  await adminPatch(env, { photoUrl: 'javascript:alert(1)' });
  body = await (await call(env, '/api/auth/config')).json();
  assert.equal(body.portfolio.photoUrl, '');
});
