const BASE = 'https://piercingblow.ai.id';
const SESSION = process.env.PB_SESSION;
if (!SESSION) {
  console.error('Set PB_SESSION to the Discord session token from the web app.');
  process.exit(1);
}

const auth = { Authorization: `Bearer ${SESSION}`, 'Content-Type': 'application/json' };

async function get(path) {
  const res = await fetch(BASE + path, { headers: auth });
  const text = await res.text();
  let body;
  try { body = JSON.parse(text); } catch { body = text.slice(0, 300); }
  return { status: res.status, body };
}

(async () => {
  const me = await get('/api/auth/me');
  console.log('AUTH', JSON.stringify({
    status: me.status,
    user: me.body && me.body.user && me.body.user.username,
    account: me.body && me.body.account && {
      id: me.body.account.id,
      tier: me.body.account.tier,
      tokenUsed: me.body.account.tokenUsed,
      creditUsed: me.body.account.creditUsed,
    },
    error: me.status !== 200 ? me.body : undefined,
  }));
  if (me.status !== 200) return;

  const beforeQuota = await get('/api/auth/request-quota');
  const models = await get('/api/gateway/models');
  const list = (models.body && models.body.data) || [];
  console.log('MODELS', JSON.stringify({
    status: models.status,
    count: list.length,
    first: list.slice(0, 5).map((m) => m.id),
  }));
  const cfg = await (await fetch(BASE + '/api/auth/config', { headers: auth })).json();
  const modelsFull = (cfg.models || []).filter((m) => m.rpmEnabled !== false);
  const chosen = process.env.PB_MODEL ||
    (modelsFull.find((m) => /mimo/i.test(m.name || m.modelId)) || modelsFull[0] || {}).modelId;
  const model = list.find((m) => m.id === chosen) ||
    list.find((m) => /flint/i.test(m.name || m.id)) || list[0];
  if (!model) { console.log('NO_MODEL'); return; }

  const res = await fetch(BASE + '/api/gateway/v1/chat/completions', {
    method: 'POST',
    headers: { ...auth, Accept: 'text/event-stream' },
    body: JSON.stringify({
      model: model.id,
      messages: [
        { role: 'system', content: 'Jawab singkat dalam bahasa Indonesia.' },
        { role: 'user', content: 'Jelaskan std atomic dalam 2 kalimat.' },
      ],
      stream: true,
    }),
  });
  const headerMax = res.headers.get('x-max-tokens');
  const text = await res.text();
  console.log('CHAT', JSON.stringify({
    model: model.id,
    status: res.status,
    sent_max_tokens: headerMax,
    has_answer: /"content":"[^"]{20,}/.test(text),
    finish_reason_stop: /"finish_reason":"stop"/.test(text),
    finish_reason_length: /"finish_reason":"length"/.test(text),
    error: res.status !== 200 ? text.slice(0, 300) : undefined,
  }));

  const afterQuota = await get('/api/auth/request-quota');
  const afterMe = await get('/api/auth/me');
  const beforeModels = (beforeQuota.body && beforeQuota.body.models) || {};
  const afterModels = (afterQuota.body && afterQuota.body.models) || {};
  console.log('BILLING', JSON.stringify({
    rpm_before: beforeModels[model.id] || null,
    rpm_after: afterModels[model.id] || null,
    tokenUsed_before: me.body.account && me.body.account.tokenUsed,
    tokenUsed_after: afterMe.body.account && afterMe.body.account.tokenUsed,
    creditUsed_before: me.body.account && me.body.account.creditUsed,
    creditUsed_after: afterMe.body.account && afterMe.body.account.creditUsed,
  }));
})().catch((e) => console.error('FATAL', e));
