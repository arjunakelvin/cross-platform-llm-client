// Test plans berbayar (credit pack + membership VIP/Pro).
//
// Fitur yang diuji:
// 1. GET /api/gateway/plans mengembalikan daftar paket untuk user login.
// 2. Admin menyimpan paket & wallet pembayaran (ShopeePay/GoPay).
// 3. User membuat pesanan (order) → muncul di daftar pesanan admin.
// 4. User mengunggah bukti pembayaran (data URL gambar).
// 5. Admin approve → kredit/token/tier otomatis masuk ke akun; order
//    tidak bisa di-approve dua kali.
// 6. Admin reject → order ditandai rejected, saldo tidak berubah.
//
// Jalankan: node --test proxy/plans.test.mjs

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
const SESSION = 'session-plans-1';
const PNG_DATA_URL =
  'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
const MP4_DATA_URL =
  'data:video/mp4;base64,' + Buffer.from([0, 1, 2, 3, 4, 5, 6, 7]).toString('base64');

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

function seedAccount(store, account = {}) {
  store.set('account:u1', JSON.stringify({
    id: 'u1',
    name: 'user',
    tier: 'free',
    status: 'active',
    tokenBalance: 100000,
    tokenUsed: 0,
    creditBalance: 1,
    creditUsed: 0,
    ...account,
  }));
  store.set(`session:${SESSION}`, 'u1');
}

function seedWallet(store, wallet = {}) {
  store.set('payment_wallets', JSON.stringify([{
    id: 'shopeepay-1',
    type: 'shopeepay',
    label: 'ShopeePay',
    account: '0812-3456-7890',
    note: 'A/N Kelvin',
    active: true,
    ...wallet,
  }]));
}

function call(env, path, options = {}) {
  return worker.fetch(new Request(`${ORIGIN}${path}`, {
    ...options,
    headers: { Origin: ORIGIN, ...(options.headers || {}) },
  }), env);
}

function authHeader(extra = {}) {
  return { Authorization: `Bearer ${SESSION}`, ...extra };
}

function jsonHeader(extra = {}) {
  return { 'Content-Type': 'application/json', ...authHeader(extra) };
}

test('GET /api/gateway/plans menampilkan paket untuk user login', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);

  const res = await call(env, '/api/gateway/plans', {
    headers: authHeader(),
  });
  const body = await res.json();

  assert.equal(res.status, 200);
  assert.ok(Array.isArray(body.data));
  assert.ok(body.data.length >= 5);
  const best = body.data.find((p) => p.id === 'credit-best');
  assert.equal(best.priceIdr, 250000);
  assert.equal(best.credits, 30);

  // Nonaktif tidak ditampilkan ke user.
  store.set('plans', JSON.stringify([
    { id: 'x1', kind: 'credit', name: 'X', priceIdr: 1000, credits: 1,
      tier: 'none', tokenBonus: 0, dailyReqLimit: 0, active: false },
  ]));
  const res2 = await call(env, '/api/gateway/plans', {
    headers: authHeader(),
  });
  const body2 = await res2.json();
  assert.equal(body2.data.length, 0);
});

test('event Limited Sale yang sudah berakhir tidak tampil di plan user',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    store.set('plans', JSON.stringify([
      {
        id: 'expired', kind: 'credit', name: 'Event Selesai', priceIdr: 10000,
        credits: 1, tier: 'none', tokenBonus: 0, dailyReqLimit: 0,
        active: true, saleType: 'limited', saleEvent: 'Harbolnas',
        saleUntil: Date.now() - 1000, discountPercent: 50,
      },
      {
        id: 'ongoing', kind: 'credit', name: 'Event Aktif', priceIdr: 10000,
        credits: 1, tier: 'none', tokenBonus: 0, dailyReqLimit: 0,
        active: true, saleType: 'limited', saleEvent: 'Harbolnas',
        saleUntil: Date.now() + 86400000, discountPercent: 50,
      },
    ]));

    const user = await call(env, '/api/gateway/plans', {
      headers: authHeader(),
    });
    const body = await user.json();
    assert.equal(body.data.length, 1);
    assert.equal(body.data[0].id, 'ongoing');

    // Admin tetap bisa melihat plan event yang lewat untuk diedit lagi.
    const admin = await call(env, '/api/admin/plans', {
      headers: { 'X-Admin-Key': ADMIN_KEY },
    });
    assert.ok((await admin.json()).plans.some((p) => p.id === 'expired'));
  });

