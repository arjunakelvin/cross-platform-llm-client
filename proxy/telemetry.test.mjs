// Admin telemetry: KPI, 5m buckets (60x5s), live feed cap 20.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const { default: worker } = await import(
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64'));

const ORIGIN = 'http://localhost';
const ADMIN_KEY = 'test-admin';

function makeEnv() {
  const store = new Map();
  const kv = {
    async get(k) { return store.has(k) ? store.get(k) : null; },
    async put(k, v) { store.set(k, String(v)); },
    async delete(k) { store.delete(k); },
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

function call(env, path, headers = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    headers: { Origin: ORIGIN, ...headers },
  }), env);
}

test('telemetry butuh admin key', async () => {
  const { env } = makeEnv();
  assert.equal((await call(env, '/api/admin/telemetry')).status, 401);
});

test('telemetry mengembalikan 60 bucket dan feed maks 20', async () => {
  const { store, env } = makeEnv();
  const now = Date.now();
  const events = [];
  for (let i = 0; i < 30; i++) {
    events.push({
      at: now - i * 1000,
      accountId: 'u' + (i % 3),
      model: 'Model ' + (i % 2),
      status: i % 5 === 0 ? 429 : 200,
      ok: i % 5 !== 0,
      durationMs: 100 + i,
      source: i % 2 ? 'BOT' : 'WEB',
      promptTokens: 10,
      completionTokens: 5,
    });
  }
  store.set('telemetry_events', JSON.stringify(events));

  const res = await call(env, '/api/admin/telemetry', {
    'X-Admin-Key': ADMIN_KEY,
  });
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.status, 'live');
  assert.equal(body.buckets.length, 60);
  assert.ok(body.feed.length <= 20);
  assert.ok(body.total >= 30);
  assert.ok(body.latencyP95Ms >= body.latencyAvgMs);
  assert.ok(body.traffic60 >= 30);
});
