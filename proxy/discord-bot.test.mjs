// Discord bot: verifikasi tanda tangan interaksi + konfigurasi admin.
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

async function interaction(env, body, keys, sign = true) {
  const raw = JSON.stringify(body);
  const ts = '1700000000';
  let sig = '00'.repeat(64);
  if (keys && sign) {
    const data = new TextEncoder().encode(ts + raw);
    const bytes = await crypto.subtle.sign('Ed25519', keys.privateKey, data);
    sig = Buffer.from(bytes).toString('hex');
  }
  return worker.fetch(new Request(`${ORIGIN}/api/bot/interactions`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Signature-Ed25519': sig,
      'X-Signature-Timestamp': ts,
    },
    body: raw,
  }), env, { waitUntil() {} });
}

test('callback ACC Discord langsung redirect ke home', async () => {
  const { env } = makeEnv();
  const res = await worker.fetch(new Request(
    `${ORIGIN}/api/bot/interactions?code=abc&iss=https%3A%2F%2Fdiscord.com`,
  ), env);
  assert.equal(res.status, 302);
  assert.equal(res.headers.get('location'), '/');

  const plain = await worker.fetch(new Request(
    `${ORIGIN}/api/bot/interactions`,
  ), env);
  assert.equal(plain.status, 200);
  const body = await plain.json();
  assert.equal(body.ok, true);
  assert.match(body.note, /tanda tangan/);
});

test('PING diterima hanya dengan tanda tangan valid', async () => {
  const { store, env } = makeEnv();
  const keys = await crypto.subtle.generateKey(
    { name: 'Ed25519' }, true, ['sign', 'verify']);
  const raw = await crypto.subtle.exportKey('raw', keys.publicKey);
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true,
      publicKey: Buffer.from(raw).toString('hex'),
    },
  }));
  assert.equal((await interaction(env, { type: 1 }, keys)).status, 200);
  assert.deepEqual(await (await interaction(env, { type: 1 }, keys)).json(),
    { type: 1 });
  assert.equal((await interaction(env, { type: 1 }, keys, false)).status, 401);
});

test('perintah /pbai tanpa prompt dibalas instruksi', async () => {
  const { store, env } = makeEnv();
  const keys = await crypto.subtle.generateKey(
    { name: 'Ed25519' }, true, ['sign', 'verify']);
  const raw = await crypto.subtle.exportKey('raw', keys.publicKey);
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true,
      publicKey: Buffer.from(raw).toString('hex'),
    },
  }));
  const res = await interaction(env, {
    type: 2, token: 'tok', data: { name: 'pbai', options: [] },
  }, keys);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.type, 4);
  assert.match(body.data.content, /\/pbai/);
});

test('admin bisa ban & hapus user/channel bot', async () => {
  const { store, env } = makeEnv();
  store.set('bot_access', JSON.stringify({
    users: { '123': { count: 2, lastSeen: Date.now(), banned: false } },
    channels: { '456': { count: 1, lastSeen: Date.now(), banned: false } },
  }));
  const patch = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/bot-access`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({ type: 'user', id: '123', banned: true }),
    }), env);
  assert.equal(patch.status, 200);
  const body = await patch.json();
  assert.equal(body.users['123'].banned, true);

  const removed = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/bot-access`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({ type: 'channel', id: '456', remove: true }),
    }), env);
  assert.equal((await removed.json()).channels['456'], undefined);
});