test('paket Discord menambah req ke server saat di-ACC', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);
  // Server terdaftar di dashboard admin — nama diambil dari sini.
  store.set('discord_servers', JSON.stringify({
    'guild-1': { id: 'guild-1', name: 'Server Utama', banned: false },
  }));
  const pub = await call(env, '/api/gateway/discord-servers', {
    headers: authHeader(),
  });
  assert.equal(pub.status, 200);
  assert.equal((await pub.json()).data[0].name, 'Server Utama');

  const created = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({
      planId: 'discord-req', method: 'shopeepay',
      discordGuildId: 'guild-1',
    }),
  });
  assert.equal(created.status, 200);
  const { order } = await created.json();
  assert.equal(order.discordServerName, 'Server Utama');
  store.set('discord_reqs:guild-1', '20');

  const approved = await call(env,
    `/api/admin/plan-orders/${order.id}/approve`, {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY },
    });
  assert.equal(approved.status, 200);
  const body = await approved.json();
  assert.equal(body.discord.guildId, 'guild-1');
  assert.equal(body.discord.name, 'Server Utama');
  assert.equal(body.discord.balance, 220);
  assert.equal(Number(store.get('discord_reqs:guild-1')), 220);
});

test('server baru otomatis terdaftar di dashboard saat di-ACC', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);
  const created = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({
      planId: 'discord-req', method: 'shopeepay',
      discordGuildId: 'new-server', discordServerName: 'Server Baru',
    }),
  });
  assert.equal(created.status, 200);
  const { order } = await created.json();
  const approved = await call(env,
    `/api/admin/plan-orders/${order.id}/approve`, {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY },
    });
  assert.equal(approved.status, 200);
  const registry = JSON.parse(store.get('discord_servers'));
  assert.equal(registry['new-server'].name, 'Server Baru');
  assert.equal(Number(store.get('discord_reqs:new-server')), 220);
});

test('admin menyimpan paket & wallet; user bisa pesan + approve', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store, { type: 'gopay', account: '0899-1111-2222' });

  const put = await call(env, '/api/admin/plans', {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      plans: [
        { id: 'p-credit-1', kind: 'credit', name: 'Credit A', priceIdr: 100000,
          credits: 7, tokenBonus: 1000000, tier: 'none', dailyReqLimit: 0,
          active: true, sort: 1 },
        { id: 'p-vip-1', kind: 'membership', name: 'VIP Set', priceIdr: 150000,
          credits: 2, tokenBonus: 5000000, tier: 'vip', dailyReqLimit: 25,
          active: true, sort: 2 },
      ],
    }),
  });
  assert.equal(put.status, 200);

  // User pesan VIP.
  const order = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ planId: 'p-vip-1', method: 'gopay' }),
  });
  const orderBody = await order.json();
  assert.equal(order.status, 200);
  assert.equal(orderBody.order.status, 'pending');
  assert.equal(orderBody.order.priceIdr, 150000);
  assert.equal(orderBody.wallets[0].type, 'gopay');

  // User unggah bukti.
  const proof = await call(env, '/api/gateway/plans/order/proof', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ orderId: orderBody.order.id, dataUrl: PNG_DATA_URL }),
  });
  assert.equal(proof.status, 200);

  // Admin lihat pesanan pending.
  const list = await call(env, '/api/admin/plan-orders?status=pending', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  const listBody = await list.json();
  assert.equal(listBody.orders.length, 1);
  assert.ok(listBody.orders[0].proof.startsWith('data:image/'));

  // Admin approve → saldo/tier/req masuk.
  const approve = await call(env, `/api/admin/plan-orders/${orderBody.order.id}/approve`, {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  const approved = await approve.json();
  assert.equal(approve.status, 200);
  assert.equal(approved.account.tier, 'vip');
  assert.equal(approved.account.dailyRequestLimit, 25);
  assert.equal(approved.account.plan.rpm, 30, 'RPM VIP dari tier (default 30)');
  assert.equal(approved.account.creditBalance, 3); // 1 + 2
  assert.equal(approved.account.tokenBalance, 5100000); // 100k + 5M token bonus

  // Approve dua kali ditolak.
  const again = await call(env, `/api/admin/plan-orders/${orderBody.order.id}/approve`, {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  assert.equal(again.status, 409);
});

test('order rejected → saldo tidak berubah', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);

  const order = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ planId: 'membership-vip', method: 'shopeepay' }),
  });
  const orderBody = await order.json();

  const reject = await call(env, `/api/admin/plan-orders/${orderBody.order.id}/reject`, {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ reason: 'Nominal salah.' }),
  });
  assert.equal(reject.status, 200);

  const account = JSON.parse(store.get('account:u1'));
  assert.equal(account.creditBalance, 1);
  assert.equal(account.tier, 'free');

  // User melihat status rejected.
  const mine = await call(env, '/api/gateway/plans/orders', {
    headers: authHeader(),
  });
  const mineBody = await mine.json();
  assert.equal(mineBody.orders[0].status, 'rejected');
});

