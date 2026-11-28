/**
 * PiercingBlow Discord bot gateway — mode mention / reply pesan.
 *
 * Jalankan:
 *   DISCORD_BOT_TOKEN=... PB_BOT_SECRET=... PB_ORIGIN=https://piercingblow.ai.id \
 *     node tools/discord_bot_gateway.mjs
 *
 * Bot akan membalas ketika:
 *  - pesan men-tag bot (@NamaBot), atau
 *  - pesan adalah balasan (reply) ke pesan bot.
 *
 * Semua aturan (verifikasi, ban user/channel, RPM, model, persona) ada di
 * worker — script ini hanya jembatan Discord Gateway <-> worker.
 */

const TOKEN = String(process.env.DISCORD_BOT_TOKEN || '').trim();
const PB_SECRET = String(process.env.PB_BOT_SECRET || '').trim();
const PB_ORIGIN = String(process.env.PB_ORIGIN || 'https://piercingblow.ai.id')
  .replace(/\/+$/, '');

if (!TOKEN || !PB_SECRET) {
  console.error('DISCORD_BOT_TOKEN dan PB_BOT_SECRET wajib diisi.');
  process.exit(1);
}

const GATEWAY = 'wss://gateway.discord.gg/?v=10&encoding=json';
const INTENTS = 1 | 512 | 32768; // GUILDS | GUILD_MESSAGES | MESSAGE_CONTENT
let botId = '';
let seq = null;
let ws = null;
let heartbeat = null;

async function discordApi(path, init = {}) {
  return fetch('https://discord.com/api/v10' + path, {
    ...init,
    headers: {
      Authorization: `Bot ${TOKEN}`,
      ...(init.headers || {}),
    },
  });
}

async function sendReply(channelId, reply, image) {
  const body = image
    ? await (async () => {
        const bytes = Uint8Array.from(atob(image), (c) => c.charCodeAt(0));
        const form = new FormData();
        form.append('payload_json', JSON.stringify({
          content: String(reply || '').slice(0, 1800),
        }));
        form.append('files[0]', new Blob([bytes], { type: 'image/png' }),
          'image.png');
        return form;
      })()
    : JSON.stringify({ content: String(reply || '').slice(0, 1900) });
  const headers = image ? {} : { 'Content-Type': 'application/json' };
  const res = await discordApi(`/channels/${channelId}/messages`, {
    method: 'POST',
    headers,
    body,
  });
  if (!res.ok) {
    console.error('Discord reply failed:', res.status,
      (await res.text()).slice(0, 200));
  }
}

async function askWorker(message, content) {
  const res = await fetch(`${PB_ORIGIN}/api/bot/message`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-PB-Bot-Token': PB_SECRET,
    },
    body: JSON.stringify({
      discordId: String(message.author.id || ''),
      guildId: String(message.guild_id || ''),
      channelId: String(message.channel_id || ''),
      content: String(content || '').slice(0, 8000),
    }),
    signal: AbortSignal.timeout(90000),
  });
  if (!res.ok) return { reply: 'Bot sedang tidak bisa menjawab.', image: '' };
  return await res.json();
}

async function onMessageCreate(message) {
  if (!botId || message.author?.bot || message.author?.id === botId) return;
  const mentioned = (message.mentions || []).some((m) => m.id === botId);
  const replyToBot =
    message.referenced_message?.author?.id === botId;
  if (!mentioned && !replyToBot) return;
  let content = String(message.content || '')
    .replace(new RegExp(`<@!?${botId}>`, 'g'), '')
    .trim();
  if (!content && replyToBot) {
    content = String(message.referenced_message?.content || '').trim();
  }
  if (!content) return;
  try {
    const out = await askWorker(message, content);
    await sendReply(message.channel_id, out.reply, out.image);
  } catch (error) {
    console.error('Gateway handler error:', error);
  }
}

function connect() {
  ws = new WebSocket(GATEWAY);
  ws.addEventListener('open', () =>
    console.log('[bot] terhubung ke Discord gateway'));

  ws.addEventListener('message', (event) => {
    let packet;
    try {
      packet = JSON.parse(String(event.data));
    } catch (_) {
      return;
    }
    if (packet.s !== null && packet.s !== undefined) seq = packet.s;
    if (packet.op === 10) {
      const interval = Number(packet.d.heartbeat_interval) || 45000;
      if (heartbeat) clearInterval(heartbeat);
      heartbeat = setInterval(() => {
        if (ws?.readyState === WebSocket.OPEN) {
          ws.send(JSON.stringify({ op: 1, d: seq }));
        }
      }, interval);
      ws.send(JSON.stringify({
        op: 2,
        d: {
          token: TOKEN,
          intents: INTENTS,
          properties: {
            $os: 'linux', $browser: 'piercingblow-bot', $device: 'piercingblow-bot',
          },
        },
      }));
    } else if (packet.op === 0 && packet.t === 'READY') {
      botId = String(packet.d?.user?.id || '');
      console.log('[bot] ready sebagai', botId);
    } else if (packet.op === 0 && packet.t === 'MESSAGE_CREATE') {
      void onMessageCreate(packet.d);
    } else if (packet.op === 9) {
      console.warn('[bot] invalid session — reconnect');
      ws.close();
    } else if (packet.op === 7) {
      ws.close();
    }
  });

  ws.addEventListener('close', () => {
    if (heartbeat) clearInterval(heartbeat);
    console.warn('[bot] terputus — reconnect 5s');
    setTimeout(connect, 5000);
  });
  ws.addEventListener('error', (error) =>
    console.error('[bot] websocket error:', error?.message || error));
}

connect();