test('admin ban server & GET menampilkan sisa req per server', async () => {
  const { store, env } = makeEnv();
  store.set('bot_access', JSON.stringify({
    users: {}, channels: {},
    guilds: { g7: { count: 3, lastSeen: Date.now(), banned: false } },
  }));
  store.set('discord_reqs:g7', '12');
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    if (String(url).includes('/guilds/g7')) {
      return new Response(JSON.stringify({ id: 'g7', name: 'Server Uji' }),
        { status: 200, headers: { 'Content-Type': 'application/json' } });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const ban = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/bot-access`, {
        method: 'POST',
        headers: {
          'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
        },
        body: JSON.stringify({ type: 'guild', id: 'g7', banned: true }),
      }), env);
    assert.equal(ban.status, 200);
    assert.equal((await ban.json()).guilds.g7.banned, true);

    const got = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/bot-access`,
      { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
    assert.equal(got.status, 200);
    const body = await got.json();
    assert.equal(body.guilds[0].name, 'Server Uji');
    assert.equal(body.guilds[0].remaining, 12);
    assert.equal(body.guilds[0].banned, true);
  } finally {
    globalThis.fetch = original;
  }
});

test('bot memakai aturan identitas & persona saat menjawab', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1', discordId: '123', name: 'User', tier: 'free', status: 'active',
    tokenBalance: 1000, tokenUsed: 0, creditBalance: 1, creditUsed: 0,
  }));
  store.set('link:123', 'u1');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: true,
      botToken: 'bot-secret', defaultModel: 'pbai/model',
      creatorName: 'Arjuna Kelvin Pratama',
      identityAnswer: 'Saya dibuat oleh Arjuna.',
      persona: 'Ramah dan santai',
    },
  }));
  let sent = null;
  const original = globalThis.fetch;
  globalThis.fetch = async (_url, init) => {
    sent = JSON.parse(init.body);
    return new Response(JSON.stringify({
      choices: [{ message: { role: 'assistant', content: 'Halo!' },
        finish_reason: 'stop' }],
    }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  };
  try {
    const res = await worker.fetch(new Request(
      `${ORIGIN}/api/bot/message`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-PB-Bot-Token': 'bot-secret',
        },
        body: JSON.stringify({
          discordId: '123', guildId: 'g', channelId: 'c',
          content: 'siapa yang membuatmu?',
        }),
      }), env, { waitUntil() {} });
    const text = await res.text();
    assert.equal(res.status, 200, text.slice(0, 500));
    assert.equal(JSON.parse(text).reply, 'Halo!', text.slice(0, 500));
    assert.match(sent.messages[0].content, /Arjuna Kelvin Pratama/);
    assert.match(sent.messages[0].content, /Ramah dan santai/);
    assert.match(sent.messages[0].content, /dibuat oleh Arjuna/);
  } finally {
    globalThis.fetch = original;
  }
});

test('bot retry otomatis saat gateway 502', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1', discordId: '123', name: 'User', tier: 'free', status: 'active',
    tokenBalance: 1000, tokenUsed: 0, creditBalance: 1, creditUsed: 0,
  }));
  store.set('link:123', 'u1');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, botToken: 'bot-secret',
      defaultModel: 'pbai/model',
    },
  }));
  let attempts = 0;
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    if (String(url).includes('/chat/completions')) {
      attempts++;
      if (attempts === 1) {
        return new Response(JSON.stringify({
          error: 'backend_unreachable', code: 'backend_unreachable',
        }), { status: 502, headers: { 'Content-Type': 'application/json' } });
      }
      return new Response(JSON.stringify({
        choices: [{ message: { role: 'assistant', content: 'OK pulih' },
          finish_reason: 'stop' }],
      }), { status: 200, headers: { 'Content-Type': 'application/json' } });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const res = await worker.fetch(new Request(
      `${ORIGIN}/api/bot/message`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-PB-Bot-Token': 'bot-secret',
        },
        body: JSON.stringify({
          discordId: '123', guildId: 'g', channelId: 'c', content: 'halo',
        }),
      }), env, { waitUntil() {} });
    assert.equal(res.status, 200);
    assert.equal(attempts, 2, 'gateway dipanggil ulang setelah 502');
    assert.equal((await res.json()).reply, 'OK pulih');
  } finally {
    globalThis.fetch = original;
  }
});