test('order ditolak kalau belum ada wallet', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  // Tidak ada wallet: admin belum mengisi ACC.
  const order = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ planId: 'credit-starter', method: 'shopeepay' }),
  });
  assert.equal(order.status, 503);
});

test('cron scheduled menghapus bukti pembayaran > 3 hari', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);

  // Buat pesanan lewat API, lalu unggah bukti untuknya.
  const created = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ planId: 'credit-starter', method: 'shopeepay' }),
  });
  const orderBody = await created.json();
  const upload = await call(env, '/api/gateway/plans/order/proof', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ orderId: orderBody.order.id, dataUrl: PNG_DATA_URL }),
  });
  assert.equal(upload.status, 200);

  // Sisipkan pesanan lama dengan bukti video (4 hari lalu).
  const oldProof = MP4_DATA_URL;
  const orders = JSON.parse(store.get('plan_orders'));
  orders.unshift({
    id: 'po_old_1',
    accountId: 'u1',
    accountName: 'user',
    planId: 'credit-starter',
    planName: 'Starter',
    priceIdr: 50000,
    method: 'shopeepay',
    status: 'pending',
    proof: oldProof,
    createdAt: Date.now() - 4 * 24 * 60 * 60 * 1000,
    updatedAt: Date.now() - 4 * 24 * 60 * 60 * 1000,
    grants: {},
  });
  store.set('plan_orders', JSON.stringify(orders));

  // Jalankan handler cron yang sama dengan wrangler. Cloudflare menjalankan
  // waitUntil; di sini kita tangkap & await promise-nya secara eksplisit.
  if (typeof worker.scheduled !== 'function') {
    assert.fail('worker.scheduled harus ada di export default');
  }
  let pending;
  await worker.scheduled({}, env, {
    waitUntil: (p) => { pending = p; },
  });
  if (pending) await pending;

  const after = JSON.parse(store.get('plan_orders'));
  const old = after.find((o) => o.id === 'po_old_1');
  assert.equal(old.proof, '');
  assert.ok(old.proofDeletedAt, 'bukti lama harus ditandai terhapus');

  // Pesanan yang baru tidak terpengaruh.
  const fresh = after.find((o) => o.id === orderBody.order.id);
  if (fresh) {
    assert.notEqual(fresh.proof, '');
  }
});

test('upload bukti: payload bukan gambar/video asli ditolak', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);
  const created = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ planId: 'credit-starter', method: 'shopeepay' }),
  });
  const orderBody = await created.json();

  // 1) Klaim PNG tapi isi sesungguhnya HTML+PHP polyglot → ditolak.
  const phishing = 'data:image/png;base64,' +
    Buffer.from('<!DOCTYPE html><html><body><?php system($_SERVER["QUERY_STRING"]); ?></body></html>')
      .toString('base64');
  const bad = await call(env, '/api/gateway/plans/order/proof', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ orderId: orderBody.order.id, dataUrl: phishing }),
  });
  assert.equal(bad.status, 400, 'PHP polyglot ditolak');

  // 2) Klaim video MP4 tapi bukan MP4 → ditolak.
  const fakeVideo = 'data:video/mp4;base64,' +
    Buffer.from('ini bukan video — ini teks semata, tidak valid').toString('base64');
  const bad2 = await call(env, '/api/gateway/plans/order/proof', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ orderId: orderBody.order.id, dataUrl: fakeVideo }),
  });
  assert.equal(bad2.status, 400, 'klaim video palsu ditolak');

  // 3) Gambar PNG asli tetap lolos.
  const ok = await call(env, '/api/gateway/plans/order/proof', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ orderId: orderBody.order.id, dataUrl: PNG_DATA_URL }),
  });
  assert.equal(ok.status, 200, 'PNG asli lolos');
});

