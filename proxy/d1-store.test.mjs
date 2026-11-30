// Adapter penyimpanan: D1 dipakai kalau binding PB_D1 ada, KV sebagai fallback.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const source = await readFile(
  new URL('./cloudflare-worker.js', import.meta.url), 'utf8');
const { default: worker } = await import(
  'data:text/javascript;base64,' + Buffer.from(source).toString('base64'));

const ORIGIN = 'http://localhost';
const ADMIN_KEY = 'test-admin';

function makeD1() {
  const rows = new Map();
  const prepare = (sql) => {
    let binds = [];
    return {
      bind(...values) { binds = values; return this; },
      async first() {
        const row = rows.get(String(binds[0]));
        return row ? { value: row.value, expiresAt: row.expiresAt } : null;
      },
      async all() {
        const prefix = String(binds[0] || '').replace(/%$/, '');
        const now = Number(binds[1]) || 0;
        const results = [...rows.entries()]
          .filter(([k, r]) => k.startsWith(prefix) &&
            (r.expiresAt == null || r.expiresAt > now))
          .sort((a, b) => a[0].localeCompare(b[0]))
          .map(([k, r]) => /SELECT\s+value/i.test(sql)
            ? { value: r.value, expiresAt: r.expiresAt }
            : { key: k });
        return { results };
      },
      async run() {
        if (/INSERT INTO/i.test(sql)) {
          rows.set(String(binds[0]), {
            value: String(binds[1]),
            expiresAt: binds[2] == null ? null : Number(binds[2]),
          });
        } else if (/DELETE/i.test(sql)) {
          rows.delete(String(binds[0]));
        }
        return { success: true };
      },
    };
  };
  return { prepare, rows };
}

function makeEnv(withD1) {
  const kvData = new Map();
  const kv = {
    async get(k) { return kvData.has(k) ? kvData.get(k) : null; },
    async put(k, v) { kvData.set(k, String(v)); },
    async delete(k) { kvData.delete(k); },
    async list() { return { keys: [], list_complete: true, cursor: '' }; },
  };
  const env = { PB_KV: kv, ADMIN_KEY };
  const d1 = withD1 ? makeD1() : null;
  if (d1) env.PB_D1 = d1;
  return { env, d1, kvData };
}

const plan = {
  id: 'p1', name: 'Paket Uji', kind: 'credit', priceIdr: 1000,
  credits: 1, tokenBonus: 0, tier: 'none', dailyReqLimit: 0,
  durationDays: 0, description: '', active: true,
};

test('state ditulis ke D1, bukan KV, saat binding PB_D1 ada', async () => {
  const { env, d1, kvData } = makeEnv(true);
  const res = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/plans`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({ plans: [plan] }),
    }), env);
  assert.equal(res.status, 200, await res.clone().text());
  assert.ok(d1.rows.has('plans'), 'plans tersimpan di D1');
  assert.equal(kvData.has('plans'), false, 'KV tidak dipakai');
  const got = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/plans`,
    { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
  const body = await got.json();
  assert.equal(body.plans[0].id, 'p1');
});

test('tanpa D1, adapter jatuh ke KV (kompatibel)', async () => {
  const { env, kvData } = makeEnv(false);
  const res = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/plans`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({ plans: [plan] }),
    }), env);
  assert.equal(res.status, 200);
  assert.equal(kvData.has('plans'), true);
});