test('cron membalas mention tanpa VPS & payload tidak kosong', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1', discordId: 'u1', name: 'User', tier: 'free', status: 'active',
    tokenBalance: 1000, tokenUsed: 0, creditBalance: 1, creditUsed: 0,
  }));
  store.set('link:u1', 'u1');
  store.set('discord_reqs:g1', '10');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: false,
      botToken: 'bot-secret', defaultModel: 'pbai/model',
      creatorName: 'Arjuna', identityAnswer: 'Dibuat Arjuna',
    },
  }));
  const posts = [];
  const edits = [];
  const calls = [];
  let sentPrompt = null;
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    calls.push(u);
    if (u.endsWith('/users/@me')) {
      return jsonResponseLike({ id: 'bot1' });
    }
    if (u.endsWith('/users/u1')) {
      return jsonResponseLike({ id: 'u1', username: 'kimkimyok' });
    }
    if (u.includes('/users/@me/guilds')) return jsonResponseLike([{ id: 'g1' }]);
    if (u.includes('/guilds/g1/channels')) {
      return jsonResponseLike([{ id: 'c1', type: 0 }]);
    }
    if (u.includes('/channels/c1/messages/') && init.method === 'PATCH') {
      edits.push(JSON.parse(init.body));
      return new Response('{}', { status: 200 });
    }
    if (u.includes('/channels/c1/messages') &&
        (!init.method || init.method === 'GET')) {
      return jsonResponseLike([{
        id: 'm1', author: { id: 'u1', bot: false },
        mentions: [{ id: 'bot1' }], content: '<@bot1> halo bot',
        guild_id: 'g1',
      }]);
    }
    if (u.includes('/chat/completions')) {
      sentPrompt = JSON.parse(init.body);
      // Gateway mengirim SSE seperti chat web.
      return new Response(
        'data: ' + JSON.stringify({
          choices: [{ delta: { content: 'Halo user!' } }],
        }) + '\n\n' +
        'data: ' + JSON.stringify({
          choices: [{ delta: {}, finish_reason: 'stop' }],
        }) + '\n\n' +
        'data: [DONE]\n\n',
        { status: 200, headers: { 'Content-Type': 'text/event-stream' } });
    }
    if (u.includes('/channels/c1/messages') && init.method === 'POST') {
      posts.push(JSON.parse(init.body));
      return new Response(JSON.stringify({ id: 'pending_' + posts.length }), {
        status: 200, headers: { 'Content-Type': 'application/json' },
      });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    assert.ok(calls.some((c) => c.includes('/channels/c1/typing')),
      'indikator mengetik dikirim sebelum jawaban');
    assert.ok(posts.length >= 1);
    assert.match(posts[0].content, /estimasi ~\d+ detik/);
    assert.equal(posts[0].message_reference.message_id, 'm1',
      'jawaban direply ke pesan yang di-tag');
    assert.ok(edits.length >= 1);
    assert.equal(edits[edits.length - 1].content, '<@u1> Halo user!');
    assert.match(sentPrompt.messages[0].content, /@kimkimyok/,
      'model diberi tahu username penanya');
  } finally {
    globalThis.fetch = original;
  }
});

function jsonResponseLike(data) {
  return new Response(JSON.stringify(data), {
    status: 200, headers: { 'Content-Type': 'application/json' },
  });
}

test('antrean per server: user ke-2 diberi nomor antrian & diproses bergiliran', async () => {
  const { store, env } = makeEnv();
  store.set('discord_reqs:g1', '10');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: false,
      botToken: 'bot-secret', defaultModel: 'pbai/model',
    },
  }));
  const posts = [];
  const prompts = [];
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.endsWith('/users/@me')) return jsonResponseLike({ id: 'bot1' });
    if (u.includes('/users/@me/guilds')) return jsonResponseLike([{ id: 'g1' }]);
    if (u.includes('/guilds/g1/channels')) {
      return jsonResponseLike([{ id: 'c1', type: 0 }]);
    }
    if (u.includes('/channels/c1/messages') &&
        (!init.method || init.method === 'GET')) {
      return jsonResponseLike([
        { id: 'm2', author: { id: 'u2', bot: false },
          mentions: [{ id: 'bot1' }], content: '<@bot1> kedua', guild_id: 'g1' },
        { id: 'm1', author: { id: 'u1', bot: false },
          mentions: [{ id: 'bot1' }], content: '<@bot1> pertama', guild_id: 'g1' },
      ]);
    }
    if (u.includes('/chat/completions')) {
      prompts.push(JSON.parse(init.body).messages[1].content);
      return new Response(
        'data: ' + JSON.stringify({
          choices: [{ delta: { content: 'Selesai' } }],
        }) + '\n\n' +
        'data: ' + JSON.stringify({
          choices: [{ delta: {}, finish_reason: 'stop' }],
        }) + '\n\n' +
        'data: [DONE]\n\n',
        { status: 200, headers: { 'Content-Type': 'text/event-stream' } });
    }
    if (u.includes('/channels/c1/messages') && init.method === 'POST') {
      posts.push(JSON.parse(init.body));
      return new Response(JSON.stringify({ id: 'p' + posts.length }), {
        status: 200, headers: { 'Content-Type': 'application/json' },
      });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    const waiting = posts.find((p) => /Menunggu antrian #2/.test(p.content));
    assert.ok(waiting, 'user ke-2 diberi nomor antrian');
    assert.equal(waiting.message_reference.message_id, 'm2',
      'pesan antrian_reply ke pesan yang di-tag');
    assert.equal(prompts.length, 2, 'dua request diproses bergiliran');
    assert.equal(prompts[0], 'pertama');
    assert.equal(prompts[1], 'kedua');
    assert.deepEqual(JSON.parse(store.get('discord_queue:g1') || '[]'), [],
      'antrean server habis');
  } finally {
    globalThis.fetch = original;
  }
});