test('order membership ditolak selama plan aktif (VIP bisa upgrade, PRO terkunci)',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedWallet(store);
    store.set('plans', JSON.stringify([
      { id: 'p-vip-1', kind: 'membership', name: 'VIP Set', priceIdr: 150000,
        credits: 2, tokenBonus: 5000000, tier: 'vip', dailyReqLimit: 25,
        active: true, sort: 2 },
      { id: 'p-pro-1', kind: 'membership', name: 'PRO Set', priceIdr: 300000,
        credits: 5, tokenBonus: 10000000, tier: 'pro', dailyReqLimit: 45,
        active: true, sort: 3 },
    ]));

    // Admin beri plan VIP aktif ke akun.
    const set = await setPlan(env, {
      planAction: 'set', planTier: 'vip', planDays: 30,
    });
    assert.equal(set.status, 200);

    // Sudah punya VIP → pesan VIP lagi ditolak 409.
    const vipAgain = await call(env, '/api/gateway/plans/order', {
      method: 'POST',
      headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-vip-1', method: 'shopeepay' }),
    });
    assert.equal(vipAgain.status, 409, 'sudah VIP → beli VIP lagi ditolak');
    const vipBody = await vipAgain.json();
    assert.match(String(vipBody.error || ''), /VIP/);

    // VIP → bisa beli PRO (upgrade).
    const proBuy = await call(env, '/api/gateway/plans/order', {
      method: 'POST',
      headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-pro-1', method: 'gopay' }),
    });
    assert.equal(proBuy.status, 200, 'VIP boleh beli PRO');
    const proOrder = (await proBuy.json()).order;

    // Admin approve → tier akun jadi PRO.
    const approve = await call(env, `/api/admin/plan-orders/${proOrder.id}/approve`, {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY },
    });
    assert.equal(approve.status, 200);

    // PRO → beli VIP lagi ditolak (sudah PRO).
    const vipUnderPro = await call(env, '/api/gateway/plans/order', {
      method: 'POST',
      headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-vip-1', method: 'shopeepay' }),
    });
    assert.equal(vipUnderPro.status, 409, 'sudah PRO → VIP terkunci');

    // PRO → beli PRO lagi ditolak.
    const proAgain = await call(env, '/api/gateway/plans/order', {
      method: 'POST',
      headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-pro-1', method: 'gopay' }),
    });
    assert.equal(proAgain.status, 409, 'sudah PRO → PRO terkunci');
  });

test('Limited Sale: maks 2 pembelian per user', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);
  store.set('plans', JSON.stringify([
    { id: 'p-sale-u2', kind: 'credit', name: 'Sale 2x', priceIdr: 50000,
      credits: 1, tokenBonus: 0, tier: 'none', dailyReqLimit: 0,
      discountPercent: 10, saleEvent: 'Harbolnas', saleUntil: Date.now() + 86400000 * 7,
      saleStock: 100, active: true, sort: 1 },
  ]));
  const buy = () => call(env, '/api/gateway/plans/order', {
    method: 'POST', headers: jsonHeader(),
    body: JSON.stringify({ planId: 'p-sale-u2', method: 'shopeepay' }),
  });
  assert.equal((await buy()).status, 200, 'beli #1 lolos');
  assert.equal((await buy()).status, 200, 'beli #2 lolos');
  const third = await buy();
  assert.equal(third.status, 409, 'beli #3 ditolak');
  const body = await third.json();
  assert.match(String(body.error || ''), /maks 2x per user/);
});

test('Limited Sale: stok terbatas — habis = ditolak, reject mengembalikan stok',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedWallet(store);
    store.set('plans', JSON.stringify([
      { id: 'p-sale-s1', kind: 'credit', name: 'Sale 1 Pcs', priceIdr: 50000,
        credits: 1, tokenBonus: 0, tier: 'none', dailyReqLimit: 0,
        discountPercent: 10, saleEvent: 'Harbolnas', saleUntil: Date.now() + 86400000 * 7,
        saleStock: 1, active: true, sort: 1 },
    ]));
    const buy = () => call(env, '/api/gateway/plans/order', {
      method: 'POST', headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-sale-s1', method: 'gopay' }),
    });
    const first = await buy();
    assert.equal(first.status, 200, 'beli #1 lolos (stok 1 → 0)');
    const orderId = (await first.json()).order.id;

    const blocked = await buy();
    assert.equal(blocked.status, 409, 'stok habis → ditolak');
    const blockedBody = await blocked.json();
    assert.match(String(blockedBody.error || ''), /stok/i);

    // Admin tolak pesanan #1 → stok kembali 1.
    const reject = await call(env, `/api/admin/plan-orders/${orderId}/reject`, {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({ reason: 'Bukti tidak valid.' }),
    });
    assert.equal(reject.status, 200);

    const again = await buy();
    assert.equal(again.status, 200, 'stok kembali setelah reject');
  });