test('pesan tanpa guild_id tetap memotong req server via channel', async () => {
  const { store, env } = makeEnv();
  store.set('discord_reqs:g1', '10');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: false,
      botToken: 'bot-secret', defaultModel: 'pbai/model',
    },
  }));
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.endsWith('/users/@me')) return jsonResponseLike({ id: 'bot1' });
    if (u.includes('/users/@me/guilds')) {
      return jsonResponseLike([{ id: 'g1', name: 'Server Uji' }]);
    }
    if (u.includes('/guilds/g1/channels')) {
      return jsonResponseLike([{ id: 'c1', type: 0 }]);
    }
    if (u.includes('/channels/c1/messages') &&
        (!init.method || init.method === 'GET')) {
      // Sengaja TANPA guild_id, seperti pesan dari REST Discord.
      return jsonResponseLike([{
        id: 'm1', author: { id: 'u1', bot: false },
        mentions: [{ id: 'bot1' }], content: '<@bot1> halo',
      }]);
    }
    if (u.includes('/chat/completions')) {
      return new Response(
        'data: ' + JSON.stringify({
          choices: [{ delta: { content: 'Halo' } }],
        }) + '\n\n' +
        'data: ' + JSON.stringify({
          choices: [{ delta: {}, finish_reason: 'stop' }],
        }) + '\n\n' +
        'data: [DONE]\n\n',
        { status: 200, headers: { 'Content-Type': 'text/event-stream' } });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    assert.equal(Number(store.get('discord_reqs:g1')), 9,
      'req server berkurang walaupun pesan tanpa guild_id');
    assert.equal(store.get('discord_reqs:c1'), undefined,
      'tidak ada saldo tersesat di key channel');
  } finally {
    globalThis.fetch = original;
  }
});

test('perintah /limit menampilkan jatah & terpakai tanpa memotong req', async () => {
  const { store, env } = makeEnv();
  store.set('discord_reqs:g1', '10');
  store.set('discord_req_total:g1', '20');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: false,
      botToken: 'bot-secret', defaultModel: 'pbai/model',
    },
  }));
  const posts = [];
  let modelCalled = false;
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.endsWith('/users/@me')) return jsonResponseLike({ id: 'bot1' });
    if (u.includes('/users/@me/guilds')) {
      return jsonResponseLike([{ id: 'g1', name: 'Server Uji' }]);
    }
    if (u.includes('/guilds/g1/channels')) {
      return jsonResponseLike([{ id: 'c1', type: 0 }]);
    }
    if (u.includes('/channels/c1/messages') &&
        (!init.method || init.method === 'GET')) {
      return jsonResponseLike([{
        id: 'm1', author: { id: 'u1', bot: false },
        mentions: [{ id: 'bot1' }], content: '<@bot1> /limit',
      }]);
    }
    if (u.includes('/chat/completions')) { modelCalled = true; return new Response('{}', { status: 200 }); }
    if (u.includes('/channels/c1/messages') && init.method === 'POST') {
      posts.push(JSON.parse(init.body));
      return new Response(JSON.stringify({ id: 'p1' }), {
        status: 200, headers: { 'Content-Type': 'application/json' },
      });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    const reply = posts.map((p) => p.content).join('\n');
    assert.match(reply, /Jatah server: 20/);
    assert.match(reply, /Sisa: 10/);
    assert.equal(posts[0].message_reference.message_id, 'm1');
    assert.equal(modelCalled, false, '/limit tidak memanggil model');
    assert.equal(Number(store.get('discord_reqs:g1')), 10,
      '/limit tidak memotong jatah');
  } finally {
    globalThis.fetch = original;
  }
});

test('cron mengirim attachment gambar ke model', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1', discordId: 'u1', name: 'U', tier: 'free', status: 'active',
    tokenBalance: 1000, tokenUsed: 0, creditBalance: 1, creditUsed: 0,
  }));
  store.set('link:u1', 'u1');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: false,
      botToken: 'bot-secret', defaultModel: 'pbai/model',
    },
  }));
  let sentModel = null;
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.endsWith('/users/@me')) return jsonResponseLike({ id: 'bot1' });
    if (u.includes('/users/@me/guilds')) return jsonResponseLike([{ id: 'g1' }]);
    if (u.includes('/guilds/g1/channels')) {
      return jsonResponseLike([{ id: 'c1', type: 0 }]);
    }
    if (u.includes('/channels/c1/messages') && !init.method) {
      return jsonResponseLike([{
        id: 'm1', author: { id: 'u1', bot: false },
        mentions: [{ id: 'bot1' }], content: '<@bot1> apa isi gambar ini',
        guild_id: 'g1',
        attachments: [{
          url: 'https://cdn.discordapp.com/img.png',
          content_type: 'image/png', size: 8,
        }],
      }]);
    }
    if (u.includes('cdn.discordapp.com')) {
      return new Response(new Uint8Array([137, 80, 78, 71]), { status: 200 });
    }
    if (u.includes('/chat/completions')) {
      sentModel = JSON.parse(init.body);
      return jsonResponseLike({
        choices: [{ message: { role: 'assistant', content: 'Ada kucing.' },
          finish_reason: 'stop' }],
      });
    }
    if (u.includes('/typing')) return new Response('', { status: 200 });
    if (u.includes('/channels/c1/messages') && init.method === 'POST') {
      return jsonResponseLike({ id: 'p1' });
    }
    return jsonResponseLike({});
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    assert.ok(sentModel, 'model dipanggil');
    const user = sentModel.messages[1];
    assert.ok(Array.isArray(user.content), 'content multimodal');
    assert.ok(user.content.some((p) => p.type === 'image_url' &&
      String(p.image_url.url).startsWith('data:image/png;base64,')));
  } finally {
    globalThis.fetch = original;
  }
});

test('cron mendaftarkan slash command /pbai untuk balasan instan', async () => {
  const { store, env } = makeEnv();
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, botToken: 'bot-secret',
      applicationId: 'app1',
    },
  }));
  let commandBody = null;
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.includes('/applications/app1/commands') && init.method === 'PUT') {
      commandBody = JSON.parse(init.body);
      return new Response('[]', { status: 200 });
    }
    if (u.endsWith('/users/@me')) return jsonResponseLike({ id: 'bot1' });
    if (u.includes('/users/@me/guilds')) return jsonResponseLike([]);
    return new Response('{}', { status: 200 });
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    assert.ok(commandBody, 'command terdaftar otomatis');
    assert.equal(commandBody[0].name, 'pbai');
    assert.equal(commandBody[0].options[0].name, 'prompt');
  } finally {
    globalThis.fetch = original;
  }
});