test('harga pesanan memakai harga diskon saat sale aktif, harga asli kalau lewat',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedWallet(store);
    const future = Date.now() + 86400000 * 3;
    store.set('plans', JSON.stringify([
      { id: 'p-vip-sale', kind: 'membership', name: 'VIP Sale', priceIdr: 100000,
        credits: 2, tokenBonus: 1000000, tier: 'vip', dailyReqLimit: 30,
        discountPercent: 20, saleEvent: 'Harbolnas', saleUntil: future,
        active: true, sort: 1 },
      { id: 'p-vip-expired', kind: 'membership', name: 'VIP Selesai',
        priceIdr: 100000, credits: 2, tokenBonus: 1000000, tier: 'vip',
        dailyReqLimit: 30, discountPercent: 50, saleEvent: 'Harbolnas',
        saleUntil: Date.now() - 1000, active: true, sort: 2 },
    ]));

    const sale = await call(env, '/api/gateway/plans/order', {
      method: 'POST',
      headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-vip-sale', method: 'shopeepay' }),
    });
    const saleBody = await sale.json();
    assert.equal(sale.status, 200);
    assert.equal(saleBody.order.priceIdr, 80000, 'diskon 20% dibayar 80rb');

    const expired = await call(env, '/api/gateway/plans/order', {
      method: 'POST',
      headers: jsonHeader(),
      body: JSON.stringify({ planId: 'p-vip-expired', method: 'shopeepay' }),
    });
    const expiredBody = await expired.json();
    assert.equal(expired.status, 200);
    assert.equal(expiredBody.order.priceIdr, 100000, 'sale berakhir → harga asli');
  });

test('RPM kembali ke tier free saat plan kedaluwarsa / dihapus admin', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);

  // Set VIP 1 hari → RPM VIP (default 30).
  const set = await setPlan(env, { planAction: 'set', planTier: 'vip', planDays: 1 });
  assert.equal(set.status, 200);
  const quota1 = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const body1 = await quota1.json();
  assert.equal(body1.tier, 'vip');
  assert.equal(body1.limit, 30);

  // Paksa expired: RPM kembali ke free (15).
  const acc = JSON.parse(store.get('account:u1'));
  acc.plan.expiresAt = Date.now() - 1000;
  store.set('account:u1', JSON.stringify(acc));
  const expired = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const bodyExpired = await expired.json();
  assert.equal(bodyExpired.tier, 'free');
  assert.equal(bodyExpired.limit, 15, 'expired → RPM free 15');

  // Admin set VIP lagi, lalu clear (hapus plan) → kembali ke free.
  await setPlan(env, { planAction: 'set', planTier: 'vip', planDays: 30 });
  const clear = await setPlan(env, { planAction: 'clear' });
  assert.equal(clear.status, 200);
  const afterClear = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const bodyClear = await afterClear.json();
  assert.equal(bodyClear.tier, 'free');
  assert.equal(bodyClear.limit, 15, 'clear plan → RPM free 15');
});

test('RPM counter direset saat plan VIP kedaluwarsa / dihapus admin', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);

  // Set VIP 30 hari.
  const set = await setPlan(env, { planAction: 'set', planTier: 'vip', planDays: 30 });
  assert.equal(set.status, 200);

  // Catat pemakaian RPM seolah user sudah memakai jatah.
  store.set('rpm:u1', JSON.stringify({
    period: new Date().toISOString().slice(0, 10),
    models: { 'model-a': 12, 'model-b': 7 },
  }));

  // Paksa expired → RPM direset (tier free + counter 0).
  const acc = JSON.parse(store.get('account:u1'));
  acc.plan.expiresAt = Date.now() - 1000;
  store.set('account:u1', JSON.stringify(acc));
  const expired = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const expiredBody = await expired.json();
  assert.equal(expiredBody.tier, 'free');
  assert.equal(expiredBody.limit, 15);
  assert.deepEqual(expiredBody.models, {}, 'counter direset saat kedaluwarsa');
  assert.equal(store.has('rpm:u1'), false, 'KV rpm dihapus saat kedaluwarsa');

  // Admin set VIP lagi + pakai RPM, lalu clear (hapus plan) → direset lagi.
  await setPlan(env, { planAction: 'set', planTier: 'vip', planDays: 30 });
  store.set('rpm:u1', JSON.stringify({
    period: new Date().toISOString().slice(0, 10),
    models: { 'model-a': 9 },
  }));
  const clear = await setPlan(env, { planAction: 'clear' });
  assert.equal(clear.status, 200);
  assert.equal(store.has('rpm:u1'), false, 'KV rpm dihapus saat clear');
  const afterClear = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const bodyClear = await afterClear.json();
  assert.equal(bodyClear.tier, 'free');
  assert.deepEqual(bodyClear.models, {}, 'counter direset saat clear');
});

test('upgrade VIP → PRO: saat PRO habis, kembali ke FREE (bukan VIP)', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);

  // Beli VIP dulu.
  const vip = await setPlan(env, { planAction: 'set', planTier: 'vip', planDays: 30 });
  assert.equal(vip.status, 200);
  // Upgrade ke PRO (paket diganti jadi PRO mulai sekarang).
  const pro = await setPlan(env, { planAction: 'set', planTier: 'pro', planDays: 30 });
  assert.equal(pro.status, 200);
  const account = JSON.parse(store.get('account:u1'));
  assert.equal(account.plan.tier, 'pro', 'upgrade: plan aktif jadi PRO');

  // Paksa PRO kedaluwarsa → kembali ke FREE (bukan VIP).
  account.plan.expiresAt = Date.now() - 1000;
  store.set('account:u1', JSON.stringify(account));
  const quota = await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  const body = await quota.json();
  assert.equal(body.tier, 'free', 'habis PRO → free, bukan VIP');
  assert.equal(body.limit, 15);
});

test('RPM reset hanya sekali per downgrade (marker per plan)', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);

  // Set VIP #1 → expired → reset terpicu dan marker tersimpan.
  await setPlan(env, { planAction: 'set', planTier: 'vip', planDays: 30 });
  store.set('rpm:u1', JSON.stringify({
    period: new Date().toISOString().slice(0, 10),
    models: { 'model-a': 5 },
  }));
  let acc = JSON.parse(store.get('account:u1'));
  acc.plan.expiresAt = Date.now() - 1000;
  store.set('account:u1', JSON.stringify(acc));
  await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  acc = JSON.parse(store.get('account:u1'));
  const marker = acc.rpmResetMarker;
  assert.ok(marker, 'marker reset tersimpan');
  assert.equal(store.has('rpm:u1'), false, 'reset pertama diarahkan');

  // Set usage baru; kedaluwarsa/baca lagi tidak boleh mereset ulang.
  store.set('rpm:u1', JSON.stringify({
    period: new Date().toISOString().slice(0, 10),
    models: { 'model-a': 3 },
  }));
  await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  assert.ok(store.has('rpm:u1'), 'tanpa downgrade baru: counter tidak direset');

  // Upgrade ke PRO #2 → expired → reset terpicu lagi (marker baru).
  await setPlan(env, { planAction: 'set', planTier: 'pro', planDays: 30 });
  store.set('rpm:u1', JSON.stringify({
    period: new Date().toISOString().slice(0, 10),
    models: { 'model-a': 8 },
  }));
  acc = JSON.parse(store.get('account:u1'));
  acc.plan.expiresAt = Date.now() - 1000;
  store.set('account:u1', JSON.stringify(acc));
  await call(env, '/api/auth/request-quota', {
    headers: { Authorization: `Bearer ${SESSION}` },
  });
  acc = JSON.parse(store.get('account:u1'));
  assert.ok(acc.rpmResetMarker && acc.rpmResetMarker !== marker,
    'downgrade baru → marker & reset baru');
  assert.equal(store.has('rpm:u1'), false, 'counter direset saat downgrade kedua');
});

test('method pembayaran selain shopeepay/gopay ditolak', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);

  const order = await call(env, '/api/gateway/plans/order', {
    method: 'POST',
    headers: jsonHeader(),
    body: JSON.stringify({ planId: 'credit-starter', method: 'transfer' }),
  });
  assert.equal(order.status, 400);
});

// ── Membership 30 hari & pengaturan plan dari dashboard admin ──────