test('cron mendaftarkan server tempat bot dipasang walau belum ditag', async () => {
  const { store, env } = makeEnv();
  store.set('config', JSON.stringify({
    discordBot: { enabled: true, chat: true, botToken: 'bot-secret' },
  }));
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    const u = String(url);
    if (u.endsWith('/users/@me')) return jsonResponseLike({ id: 'bot1' });
    if (u.includes('/users/@me/guilds')) {
      return jsonResponseLike([{ id: 'g9', name: 'Server Baru' }]);
    }
    if (u.includes('/guilds/g9/channels')) return jsonResponseLike([]);
    if (u.includes('/channels/')) return jsonResponseLike([]);
    return new Response('{}', { status: 200 });
  };
  try {
    const pending = [];
    await worker.scheduled({}, env, { waitUntil(p) { pending.push(p); } });
    await Promise.all(pending);
    const got = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/discord-servers`,
      { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
    const body = await got.json();
    assert.ok(body.servers.some((s) =>
      s.id === 'g9' && s.name === 'Server Baru'),
      'server muncul walau belum ada mention');
  } finally {
    globalThis.fetch = original;
  }
});

test('admin sync daftar server dari Discord', async () => {
  const { store, env } = makeEnv();
  store.set('config', JSON.stringify({
    discordBot: { enabled: true, botToken: 'bot-secret' },
  }));
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    if (String(url).includes('/users/@me/guilds')) {
      return jsonResponseLike([{ id: 'g10', name: 'Server Sync' }]);
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const res = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/discord-servers/sync`, {
        method: 'POST', headers: { 'X-Admin-Key': ADMIN_KEY },
      }), env);
    assert.equal(res.status, 200);
    assert.equal((await res.json()).synced, 1);
    const got = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/discord-servers`,
      { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
    assert.ok((await got.json()).servers.some((s) => s.id === 'g10'));
  } finally {
    globalThis.fetch = original;
  }
});

test('admin mendaftarkan server Discord + nominal req manual', async () => {
  const { store, env } = makeEnv();
  const add = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/discord-servers`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        action: 'add', id: 'srv-1', name: 'Server A', addReq: 50,
      }),
    }), env);
  assert.equal(add.status, 200);
  const added = await add.json();
  assert.equal(added.server.name, 'Server A');
  assert.equal(added.balance, 70); // jatah awal 20 + tambahan 50

  const got = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/discord-servers`,
    { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
  assert.equal(got.status, 200);
  const list = await got.json();
  assert.equal(list.servers[0].id, 'srv-1');
  assert.equal(list.servers[0].remaining, 70);

  const set = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/discord-servers`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({ action: 'add', id: 'srv-1', setReq: 5 }),
    }), env);
  assert.equal((await set.json()).balance, 5);
});

test('admin bisa menambah req server secara manual', async () => {
  const { store, env } = makeEnv();
  store.set('discord_reqs:guild-7', '5');
  const res = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/bot-access`, {
      method: 'POST',
      headers: {
        'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
      },
      body: JSON.stringify({ type: 'guild', id: 'guild-7', addReq: 25 }),
    }), env);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.added, 25);
  assert.equal(body.balance, 30);
  assert.equal(Number(store.get('discord_reqs:guild-7')), 30);
});

test('ban user mengirim pesan ke Discord', async () => {
  const { store, env } = makeEnv();
  store.set('bot_access', JSON.stringify({
    users: {
      '123': {
        count: 3, lastSeen: Date.now(), banned: false,
        channelId: 'c1',
      },
    },
    channels: {},
  }));
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, botToken: 'bot-secret', botSecretKey: 'bot-api-key',
    },
  }));
  const sent = [];
  const original = globalThis.fetch;
  globalThis.fetch = async (url, init = {}) => {
    const u = String(url);
    if (u.includes('/users/@me/channels')) {
      return new Response(JSON.stringify({ id: 'dm1' }), {
        status: 200, headers: { 'Content-Type': 'application/json' },
      });
    }
    if (u.includes('/channels/dm1/messages') && init.method === 'POST') {
      sent.push(JSON.parse(init.body));
      return new Response('{}', { status: 200 });
    }
    return new Response('{}', { status: 200 });
  };
  try {
    const res = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/bot-access`, {
        method: 'POST',
        headers: {
          'X-Admin-Key': ADMIN_KEY, 'Content-Type': 'application/json',
        },
        body: JSON.stringify({ type: 'user', id: '123', banned: true }),
      }), env);
    assert.equal(res.status, 200);
    assert.equal(sent.length, 1);
    assert.match(sent[0].content, /<@123>/);
    assert.match(sent[0].content, /diblokir/);
  } finally {
    globalThis.fetch = original;
  }
});