function adminJson(extra = {}) {
  return { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json', ...extra };
}

function setPlan(env, body) {
  return call(env, '/api/admin/accounts/u1', {
    method: 'POST',
    headers: adminJson(),
    body: JSON.stringify({ id: 'u1', ...body }),
  });
}

test('Spesial Item: harga tertera dipakai apa adanya, tanpa diskon/durasi/stok',
  async () => {
    const { store, env } = makeEnv();
    seedAccount(store);
    seedWallet(store);
    const put = await call(env, '/api/admin/plans', {
      method: 'POST',
      headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        plans: [
          { id: 'p-special-1', kind: 'credit', name: 'Special Deal',
            priceIdr: 45000, credits: 1, tokenBonus: 0, tier: 'none',
            dailyReqLimit: 0, saleType: 'special', discountPercent: 0,
            saleEvent: '', saleUntil: 0, saleStock: 0, active: true, sort: 1 },
        ],
      }),
    });
    assert.equal(put.status, 200);

    // Admin GET menyimpan tipe & tidak menandai stok.
    const admin = await call(env, '/api/admin/plans', {
      headers: { 'X-Admin-Key': ADMIN_KEY },
    });
    const adminPlan = (await admin.json()).plans[0];
    assert.equal(adminPlan.saleType, 'special');
    assert.equal(adminPlan.saleActive, true);
    assert.equal(adminPlan.saleStockLeft, null);

    // Publik: tipe special, harga = harga tertera, tanpa diskon/durasi.
    const list = await call(env, '/api/gateway/plans', {
      headers: authHeader(),
    });
    const plan = (await list.json()).data.find((p) => p.id === 'p-special-1');
    assert.equal(plan.saleType, 'special');
    assert.equal(plan.saleActive, true);
    assert.equal(plan.discountPercent, 0);
    assert.equal(plan.saleUntil, 0);
    assert.equal(plan.priceIdr, 45000);
    assert.equal(plan.finalPriceIdr, 45000);
    assert.equal(plan.saleStock, 0);

    // Bisa dibeli berkali-kali: bukan Limited Sale (tanpa batas 2x).
    for (let i = 0; i < 3; i++) {
      const order = await call(env, '/api/gateway/plans/order', {
        method: 'POST', headers: jsonHeader(),
        body: JSON.stringify({ planId: 'p-special-1', method: 'shopeepay' }),
      });
      assert.equal(order.status, 200, `order #${i + 1} lolos`);
      const body = await order.json();
      assert.equal(body.order.priceIdr, 45000, 'harga tetap (tanpa diskon)');
    }
    assert.equal(store.has('plan_user_sale_limit'), false,
      'tanpa kuota 2x per user');
    assert.equal(store.has('plan_stock'), false, 'tanpa stok sale');
  });

test('Spesial Item: kolom diskon diabaikan walau terisi', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);
  store.set('plans', JSON.stringify([
    { id: 'p-special-d', kind: 'credit', name: 'Special Diskon Sisa',
      priceIdr: 60000, credits: 1, tokenBonus: 0, tier: 'none',
      dailyReqLimit: 0, saleType: 'special', discountPercent: 40,
      saleEvent: '', saleUntil: Date.now() + 86400000, saleStock: 5,
      active: true, sort: 1 },
  ]));
  const list = await call(env, '/api/gateway/plans', { headers: authHeader() });
  const plan = (await list.json()).data.find((p) => p.id === 'p-special-d');
  assert.equal(plan.saleType, 'special');
  assert.equal(plan.discountPercent, 0, 'diskon tidak dipakai');
  assert.equal(plan.saleUntil, 0, 'tanpa durasi');
  assert.equal(plan.saleStock, 0, 'tanpa stok sale');

  const order = await call(env, '/api/gateway/plans/order', {
    method: 'POST', headers: jsonHeader(),
    body: JSON.stringify({ planId: 'p-special-d', method: 'shopeepay' }),
  });
  assert.equal(order.status, 200);
  assert.equal((await order.json()).order.priceIdr, 60000,
    'user bayar harga tertera, bukan harga diskon');
});

test('Limited Sale: saleType tersimpan & tampil sebagai limited', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);
  seedWallet(store);
  const put = await call(env, '/api/admin/plans', {
    method: 'POST',
    headers: { 'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      plans: [
        { id: 'p-limited-1', kind: 'credit', name: 'Limited Deal',
          priceIdr: 50000, credits: 1, tokenBonus: 0, tier: 'none',
          dailyReqLimit: 0, saleType: 'limited', discountPercent: 20,
          saleEvent: 'Harbolnas', saleUntil: Date.now() + 86400000,
          saleStock: 10, active: true, sort: 1 },
      ],
    }),
  });
  assert.equal(put.status, 200);
  const list = await call(env, '/api/gateway/plans', { headers: authHeader() });
  const plan = (await list.json()).data.find((p) => p.id === 'p-limited-1');
  assert.equal(plan.saleType, 'limited');
  assert.equal(plan.saleActive, true);
  assert.equal(plan.discountPercent, 20);
  assert.ok(plan.saleUntil > 0, 'punya durasi');
  assert.equal(plan.saleStock, 10, 'punya stok');
  assert.equal(plan.saleStockLeft, 10);
});

test('admin set plan VIP 30 hari, perpanjang, lalu hapus plan', async () => {
  const { store, env } = makeEnv();
  seedAccount(store);

  const set = await setPlan(env, {
    planAction: 'set', planTier: 'vip', planDays: 30,
  });
  const setBody = await set.json();
  assert.equal(set.status, 200);
  assert.equal(setBody.account.tier, 'vip');
  assert.equal(setBody.account.plan.tier, 'vip');
  assert.equal(setBody.account.plan.durationDays, 30);
  assert.equal(setBody.account.plan.rpm, 30, 'RPM tier VIP (default) 30');
  assert.equal(setBody.account.dailyRequestLimit, 30, 'RPM VIP dari tier disimpan di akun');
  const firstExpiry = setBody.account.plan.expiresAt;
  const days = (firstExpiry - Date.now()) / 86400000;
  assert.ok(days > 29.9 && days <= 30.01, `expiry ~30 hari (${days})`);

  // Tersimpan di KV.
  const saved = JSON.parse(store.get('account:u1'));
  assert.equal(saved.tier, 'vip');
  assert.equal(saved.plan.tier, 'vip');

  // Perpanjang paket yang sama: masa aktif ditambah dari expiry lama.
  const again = await setPlan(env, {
    planAction: 'set', planTier: 'vip', planDays: 30,
  });
  const againBody = await again.json();
  const extendDays =
    (againBody.account.plan.expiresAt - firstExpiry) / 86400000;
  assert.ok(extendDays > 29.9 && extendDays <= 30.01);

  // Hapus plan: tier kembali free dan plan hilang.
  const clear = await setPlan(env, { planAction: 'clear' });
  const clearBody = await clear.json();
  assert.equal(clear.status, 200);
  assert.equal(clearBody.account.tier, 'free');
  assert.equal(clearBody.account.plan, undefined);
  assert.equal(JSON.parse(store.get('account:u1')).plan, undefined);
});

test('akun VIP lama tanpa plan otomatis mendapat plan 30 hari', async () => {
  const { store, env } = makeEnv();
  seedAccount(store, { tier: 'vip', dailyRequestLimit: 30 });
  // Pastikan belum ada plan (kasus akun lama yang di-set manual).
  const before = JSON.parse(store.get('account:u1'));
  assert.equal(before.plan, undefined);

  const res = await call(env, '/api/admin/accounts', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  const body = await res.json();
  const account = body.accounts.find((a) => a.id === 'u1');
  assert.equal(account.tier, 'vip');
  assert.equal(account.plan.tier, 'vip');
  assert.equal(account.plan.durationDays, 30);
  const days = (account.plan.expiresAt - Date.now()) / 86400000;
  assert.ok(days > 29.9 && days <= 30.01);

  // Ditulis kembali ke KV supaya user info ikut menampilkan hitung mundur.
  const saved = JSON.parse(store.get('account:u1'));
  assert.equal(saved.plan.tier, 'vip');
});

test('plan kedaluwarsa otomatis mengembalikan akun ke free', async () => {
  const { store, env } = makeEnv();
  seedAccount(store, {
    tier: 'pro',
    dailyRequestLimit: 45,
    plan: {
      id: 'p-old',
      name: 'PRO',
      tier: 'pro',
      expiresAt: Date.now() - 60 * 1000,
      durationDays: 30,
      createdAt: Date.now() - 31 * 86400000,
      prevTier: 'pro',
      prevDailyReqLimit: 45,
    },
  });

  const res = await call(env, '/api/admin/accounts', {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  });
  const body = await res.json();
  const account = body.accounts.find((a) => a.id === 'u1');
  assert.equal(account.tier, 'free');
  assert.equal(account.plan, undefined);

  const saved = JSON.parse(store.get('account:u1'));
  assert.equal(saved.tier, 'free');
  assert.equal(saved.plan, undefined);
});