test('kuota channel habis ditolak tanpa memanggil model', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1', discordId: 'u1', name: 'U', tier: 'free', status: 'active',
    tokenBalance: 1000, tokenUsed: 0, creditBalance: 1, creditUsed: 0,
  }));
  store.set('link:u1', 'u1');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, chat: true, verificationRequired: false,
      botToken: 'bot-secret', defaultModel: 'pbai/model', rpmPerUser: 10,
    },
  }));
  // Channel sudah habis kuota — req bukan milik user.
  store.set('discord_reqs:g', '0');
  let modelCalled = false;
  const original = globalThis.fetch;
  globalThis.fetch = async (url) => {
    const u = String(url);
    if (u.includes('/chat/completions')) modelCalled = true;
    return new Response('{}', { status: 200 });
  };
  try {
    const res = await worker.fetch(new Request(
      `${ORIGIN}/api/bot/message`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'X-PB-Bot-Token': 'bot-secret',
        },
        body: JSON.stringify({
          discordId: 'u1', guildId: 'g', channelId: 'c',
          content: 'halo',
        }),
      }), env, { waitUntil() {} });
    assert.equal(res.status, 200);
    const body = await res.json();
    assert.match(body.reply, /server ini sudah habis/);
    assert.equal(modelCalled, false, 'model tidak dipanggil saat kuota habis');
  } finally {
    globalThis.fetch = original;
  }
});

test('telemetry mencatat request bot sebagai BOT bukan WEB', async () => {
  const { store, env } = makeEnv();
  store.set('account:u1', JSON.stringify({
    id: 'u1', discordId: 'u1', name: 'U', tier: 'free', status: 'active',
    tokenBalance: 1000000, tokenUsed: 0, creditBalance: 5, creditUsed: 0,
  }));
  store.set('link:u1', 'u1');
  store.set('config', JSON.stringify({
    discordBot: {
      enabled: true, botToken: 'bot-secret', defaultModel: 'uji:m:free',
    },
  }));
  store.set('mgr_servers', JSON.stringify([{
    id: 'srv', baseUrl: 'https://upstream.example/v1', enabled: true,
  }]));
  store.set('server_models', JSON.stringify([{
    modelId: 'uji:m:free', backendModelId: 'm', name: 'Model Uji',
    serverId: 'srv', tierAccess: ['free', 'vip', 'pro'], pricing: {},
    enabled: true, active: true, contextSize: 8192, maxOutput: 1024,
  }]));
  const original = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify({
    id: 'c1', object: 'chat.completion',
    choices: [{ index: 0, message: { role: 'assistant', content: 'OK' },
      finish_reason: 'stop' }],
    usage: { prompt_tokens: 2, completion_tokens: 1, total_tokens: 3 },
  }), { status: 200, headers: { 'Content-Type': 'application/json' } });
  try {
    const res = await worker.fetch(new Request(
      `${ORIGIN}/api/gateway/chat/completions`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: 'Bearer discord-bot',
          'X-PB-Bot-Token': 'bot-secret',
          'X-PB-Discord-Id': 'u1',
        },
        body: JSON.stringify({
          model: 'uji:m:free',
          messages: [{ role: 'user', content: 'halo' }],
        }),
      }), env);
    assert.equal(res.status, 200);
    const tel = await worker.fetch(new Request(
      `${ORIGIN}/api/admin/telemetry`,
      { headers: { 'X-Admin-Key': ADMIN_KEY } }), env);
    const body = await tel.json();
    assert.equal(body.feed[0].source, 'BOT');
    assert.ok(body.botRequests >= 1);
  } finally {
    globalThis.fetch = original;
  }
});

test('admin menyimpan konfigurasi bot; token tidak bocor', async () => {
  const { store, env } = makeEnv();
  const patch = await worker.fetch(new Request(
    `${ORIGIN}/api/admin/config`, {
      method: 'PATCH',
      headers: {
        'X-Admin-Key': ADMIN_KEY,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        discordBot: {
          enabled: true,
          rpmPerUser: 7,
          defaultModel: 'pbai/model',
          allowedModels: ['pbai/model'],
          allowedUserIds: ['123'],
          botToken: 'rahasia-bot',
        },
      }),
    }), env);
  assert.equal(patch.status, 200);
  const get = await worker.fetch(new Request(`${ORIGIN}/api/admin/config`, {
    headers: { 'X-Admin-Key': ADMIN_KEY },
  }), env);
  const cfg = await get.json();
  assert.equal(cfg.discordBot.enabled, true);
  assert.equal(cfg.discordBot.rpmPerUser, 7);
  assert.deepEqual(cfg.discordBot.allowedModels, ['pbai/model']);
  assert.equal(cfg.discordBot.hasBotToken, true);
  assert.equal(cfg.discordBot.botToken, '');
  assert.ok(!JSON.stringify(cfg).includes('rahasia-bot'));
});
