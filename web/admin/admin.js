'use strict';
const $ = (id) => document.getElementById(id);

// Jam real-time di header dashboard.
function tickAdminClock() {
  const el = $('adminClock');
  if (el) {
    el.textContent = new Date().toLocaleTimeString('id-ID', {
      hour12: false, hour: '2-digit', minute: '2-digit', second: '2-digit'
    });
  }
}
tickAdminClock();
setInterval(tickAdminClock, 1000);
// Admin key sengaja TIDAK disimpan di sessionStorage/localStorage: setelah
// login hanya ada di memori tab dan langsung dihapus dari input.
let adminKey = '';
let config = null;

// ── Navigasi sidebar ────────────────────────────────────────────────────
// Setiap menu menampilkan satu view; tidak ada scroll panjang ke bawah.
// View terakhir disimpan per-tab supaya reload tidak balik ke halaman awal.
const ADMIN_VIEWS = {
  server: 'Server & model',
  providers: 'Provider API',
  accounts: 'Akun',
  discord: 'Login Discord',
  socials: 'Media sosial',
  tiers: 'Tier & kuota',
  plans: 'Subscribe & ACC',
  orderlogs: 'Log ACC',
  bot: 'API bot',
  health: 'Health & usage',
  logs: 'Log',
  devices: 'Perangkat & IP',
  prompt: 'System prompt',
  skills: 'Model skills',
  update: 'Update & Download',
};
let currentView = 'server';

function showView(name) {
  if (!ADMIN_VIEWS[name]) name = 'server';
  currentView = name;
  document.querySelectorAll('.view').forEach((el) => {
    el.classList.toggle('active', el.id === 'view-' + name);
  });
  document.querySelectorAll('.nav-item').forEach((el) => {
    const active = el.dataset.view === name;
    el.classList.toggle('active', active);
    if (active) el.setAttribute('aria-current', 'page');
    else el.removeAttribute('aria-current');
  });
  const main = $('viewContainer') || $('viewTitle')?.closest('main');
  if (main) main.scrollTop = 0;
  const title = $('viewTitle');
  if (title) title.textContent = ADMIN_VIEWS[name];
  sessionStorage.setItem('pb_admin_view', name);
  if (name === 'server') {
    loadGatewayData(true).then(() => loadAllManagers());
  } else if (name === 'providers') {
    if (!$('apModelRows').querySelector('.ap-model-row')) {
      appendProviderModelRow({});
    }
    updateApiEndpointPreview();
    loadApiProviders();
  } else if (name === 'health') {
    loadHealthMetrics();
  } else if (name === 'logs') {
    loadApiKeyLogs();
    loadUsageLogs();
    loadApiKeys();
    loadAccountUsage();
  } else if (name === 'devices') {
    loadDeviceLogs();
  } else if (name === 'orderlogs') {
    loadOrderLogs();
  } else if (name === 'plans') {
    loadPlansAdmin();
    loadPlanOrders(ordersFilter);
  } else if (name === 'bot') {
    loadKeyModelAccess();
    loadDiscordBotConfig();
  } else if (name === 'update') {
    loadUpdateConfig();
  } else if (name === 'skills') {
    loadModelSkills();
  }
}

// Endpoint callback OAuth Discord yang harus didaftarkan di Discord Portal.
const DEFAULT_REDIRECT_URI = window.location.origin + '/auth/discord';

// API selalu ke domain ini sendiri. Dulu ada kolom "Worker URL" yang bisa
// diarahkan ke server lain — dihapus supaya ADMIN_KEY tidak mungkin dikirim
// ke host asing (phishing/pencurian key).
function apiUrl(path) {
  return path;
}

function setStatus(el, msg, ok) {
  el.textContent = msg;
  el.className = 'status' + (ok === true ? ' ok' : ok === false ? ' err' : '');
}

async function api(method, path, body) {
  const res = await fetch(apiUrl(path), {
    method,
    headers: {
      'Content-Type': 'application/json',
      'X-Admin-Key': adminKey,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  let data = null;
  let text = '';
  try {
    text = await res.text();
    data = JSON.parse(text);
  } catch (_) {}
  if (!res.ok) {
    const detail = (data && data.error) ||
      (text ? text.slice(0, 200) : ('HTTP ' + res.status));
    const error = new Error(detail);
    error.status = res.status;
    throw error;
  }
  return data || {};
}

/// Worker lama belum punya endpoint fitur baru. Jangan tampilkan error mentah
/// "Unknown admin endpoint" ke admin — beri petunjuk + pakai data fallback.
function isMissingEndpoint(error) {
  const message = String((error && error.message) || error || '').toLowerCase();
  return (error && error.status === 404) ||
    message.includes('unknown admin endpoint');
}

// ── Model skills (upload file Markdown, admin only) ────────────────────
// Kategori ditentukan SERVER dari nama file/folder — admin tinggal upload.
async function loadModelSkills() {
  const status = $('skillStatus');
  try {
    const skillData = await api('GET', '/api/admin/model-skills');
    const skills = Array.isArray(skillData.skills) ? skillData.skills : [];
    const rows = $('skillRows');
    rows.innerHTML = skills.length ? skills.map((s) => {
      const created = s.createdAt
        ? new Date(s.createdAt).toLocaleString() : '—';
      const source = s.filename || s.modelId || 'kategori';
      return '<tr>' +
        '<td>' + escapeHtml(s.name || 'skill') + '</td>' +
        '<td><span class="cyber-badge">' + escapeHtml(s.category || '-') + '</span></td>' +
        '<td class="mono">' + escapeHtml(source) + '</td>' +
        '<td>' + escapeHtml(created) + '</td>' +
        '<td><button class="danger" data-skill-del="' +
          escapeAttr(s.id) + '">Hapus</button></td>' +
        '</tr>';
    }).join('')
      : '<tr><td colspan="5" class="hint">Belum ada skill tersimpan.</td></tr>';
    setStatus(status, skills.length + ' skill tersimpan', true);
  } catch (e) {
    setStatus(status, String((e && e.message) || e), false);
  }
}

// Daftar model publik yang sama persis dengan yang dilihat user di aplikasi
// (/api/auth/config). Dipakai semua dropdown model di dashboard supaya
// jumlah dan id-nya tidak pernah berbeda dengan halaman web.
async function publicModelOptions() {
  const cfg = await api('GET', '/api/auth/config');
  const models = Array.isArray(cfg && cfg.models) ? cfg.models : [];
  const seen = new Set();
  const out = [];
  for (const m of models) {
    const id = String((m && m.modelId) || '').trim();
    if (!id || seen.has(id)) continue;
    seen.add(id);
    // `aliases` = id lain yang diterima gateway untuk model yang sama
    // (id publik lama / nama backend), supaya centang lama tidak hilang.
    const aliases = [id, String((m && m.backendModelId) || '').trim()]
      .filter((v, i, arr) => v && arr.indexOf(v) === i);
    out.push({ id, label: String((m && m.name) || id), aliases });
  }
  return out;
}

// Opsi model terakhir yang dirender, dipakai saat menyimpan supaya id lama
// yang sudah dicentang admin tidak berubah bentuk.
let keyModelOptions = [];

// Akses model untuk API key — SATU pengaturan global (bukan per key).
async function loadKeyModelAccess() {
  const box = $('keyAllowedModels');
  if (!box) return;
  try {
    const options = await publicModelOptions();
    keyModelOptions = options;
    const allowed = Array.isArray(config.apiKeyAllowedModels)
      ? config.apiKeyAllowedModels : [];
    box.innerHTML = options.map((o) =>
      '<label class="switch" style="margin:2px 0">' +
      '<input type="checkbox" data-key-model value="' + escapeAttr(o.id) + '"' +
      ((o.aliases || [o.id]).some((a) => allowed.includes(a))
        ? ' checked' : '') + '>' +
      '<span>' + escapeHtml(o.label) + ' <span class="mono">' +
      escapeHtml(o.id) + '</span></span></label>'
    ).join('') || '<span class="hint">Belum ada model di dashboard.</span>';
    $('cfgKeyModelsRestricted').checked = !!config.apiKeyModelsRestricted;
  } catch (e) {
    setStatus($('keyModelAccessStatus'), String((e && e.message) || e), false);
  }
}

$('saveKeyModelAccess').addEventListener('click', async () => {
  const checked = new Set(Array.from($('keyAllowedModels').querySelectorAll(
    'input[data-key-model]:checked')).map((el) => el.value));
  const previous = Array.isArray(config.apiKeyAllowedModels)
    ? config.apiKeyAllowedModels : [];
  const allowed = [];
  for (const o of keyModelOptions) {
    if (!checked.has(o.id)) continue;
    // Pertahankan id lama yang sudah tersimpan (alias/backend) agar
    // pembatasan yang sudah jalan tidak berubah bentuk.
    const keep = (o.aliases || []).find((a) => previous.includes(a));
    allowed.push(keep || o.id);
  }
  try {
    await api('PATCH', '/api/admin/config', {
      apiKeyModelsRestricted: $('cfgKeyModelsRestricted').checked,
      apiKeyAllowedModels: allowed,
    });
    await loadConfig();
    await loadKeyModelAccess();
    setStatus($('keyModelAccessStatus'),
      'Akses API key disimpan — berlaku untuk semua key.', true);
  } catch (e) {
    setStatus($('keyModelAccessStatus'), String((e && e.message) || e), false);
  }
});

// Konfigurasi Bot Discord (admin only; token tetap di server).
// Ambil model langsung dari endpoint — tidak bergantung tab yang pernah
// dibuka, supaya dropdown bot selalu terisi.
async function dbModelOptions() {
  try {
    return await publicModelOptions();
  } catch (_) {
    return [];
  }
}

async function loadDbAccess() {
  const box = $('dbAccessRows');
  if (!box) return;
  try {
    const data = await api('GET', '/api/admin/discord-servers');
    const servers = Array.isArray(data.servers) ? data.servers : [];
    box.innerHTML = servers.map((g) => {
      const icon = g.icon
        ? '<img src="' + escapeAttr(g.icon) +
          '" width="26" height="26" style="border-radius:8px;object-fit:cover">'
        : '<span style="display:inline-flex;width:26px;height:26px;' +
          'align-items:center;justify-content:center;border-radius:8px;' +
          'background:rgba(0,229,255,.14);color:var(--accent);font-weight:800">' +
          escapeHtml((g.name || '?').substring(0, 1).toUpperCase()) + '</span>';
      return '<tr data-server-search="' +
        escapeAttr(((g.name || '') + ' ' + g.id).toLowerCase()) + '">' +
        '<td><span style="display:flex;align-items:center;gap:8px">' + icon +
        '<span>' + escapeHtml(g.name || g.id) + '</span></span></td>' +
        '<td class="mono">' + escapeHtml(g.id) + '</td>' +
        '<td><b style="color:var(--accent)">' +
        Number(g.remaining || 0) + '</b> req Discord</td>' +
        '<td>' + Number(g.count || 0) +
        (g.banned ? ' · <b style="color:var(--red)">BANNED</b>' : '') + '</td>' +
        '<td>' + escapeHtml(g.lastSeen
          ? new Date(g.lastSeen).toLocaleString('id-ID') : '—') + '</td>' +
        '<td><input type="number" min="1" step="10" style="width:72px" ' +
        'placeholder="+ req" data-db-add-req="' + escapeAttr(g.id) + '"> ' +
        '<button data-db-add-req-btn="' + escapeAttr(g.id) + '">Tambah</button> ' +
        '<button data-db-ban="guild|' + escapeAttr(g.id) + '">' +
        (g.banned ? 'Unban' : 'Ban') + '</button> ' +
        '<button class="danger" data-db-remove="guild|' +
        escapeAttr(g.id) + '">Hapus</button></td></tr>';
    }).join('') ||
      '<tr data-server-empty><td colspan="6">' +
      'Belum ada server terdaftar — daftarkan di bawah.</td></tr>';
    applyServerFilter();
  } catch (e) {
    box.innerHTML = '<tr><td colspan="6">' +
      escapeHtml(String((e && e.message) || e)) + '</td></tr>';
  }
}

/// Cari server di tabel Server Manager.
function applyServerFilter() {
  const box = $('dbAccessRows');
  const input = $('dbServerSearch');
  if (!box || !input) return;
  const q = input.value.trim().toLowerCase();
  let visible = 0;
  box.querySelectorAll('tr[data-server-search]').forEach((tr) => {
    const show = !q || String(tr.dataset.serverSearch || '').includes(q);
    tr.style.display = show ? '' : 'none';
    if (show) visible++;
  });
  const empty = box.querySelector('tr[data-server-empty]');
  if (empty) empty.style.display = visible ? 'none' : '';
}

const serverSearchEl = $('dbServerSearch');
if (serverSearchEl) serverSearchEl.addEventListener('input', applyServerFilter);

/// Tarik daftar server dari Discord (tempat bot dipasang) ke dashboard.
async function syncBotServers() {
  try {
    const r = await api('POST', '/api/admin/discord-servers/sync', {});
    return Number(r.synced || 0);
  } catch (e) {
    setStatus($('dbStatus'),
      'Sync server gagal: ' + String((e && e.message) || e), false);
    return 0;
  }
}

$('refreshDbAccess').addEventListener('click', async () => {
  const n = await syncBotServers();
  await loadDbAccess();
  setStatus($('dbStatus'),
    n ? n + ' server tersinkron dari Discord.' : 'Daftar server diperbarui.',
    true);
});
$('dbAccessRows').addEventListener('click', async (ev) => {
  const addBtn = ev.target.closest('[data-db-add-req-btn]');
  if (addBtn) {
    const id = addBtn.dataset.dbAddReqBtn;
    const input = $('dbAccessRows').querySelector(
      '[data-db-add-req="' + id + '"]');
    const amount = Number(input && input.value) || 0;
    if (amount <= 0) {
      setStatus($('dbStatus'), 'Isi jumlah req yang mau ditambah.', false);
      return;
    }
    try {
      const result = await api('POST', '/api/admin/discord-servers', {
        action: 'add', id, addReq: amount,
      });
      await loadDbAccess();
      setStatus($('dbStatus'),
        'Ditambah ' + result.added + ' req — saldo ' + result.balance + '.',
        true);
    } catch (e) {
      setStatus($('dbStatus'), String((e && e.message) || e), false);
    }
    return;
  }
  const btn = ev.target.closest('[data-db-ban],[data-db-remove]');
  if (!btn) return;
  const raw = btn.dataset.dbBan || btn.dataset.dbRemove;
  const [type, id] = raw.split('|');
  const removing = !!btn.dataset.dbRemove;
  const banned = !!(btn.dataset.dbBan && !btn.textContent.includes('Unban'));
  try {
    if (type === 'guild') {
      await api('POST', '/api/admin/discord-servers', {
        action: removing ? 'remove' : 'ban',
        id,
        banned,
      });
    } else {
      await api('POST', '/api/admin/bot-access', {
        type, id, remove: removing, banned,
      });
    }
    await loadDbAccess();
    setStatus($('dbStatus'), removing
      ? 'Server dihapus dari daftar.'
      : (banned
        ? (type === 'user'
          ? 'User di-ban — pesan ban sudah dikirim ke Discord.'
          : (type === 'guild' ? 'Server di-ban.' : 'Channel di-ban.'))
        : 'Ban dicabut.'),
      true);
  } catch (e) {
    setStatus($('dbStatus'), String((e && e.message) || e), false);
  }
});

$('addDiscordServer')?.addEventListener('click', async () => {
  const id = ($('discordServerId')?.value || '').trim();
  const name = ($('discordServerName')?.value || '').trim();
  const req = Number($('discordServerReq')?.value) || 0;
  if (!id || !name) {
    setStatus($('dbStatus'), 'ID & nama server wajib diisi.', false);
    return;
  }
  try {
    const result = await api('POST', '/api/admin/discord-servers', {
      action: 'add', id, name,
      ...(req > 0 ? { setReq: req } : {}),
    });
    $('discordServerId').value = '';
    $('discordServerName').value = '';
    $('discordServerReq').value = '';
    await loadDbAccess();
    setStatus($('dbStatus'),
      'Server "' + name + '" terdaftar — saldo ' + result.balance + ' req.',
      true);
  } catch (e) {
    setStatus($('dbStatus'), String((e && e.message) || e), false);
  }
});

let dbPollTimer = null;
function startBotUserPolling() {
  if (dbPollTimer) return;
  dbPollTimer = setInterval(() => {
    if (typeof currentView === 'undefined' || currentView !== 'bot') return;
    const box = $('dbAccessRows');
    if (box && document.activeElement &&
        document.activeElement.closest('#dbAccessRows')) return;
    loadDbAccess();
  }, 5000);
}

async function loadDiscordBotConfig() {
  const bot = (config && config.discordBot) || {};
  const set = (id, v) => { const el = $(id); if (el) el.value = v || ''; };
  set('dbAppId', bot.applicationId);
  set('dbPublicKey', bot.hasPublicKey ? (bot.publicKey || '') : '');
  set('dbBotToken', '');
  const tokenField = $('dbBotToken');
  if (tokenField) tokenField.placeholder = bot.hasBotToken
    ? 'Tersimpan — kosongkan = tidak diubah' : 'Masukkan bot token';
  set('dbRpm', bot.rpmPerUser || 10);
  $('dbRpmPeriod').value = String(bot.rpmPeriodSeconds || 86400);
  $('dbEnabled').checked = !!bot.enabled;
  $('dbVerify').checked = bot.verificationRequired !== false;
  $('dbChat').checked = bot.chat !== false;
  $('dbImage').checked = bot.image !== false;
  set('dbUsers', (bot.allowedUserIds || []).join('\n'));
  set('dbGuilds', (bot.allowedGuildIds || []).join('\n'));
  set('dbChannels', (bot.allowedChannelIds || []).join('\n'));
  set('dbCreator', bot.creatorName || 'Arjuna Kelvin Pratama');
  set('dbCreatorUrl',
    bot.creatorUrl || 'https://piercingblow.ai.id/#portfolio');
  set('dbIdentity', bot.identityAnswer);
  set('dbPersona', bot.persona);
  $('dbEmpathy').checked = bot.empathy !== false;
  startBotUserPolling();
  await syncBotServers();
  await loadDbAccess();

  const options = await dbModelOptions();
  const allowed = Array.isArray(bot.allowedModels) ? bot.allowedModels : [];
  $('dbDefaultModel').innerHTML = '<option value="">— pilih model —</option>' +
    options.map((o) => '<option value="' + escapeAttr(o.id) + '">' +
      escapeHtml(o.label) + '</option>').join('');
  $('dbDefaultModel').value = bot.defaultModel || '';
  $('dbAllowedModels').innerHTML = options.map((o) =>
    '<label class="switch" data-model-label="' + escapeAttr(o.label) + '">' +
    '<input type="checkbox" data-db-model value="' + escapeAttr(o.id) + '"' +
    (allowed.includes(o.id) ? ' checked' : '') + '><span>' +
    escapeHtml(o.label) + '</span></label>').join('') ||
    '<span class="hint">Belum ada model di dashboard.</span>';
  applyModelFilter();
}

/// Cari model di daftar "Model yang diizinkan" bot.
function applyModelFilter() {
  const box = $('dbAllowedModels');
  const input = $('dbModelSearch');
  if (!box || !input) return;
  const q = input.value.trim().toLowerCase();
  box.querySelectorAll('[data-model-label]').forEach((el) => {
    el.classList.toggle('is-hidden',
      !!q && !String(el.dataset.modelLabel || '').toLowerCase().includes(q));
  });
}

const modelSearchEl = $('dbModelSearch');
if (modelSearchEl) modelSearchEl.addEventListener('input', applyModelFilter);

$('saveDiscordBot').addEventListener('click', async () => {
  const lines = (id) => $(id).value.split(/[\n,]+/)
    .map((s) => s.trim()).filter(Boolean);
  const payload = {
    enabled: $('dbEnabled').checked,
    verificationRequired: $('dbVerify').checked,
    rpmPerUser: Number($('dbRpm').value) || 10,
    rpmPeriodSeconds: Number($('dbRpmPeriod').value) || 86400,
    chat: $('dbChat').checked,
    image: $('dbImage').checked,
    defaultModel: $('dbDefaultModel').value,
    allowedModels: Array.from($('dbAllowedModels')
      .querySelectorAll('input[data-db-model]:checked')).map((el) => el.value),
    allowedGuildIds: lines('dbGuilds'),
    allowedChannelIds: lines('dbChannels'),
    allowedUserIds: lines('dbUsers'),
    applicationId: $('dbAppId').value.trim(),
    publicKey: $('dbPublicKey').value.trim(),
    botToken: $('dbBotToken').value.trim(),
    creatorName: $('dbCreator').value.trim(),
    creatorUrl: $('dbCreatorUrl').value.trim(),
    identityAnswer: $('dbIdentity').value.trim(),
    persona: $('dbPersona').value.trim(),
    empathy: $('dbEmpathy').checked,
  };
  try {
    await api('PATCH', '/api/admin/config', { discordBot: payload });
    await loadConfig();
    setStatus($('dbStatus'), 'Konfigurasi bot Discord disimpan.', true);
  } catch (e) {
    setStatus($('dbStatus'), String((e && e.message) || e), false);
  }
});

function tierOptions(selected) {
  const tiers = (config && config.tiers) || ['free'];
  return tiers.map((t) =>
    '<option value="' + escapeAttr(t) + '"' +
    (t === selected ? ' selected' : '') + '>' + escapeHtml(t) + '</option>'
  ).join('');
}

// RPM tier yang dipakai membership (dari konfigurasi dashboard).
function planRpmLabel(tier) {
  const t = String(tier || 'none').trim().toLowerCase();
  if (t === 'none') return '—';
  const rpm = Number((config && config.rpm && config.rpm[t]) || 0) || 0;
  const name = t.toUpperCase();
  return rpm > 0 ? name + ': ' + rpm + ' RPM' : name + ': 0 RPM';
}

function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, (c) => ({
    '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
  }[c]));
}
function escapeAttr(s) { return escapeHtml(s); }

// Baris log internal (system_deb / system-debug / system debug) disembunyikan
// dari semua tabel log — bukan log pemakaian pengguna.
function isHiddenLog(entry) {
  try {
    return /system[\s_-]*deb/i.test(JSON.stringify(entry || {}));
  } catch (_) {
    return false;
  }
}

// ─── Plans: paket berbayar + ACC pembayaran + pesanan ───────────────────
let ordersFilter = 'pending';

function formatRupiah(v) {
  const n = Number(v) || 0;
  return 'Rp' + Math.floor(n).toLocaleString('id-ID');
}

// Kumpulan bukti saat render tabel; klik thumbnail membuka lightbox.
const proofCache = [];

function fmtProofCell(o) {
  if (!o.proof) {
    return '<td style="color:var(--muted)">' +
      (o.proofDeletedAt ? 'dihapus (3 hari)' : '—') + '</td>';
  }
  const src = o.proof;
  const isVideo = /^data:video\//i.test(src);
  const idx = proofCache.push({ src, kind: isVideo ? 'video' : 'image' }) - 1;
  if (isVideo) {
    return '<td><button class="proof-btn" type="button" data-proof-i="' + idx +
      '" title="Klik untuk memutar bukti video">' +
      '<video preload="metadata" muted playsinline src="' + escapeAttr(src) + '" ' +
        'style="height:88px; width:150px; object-fit:cover; border-radius:8px; pointer-events:none">' +
        '</video></button></td>';
  }
  return '<td><button class="proof-btn" type="button" data-proof-i="' + idx +
    '" title="Klik untuk memperbesar bukti gambar">' +
    '<img loading="lazy" alt="bukti" src="' + escapeAttr(src) + '" ' +
      'style="max-height:96px; max-width:120px; border-radius:8px">' +
      '</button></td>';
}

function planCell(a) {
  const plan = a && a.plan;
  const exp = plan && Number(plan.expiresAt) || 0;
  const remaining = Math.max(0, Math.ceil((exp - Date.now()) / 86400000));
  const tier = String((plan && plan.tier) || (a && a.tier) || '').toLowerCase();
  if (tier === 'vip' || tier === 'pro') {
    const name = escapeHtml((plan && plan.name) || (tier.toUpperCase() + ' 30 hari'));
    const duration = Number(plan && plan.durationDays) || 30;
    const expiry = exp > Date.now()
      ? (remaining + ' hari lagi')
      : ('Paket ' + duration + ' hari');
    return '<td>' +
      '<span class="pill ' + (tier === 'pro' ? 'info' : 'active') + '">' + name + '</span><br>' +
      '<span style="font-size:11px; color:var(--muted)">' + expiry + '</span><br>' +
      '<div class="actions" style="margin-top:6px">' +
        '<button data-act="plan-extend" data-tier="' + escapeAttr(tier) + '">Perpanjang 30h</button>' +
        '<button data-act="plan-clear">Hapus subscribe</button>' +
      '</div>' +
    '</td>';
  }
  return '<td><div class="actions">' +
    '<button data-act="plan-vip">VIP 30h</button>' +
    '<button data-act="plan-pro">PRO 30h</button>' +
  '</div></td>';
}

function dateInputValue(ms) {
  const n = Number(ms) || 0;
  if (n <= 0) return '';
  const d = new Date(n);
  const pad = (v) => String(v).padStart(2, '0');
  return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate());
}

function dateInputToEpoch(value) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(value || '').trim());
  if (!m) return 0;
  return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]), 23, 59, 59, 999)
    .getTime();
}

function planRowHtml(p, i) {
  return (
    '<tr data-id="' + escapeAttr(p.id) + '" data-sort="' + (i + 1) + '">' +
      '<td class="mono">' + escapeHtml(String(i + 1)) + '</td>' +
      '<td><input type="text" data-f="name" style="min-width:120px" value="' +
        escapeAttr(p.name || '') + '"></td>' +
      '<td><select data-f="kind" style="min-width:110px">' +
        '<option value="credit"' + (p.kind === 'credit' ? ' selected' : '') +
          '>Credit</option>' +
        '<option value="membership"' + (p.kind === 'membership' ? ' selected' : '') +
          '>Membership</option>' +
        '<option value="discord"' + (p.kind === 'discord' ? ' selected' : '') +
          '>Discord (req/server)</option>' +
      '</select></td>' +
      '<td><input type="number" data-f="priceIdr" min="0" step="1000"' +
        ' style="min-width:96px" value="' + (p.priceIdr ?? 0) + '"></td>' +
      '<td><select data-f="saleType" style="min-width:118px" title="Tipe promo untuk kartu di aplikasi">' +
        '<option value=""' + (!p.saleType ? ' selected' : '') + '>— (tanpa promo)</option>' +
        '<option value="limited"' + (p.saleType === 'limited' ? ' selected' : '') +
          '>Limited Sale (emas)</option>' +
        '<option value="special"' + (p.saleType === 'special' ? ' selected' : '') +
          '>Spesial Item (biru)</option>' +
      '</select></td>' +
      '<td><input type="number" data-f="discountPercent" min="0" max="99" step="1"' +
        ' style="min-width:60px" title="Diskon % dari harga asli (kosong/0 = tanpa diskon)"' +
        ' value="' + (p.discountPercent ?? 0) + '">' +
        '<div class="sale-final" style="font-size:10px; line-height:1.3; color:var(--orange); margin-top:2px; white-space:nowrap"></div></td>' +
      '<td><input type="text" data-f="saleEvent" maxlength="80"' +
        ' placeholder="Harbolnas" style="min-width:110px" value="' + escapeAttr(p.saleEvent || '') + '"></td>' +
      '<td><input type="date" data-f="saleUntil"' +
        ' title="Batas akhir sale (kosongkan = diskon berlaku terus)" value="' +
        dateInputValue(p.saleUntil) + '"></td>' +
      '<td><input type="number" data-f="saleStock" min="0" step="1"' +
        ' style="min-width:60px" title="Stok Limited Sale (0 = tak terbatas)"' +
        ' value="' + (p.saleStock ?? 0) + '">' +
        '<div class="sale-stock" style="font-size:10px; line-height:1.3; color:var(--muted); margin-top:2px; white-space:nowrap"></div></td>' +
      '<td><input type="number" data-f="credits" min="0" step="0.01"' +
        ' style="min-width:72px" value="' + (p.credits ?? 0) + '"></td>' +
      '<td><input type="number" data-f="tokenBonus" min="0" step="1000000"' +
        ' style="min-width:110px" value="' + (p.tokenBonus ?? 0) + '"></td>' +
      '<td><input type="number" data-f="reqQuota" min="0" step="10"' +
        ' style="min-width:80px" title="Req Discord per server"' +
        ' value="' + (p.reqQuota ?? 0) + '"></td>' +
      '<td><input type="number" data-f="dailyReqLimit" min="0" step="1"' +
        ' style="min-width:80px" title="Req user per hari (akun, bukan Discord)"' +
        ' value="' + (p.dailyReqLimit ?? 0) + '"></td>' +
      '<td><select data-f="tier" style="min-width:88px">' +
        '<option value="none"' + (p.tier === 'none' ? ' selected' : '') + '>—</option>' +
        '<option value="vip"' + (p.tier === 'vip' ? ' selected' : '') + '>VIP</option>' +
        '<option value="pro"' + (p.tier === 'pro' ? ' selected' : '') + '>PRO</option>' +
      '</select></td>' +
      '<td><span class="tag" style="white-space:nowrap">' + planRpmLabel(p.tier) + '</span></td>' +
      '<td><input type="number" data-f="durationDays" min="0" step="1"' +
        ' style="min-width:74px" title="Durasi membership (hari)" value="' +
        (p.durationDays ?? (p.kind === 'membership' ? 30 : 0)) + '"></td>' +
      '<td><input type="text" data-f="description" style="min-width:140px" value="' +
        escapeAttr(p.description || '') + '"></td>' +
      '<td><input type="checkbox" data-f="active"' +
        (p.active !== false ? ' checked' : '') + '></td>' +
      '<td><button class="delPlan">Hapus</button></td>' +
    '</tr>'
  );
}

function updateSaleHint(tr) {
  const hint = tr.querySelector('.sale-final');
  if (!hint) return;
  const priceEl = tr.querySelector('[data-f="priceIdr"]');
  const pctEl = tr.querySelector('[data-f="discountPercent"]');
  const untilEl = tr.querySelector('[data-f="saleUntil"]');
  const stockEl = tr.querySelector('[data-f="saleStock"]');
  const typeEl = tr.querySelector('[data-f="saleType"]');
  const special = !!typeEl && typeEl.value === 'special';
  // Spesial Item tidak memakai diskon, durasi, atau stok sale.
  [pctEl, untilEl, stockEl].forEach((el) => {
    if (el) el.disabled = special;
  });
  const price = priceEl ? Math.max(0, Number(priceEl.value) || 0) : 0;
  if (special) {
    hint.style.color = 'var(--accent, var(--blue, var(--orange)))';
    hint.textContent = 'Spesial Item: user bayar ' + formatRupiah(price) +
      ' (tanpa diskon/durasi)';
    return;
  }
  hint.style.color = 'var(--orange)';
  const pct = Math.min(99, Math.max(0, Number(pctEl && pctEl.value) || 0));
  const until = dateInputToEpoch(untilEl && untilEl.value);
  const active = pct > 0 && (!until || Date.now() < until);
  const finalPrice = Math.floor(price * (100 - pct) / 100);
  hint.textContent = active
    ? 'user bayar ' + formatRupiah(finalPrice) + ' (' + pct + '% off)'
    : '';
}

function renderPlanRows(plans) {
  const rows = $('planRows');
  if (!plans || plans.length === 0) {
    rows.innerHTML = '<tr><td colspan="19" style="color:var(--muted)">' +
      'Belum ada subscribe. Klik "+ Tambah subscribe".</td></tr>';
    return;
  }
  rows.innerHTML = plans.map((p, i) => planRowHtml(p, i)).join('');
  rows.querySelectorAll('tr[data-id]').forEach((tr) => {
    updateSaleHint(tr);
    const p = plans.find((plan) => String(plan.id) === tr.dataset.id);
    const hint = tr.querySelector('.sale-stock');
    if (hint && p) {
      const saleActive = !!p.saleActive;
      const isSpecial = p.saleType === 'special';
      const unlimited = Number(p.saleStock || 0) <= 0;
      const left = p.saleStockLeft == null ? 0 : Number(p.saleStockLeft);
      const sold = Number(p.saleStockSold) || 0;
      hint.textContent = isSpecial
        ? 'Spesial Item: tanpa stok'
        : (saleActive
            ? (unlimited ? 'tak terbatas' : `sisa ${left} (terjual ${sold})`)
            : 'sale nonaktif');
      hint.style.color = isSpecial
        ? 'var(--accent)'
        : (saleActive && !unlimited && left <= 0
            ? 'var(--red)' : 'var(--muted)');
    }
  });
}

function collectPlans() {
  const plans = [];
  document.querySelectorAll('#planRows tr[data-id]').forEach((tr, i) => {
    const get = (f) => {
      const el = tr.querySelector('[data-f="' + f + '"]');
      return el ? el.value : '';
    };
    const activeEl = tr.querySelector('[data-f="active"]');
    plans.push({
      id: tr.dataset.id || ('plan-' + i),
      sort: i + 1,
      name: get('name').trim(),
      kind: get('kind') || 'credit',
      priceIdr: Math.max(0, Math.floor(Number(get('priceIdr')) || 0)),
      saleType: get('saleType') || '',
      discountPercent: Math.min(99,
        Math.max(0, Math.floor(Number(get('discountPercent')) || 0))),
      saleEvent: get('saleEvent').trim().slice(0, 80),
      saleUntil: dateInputToEpoch(get('saleUntil')),
      saleStock: Math.max(0, Math.floor(Number(get('saleStock')) || 0)),
      credits: Math.max(0, Number(get('credits')) || 0),
      tokenBonus: Math.max(0, Math.floor(Number(get('tokenBonus')) || 0)),
      reqQuota: Math.max(0, Math.floor(Number(get('reqQuota')) || 0)),
      dailyReqLimit: Math.max(0, Math.floor(Number(get('dailyReqLimit')) || 0)),
      tier: get('tier') || 'none',
      durationDays: Math.max(0, Math.floor(Number(get('durationDays')) || 0)),
      description: get('description').trim(),
      active: activeEl ? activeEl.checked : true,
    });
  });
  return plans;
}

async function loadPlansAdmin() {
  try {
    const data = await api('GET', '/api/admin/plans');
    const plans = (data.plans || []).slice()
      .sort((a, b) => (a.sort || 0) - (b.sort || 0));
    renderPlanRows(plans);
    const byType = {};
    for (const w of (data.wallets || [])) byType[w.type] = w;
    const s = byType['shopeepay'] || {};
    const g = byType['gopay'] || {};
    $('wpShopee').value = s.account || '';
    $('wpShopeeNote').value = s.note || '';
    $('wpGopay').value = g.account || '';
    $('wpGopayNote').value = g.note || '';
    setStatus($('plansStatus'), '', true);
  } catch (err) {
    setStatus($('plansStatus'), 'Gagal memuat: ' + (err.message || err), false);
  }
}

function walletFromInputs() {
  const wallets = [];
  const add = (type, account, note, label) => {
    const acc = String(account || '').trim();
    if (!acc) return;
    wallets.push({
      id: type + '-' + Date.now().toString(36),
      type,
      label,
      account: acc,
      note: String(note || '').trim(),
      active: true,
    });
  };
  add('shopeepay', $('wpShopee').value, $('wpShopeeNote').value, 'ShopeePay');
  add('gopay', $('wpGopay').value, $('wpGopayNote').value, 'GoPay');
  return wallets;
}

function renderPlanOrders(orders) {
  const rows = $('planOrderRows');
  proofCache.length = 0;
  if (!orders || orders.length === 0) {
    rows.innerHTML = '<tr><td colspan="8" style="color:var(--muted)">' +
      'Belum ada pesanan ' + escapeHtml(ordersFilter) + '.</td></tr>';
    return;
  }
  rows.innerHTML = orders.map((o) => (
    '<tr>' +
      '<td class="mono">' +
        escapeHtml(new Date(o.createdAt).toLocaleString('id-ID', {
          day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit',
        })) + '</td>' +
      '<td>' + escapeHtml(o.accountName || o.accountDiscordId || o.accountId) + '</td>' +
      '<td>' + escapeHtml(o.planName || o.planId) + '</td>' +
      '<td>' + escapeHtml(o.method) + '</td>' +
      '<td class="mono">' + formatRupiah(o.priceIdr) + '</td>' +
      '<td><span class="pill ' +
        (o.status === 'paid' ? 'active' :
         o.status === 'rejected' ? 'banned' : 'info') + '">' +
        escapeHtml(o.status) + '</span></td>' +
      fmtProofCell(o) +
      '<td style="white-space:nowrap">' +
        (o.status === 'pending'
          ? '<button class="approvePlan btn-small" data-id="' +
              escapeAttr(o.id) + '">Approve</button> ' +
            '<button class="rejectPlan btn-small" data-id="' +
              escapeAttr(o.id) + '">Reject</button>'
          : '<span style="color:var(--muted)">—</span>') +
      '</td>' +
    '</tr>'
  )).join('');
}

function renderOrderLogs(orders) {
  const rows = $('orderLogRows');
  proofCache.length = 0;
  if (!orders || orders.length === 0) {
    rows.innerHTML = '<tr><td colspan="6" style="color:var(--muted)">' +
      'Belum ada log ACC.</td></tr>';
    return;
  }
  rows.innerHTML = orders.map((o) => (
    '<tr>' +
      '<td class="mono">' +
        escapeHtml(new Date(o.createdAt).toLocaleString('id-ID', {
          day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit',
        })) + '</td>' +
      '<td>' + escapeHtml(o.accountName || o.accountDiscordId || o.accountId) + '</td>' +
      '<td>' + escapeHtml(o.planName || o.planId) + '</td>' +
      '<td>' + escapeHtml(o.method) + '</td>' +
      '<td class="mono">' + formatRupiah(o.priceIdr) + '</td>' +
      fmtProofCell(o) +
    '</tr>'
  )).join('');
}

async function loadOrderLogs() {
  try {
    const data = await api('GET', '/api/admin/plan-orders?status=paid');
    const all = (data.orders || []).filter((o) => !isHiddenLog(o));
    const q = ($('orderLogSearch').value || '').trim().toLowerCase();
    const orders = q
      ? all.filter((o) => [o.accountName, o.accountDiscordId, o.accountId,
                          o.planName, o.planId, o.method]
          .map((v) => String(v || '').toLowerCase())
          .some((v) => v.includes(q)))
      : all;
    renderOrderLogs(orders.slice(0, 500));
    setStatus($('orderLogStatus'),
      orders.length + ' order ter-ACC tersimpan' +
        (q ? ' (filter "' + escapeHtml(q) + '")' : ''), true);
  } catch (err) {
    setStatus($('orderLogStatus'), 'Gagal memuat: ' + (err.message || err), false);
  }
}

async function loadPlanOrders(filter) {
  ordersFilter = filter || ordersFilter;
  document.querySelectorAll('.ordersTab').forEach((b) => {
    const on = b.dataset.orders === ordersFilter;
    b.classList.toggle('primary', on);
  });
  try {
    const data = await api(
      'GET', '/api/admin/plan-orders?status=' + encodeURIComponent(ordersFilter));
    renderPlanOrders(data.orders || []);
    setStatus($('planOrdersStatus'), '', true);
  } catch (err) {
    setStatus($('planOrdersStatus'), 'Gagal memuat: ' + (err.message || err), false);
  }
}

function fillTierSelects() {
  const tiers = (config && config.tiers) || ['free'];
  for (const id of ['defaultTier', 'newTier', 'planTier']) {
    const el = $(id);
    if (!el) continue;
    const current = config.defaultTier || tiers[0];
    const none = id === 'planTier' ? '<option value="none">none</option>' : '';
    el.innerHTML = none + tierOptions(current);
    if (id === 'planTier') el.value = 'none';
  }
}

// Foto portofolio: URL http(s) atau data URL hasil unggah admin.
let portfolioPhotoData = '';

function renderPortfolioPhoto(url) {
  const box = $('portPhotoPreview');
  if (!box) return;
  if (!url) {
    box.innerHTML = '<span class="hint">Belum ada foto.</span>';
    return;
  }
  box.innerHTML = '<img src="' + escapeAttr(url) + '" alt="Foto portofolio" '
    + 'style="max-width:120px;max-height:140px;object-fit:cover;'
    + 'border:1px solid var(--accent);border-radius:10px;'
    + 'box-shadow:0 0 16px rgba(0,229,255,.25)">';
}

async function loadConfig() {
  config = await api('GET', '/api/admin/config');
  $('dsEnabled').checked = !!config.discord.enabled;
  $('dsClientId').value = config.discord.clientId || '';
  $('dsSecret').value = '';
  $('dsSecret').placeholder = config.discord.hasSecret
    ? 'Tersimpan di server — kosongkan = tidak diubah'
    : 'Belum diset';
  $('dsRedirect').value = config.discord.redirectUri || '';
  $('redirectCurrent').textContent = config.discord.redirectUri
    ? 'Server memakai: ' + config.discord.redirectUri
    : 'Server memakai default: ' + DEFAULT_REDIRECT_URI;
  const socials = config.socials || {};
  $('socDiscord').value = socials.discord || '';
  $('socInstagram').value = socials.instagram || '';
  $('socWhatsapp').value = socials.whatsapp || '';
  $('socTelegram').value = socials.telegram || '';
  const portfolio = config.portfolio || {};
  $('portTagline').value = portfolio.tagline || '';
  $('portAbout').value = portfolio.about || '';
  $('cfgSearchProvider').value = config.searchProvider || 'auto';
  $('cfgSearchApiKey').value = '';
  $('cfgSearchApiKey').placeholder = config.hasSearchApiKey
    ? 'Tersimpan di server — kosongkan = tidak diubah'
    : 'Belum diset (auto memakai sumber gratis)';
  $('cfgWebSearchRpm').value = config.webSearchRpm || 0;
  portfolioPhotoData = '';
  $('portPhotoUrl').value = String(portfolio.photoUrl || '').startsWith('data:')
    ? '' : (portfolio.photoUrl || '');
  renderPortfolioPhoto(portfolio.photoUrl || '');
  $('tiers').value = (config.tiers || []).join(', ');
  const rpmCfg = config.rpm || {};
  $('rpmFree').value = rpmCfg.free ?? 15;
  $('rpmVip').value = rpmCfg.vip ?? 30;
  $('rpmPro').value = rpmCfg.pro ?? 45;
  $('rpmGuest').value = rpmCfg.guest ?? 5;
  $('rpmResetDays').value = String(config.rpmResetDays ?? 1);
  $('guestTokens').value = config.guestTokenBalance ?? 10000000;
  $('loginTokens').value = config.loginTokenBalance ?? 20000000;
  $('botSecretKey').value = '';
  $('botSecretKey').placeholder = config.hasBotSecret
    ? 'Tersimpan — kosongkan = tidak diubah' : 'Kosongkan = tanpa proteksi key';
  fillTierSelects();
  $('sysPrompt').value = config.systemPrompt || '';
  $('cfgZdr').checked = config.zdrMode !== false;
  $('cfgIpRpm').value = config.ipRpm || 0;
  $('sysPromptHint').innerHTML = config.systemPrompt
    ? 'Aktif — ' + config.systemPrompt.length + ' karakter. Prompt ini '
      + 'menimpa prompt bawaan aplikasi.'
    : 'Kosong = prompt bawaan aplikasi. Model <b>uncensored</b> tetap memakai '
      + 'prompt khususnya sendiri saat kolom ini kosong.';
}

// ── Monitoring daemon per server ───────────────────────────────────────
// Setiap VPS menjalankan daemon manager.py sendiri, jadi Manager URL dan
// secret-nya disimpan per server. Statistik CPU/RAM/disk/network yang
// ditampilkan di kartu server berasal dari daemon VPS itu.

let gatewayServers = [];
let serverModels = [];
// Statistik prompt cache + pemakaian per model dari gateway (modelId → data).
let modelStats = {};
let managerTimer = null;
let usageTimer = null;
let logTimer = null;
let logsRefreshing = false;

// Semua tabel log di dashboard diperbarui otomatis (real-time).
async function refreshLogsLive() {
  if (logsRefreshing || !adminKey) return;
  logsRefreshing = true;
  try {
    await Promise.all([
      loadUsageLogs(),
      loadApiKeyLogs(),
      loadDeviceLogs(),
      loadOrderLogs(),
    ]);
  } catch (_) {
  } finally {
    logsRefreshing = false;
  }
}
// serverId -> { ok, servers, error } dari daemon manager VPS tsb.
const managerCache = {};
const managerLogsOpen = {};
const managerLogsText = {};

// Secret manager tidak dikirim dalam daftar server. Ambil sekali saat benar
// dipakai, lalu simpan di memori tab (bukan storage) untuk sesi ini.
const managerKeyCache = new Map();
async function getManagerKey(server) {
  if (!server || !server.id) return '';
  if (managerKeyCache.has(server.id)) return managerKeyCache.get(server.id);
  const res = await api('GET',
    '/api/admin/servers/' + encodeURIComponent(server.id) + '/manager-key');
  const key = String((res && res.managerKey) || '');
  managerKeyCache.set(server.id, key);
  return key;
}
async function managerApi(server, method, path, body) {
  const base = String(server.managerUrl || '').trim().replace(/\/+$/, '');
  if (!base) throw new Error('Manager URL server ini belum diisi.');
  const secretKey = await getManagerKey(server);
  return fetch(base + path, {
    method,
    headers: {
      'Content-Type': 'application/json',
      'X-Secret-Key': secretKey,
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  }).then(async (res) => {
    let data = null;
    let text = '';
    try {
      text = await res.text();
      data = JSON.parse(text);
    } catch (_) {}
    if (!res.ok) {
      throw new Error((data && data.error) || text.slice(0, 160) ||
        ('HTTP ' + res.status));
    }
    return data || {};
  });
}

function fmtNum(value, digits) {
  const n = Number(value || 0);
  return n.toFixed(digits === undefined ? 1 : digits);
}

// Angka dengan pemisah ribuan (mis. 12,000).
function fmtInt(value) {
  const n = Math.floor(Number(value || 0));
  return n.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ',');
}

// Uang: 2 desimal + pemisah ribuan ($1,999.99 / $200.00).
// Nilai < $0.01 tetap menampilkan desimalnya ($0.000039) agar tidak
// terlihat seperti nol.
function fmtMoney(value) {
  const n = Number(value || 0);
  if (!isFinite(n)) return '$0.00';
  const negative = n < 0;
  const abs = Math.abs(n);
  let text;
  if (abs === 0) {
    text = '0.00';
  } else if (abs < 0.01) {
    text = abs.toFixed(6).replace(/0+$/, '').replace(/\.$/, '');
  } else {
    text = abs.toFixed(2);
  }
  const parts = text.split('.');
  const head = fmtInt(parts[0]);
  const tail = parts.length > 1 ? '.' + parts[1] : '';
  return (negative ? '-' : '') + '$' + head + tail;
}

// Kredit / biaya per pemakaian: angka ringkas tapi tetap akurat.
// >= $0.01 → maksimal 4 desimal (0.025544908 -> $0.0255); >= $0.0001 →
// maksimal 6 desimal; lebih kecil → 8 desimal. Nol di belakang dibuang,
// minimal 2 desimal.
function fmtCredit(value) {
  const n = Number(value || 0);
  if (!isFinite(n)) return '$0.00';
  const negative = n < 0;
  const abs = Math.abs(n);
  if (abs === 0) return '$0.00';
  const decimals = abs >= 0.01 ? 4 : (abs >= 0.0001 ? 6 : 8);
  const parts = abs.toFixed(decimals).replace(/0+$/, '').split('.');
  const head = fmtInt(parts[0]);
  let frac = parts.length > 1 ? parts[1] : '';
  if (frac.length < 2) frac = frac.padEnd(2, '0');
  return (negative ? '-' : '') + '$' + head + '.' + frac;
}

// Harga model: 2 desimal, tapi harga kecil (< $0.01) tetap dibaca.
function fmtPrice(value) {
  const n = Number(value || 0);
  if (!isFinite(n)) return '$0';
  const abs = Math.abs(n);
  if (abs === 0) return '$0';
  if (abs < 0.01) return '$' + abs.toFixed(4).replace(/0+$/, '').replace(/\.$/, '');
  return fmtMoney(abs);
}

function statTile(label, value, ratio) {
  const pct = Math.max(0, Math.min(100, ratio || 0));
  return '<div class="stat"><span>' + label + '</span><b>' + value + '</b>' +
    (ratio === undefined ? '' :
      '<div class="bar"><i style="width:' + pct + '%"></i></div>') + '</div>';
}

function daemonsFor(server) {
  const cache = managerCache[String(server.id)];
  if (!cache || !cache.ok) return [];
  return cache.servers || [];
}

function daemonById(server, daemonId) {
  return daemonsFor(server)
    .find((d) => String(d.id) === String(daemonId)) || null;
}

function logKey(serverId, daemonId) {
  return String(serverId) + '::' + String(daemonId);
}

async function loadManagerFor(server) {
  const id = String(server.id);
  if (!String(server.managerUrl || '').trim()) {
    managerCache[id] = {
      ok: false, servers: [], error: 'Manager URL belum diisi.',
    };
    return;
  }
  try {
    const data = await managerApi(server, 'GET', '/servers');
    managerCache[id] = { ok: true, servers: data.servers || [], error: '' };
    // Refresh panel log yang sedang terbuka.
    const prefix = id + '::';
    for (const key of Object.keys(managerLogsOpen)) {
      if (!managerLogsOpen[key] || !key.startsWith(prefix)) continue;
      const daemon = daemonById(server, key.slice(prefix.length));
      if (daemon) await fetchLogs(server, daemon);
    }
  } catch (e) {
    managerCache[id] = {
      ok: false, servers: [], error: String(e.message || e),
    };
  }
}

async function loadAllManagers() {
  const targets = gatewayServers.filter((s) =>
    String(s.managerUrl || '').trim());
  await Promise.allSettled(targets.map((s) => loadManagerFor(s)));
  renderGatewayServers();
}

async function fetchLogs(server, daemon) {
  const key = logKey(server.id, daemon.id);
  try {
    const data = await managerApi(server, 'GET',
      '/servers/' + encodeURIComponent(daemon.id) + '/logs?lines=60');
    managerLogsText[key] = data.lines || [];
  } catch (e) {
    managerLogsText[key] = ['Gagal memuat log: ' + String(e.message || e)];
  }
  const el = document.getElementById('logs-' + key);
  if (el) {
    const lines = managerLogsText[key];
    el.innerHTML = lines.length
      ? lines.map((l) => '<div>' + escapeHtml(l) + '</div>').join('')
      : '<div>Belum ada log.</div>';
    el.scrollTop = el.scrollHeight;
  }
}

async function mgrLogs(serverId, daemonId, forceOpen) {
  const server = gatewayServers.find((s) => String(s.id) === String(serverId));
  if (!server) return;
  const daemon = daemonById(server, daemonId);
  if (!daemon) return;
  const key = logKey(serverId, daemonId);
  const open = forceOpen === undefined
    ? !managerLogsOpen[key]
    : !!forceOpen;
  managerLogsOpen[key] = open;
  renderGatewayServers();
  if (open) await fetchLogs(server, daemon);
}

async function mgrStart(serverId, daemonId) {
  const server = gatewayServers.find((s) => String(s.id) === String(serverId));
  if (!server) return;
  const daemon = daemonById(server, daemonId);
  if (!daemon) {
    setStatus($('serverModelStatus'),
      'Proses AI "' + daemonId + '" tidak ada di daemon.', false);
    return;
  }
  setStatus($('serverModelStatus'), 'Menyalakan ' + daemon.id + '…', null);
  try {
    await managerApi(server, 'POST',
      '/servers/' + encodeURIComponent(daemon.id) + '/start');
    await loadManagerFor(server);
    renderGatewayServers();
    setStatus($('serverModelStatus'), daemon.id + ' dinyalakan.', true);
  } catch (e) {
    setStatus($('serverModelStatus'), 'Gagal menyalakan ' + daemon.id + ': ' +
      String(e.message || e), false);
  }
}

async function mgrStop(serverId, daemonId) {
  const server = gatewayServers.find((s) => String(s.id) === String(serverId));
  if (!server) return;
  const daemon = daemonById(server, daemonId);
  if (!daemon) {
    setStatus($('serverModelStatus'),
      'Proses AI "' + daemonId + '" tidak ada di daemon.', false);
    return;
  }
  setStatus($('serverModelStatus'), 'Mematikan ' + daemon.id + '…', null);
  try {
    await managerApi(server, 'POST',
      '/servers/' + encodeURIComponent(daemon.id) + '/stop');
    await loadManagerFor(server);
    renderGatewayServers();
    setStatus($('serverModelStatus'), daemon.id + ' dimatikan.', true);
  } catch (e) {
    setStatus($('serverModelStatus'), 'Gagal mematikan ' + daemon.id + ': ' +
      String(e.message || e), false);
  }
}


function rowAccount(tr) {
  const get = (f) => tr.querySelector('[data-f="' + f + '"]');
  const existing = currentAccounts.find((a) => a.id === tr.dataset.id) || {};
  return {
    ...existing,
    id: tr.dataset.id,
    name: get('name').value.trim(),
    discordId: get('discordId').value.trim(),
    role: get('role').value,
    tier: get('tier').value,
    tokenBalance: Number(get('tokenBalance').value) || 0,
    creditBalance: Number(get('creditBalance').value) || 0,
  };
}

let currentAccounts = [];

async function refreshAll() {
  await loadConfig();
  await loadGatewayData(true);
  const data = await api('GET', '/api/admin/accounts');
  currentAccounts = data.accounts || [];
  renderAccounts();
  await loadApiKeyLogs();
  await loadUsageLogs();
}

function renderAccounts() {
  const queryEl = $('accountSearch');
  const query = (queryEl ? queryEl.value : '').trim().toLowerCase();
  const visible = !query ? currentAccounts : currentAccounts.filter((a) => {
    const plan = a.plan && (a.plan.name || a.plan.tier) || '';
    return [a.name, a.discordId, a.tier, a.role, a.status, plan]
      .map((v) => String(v || '').toLowerCase())
      .some((v) => v.includes(query));
  });
  const rows = visible.map((a) => {
    return '<tr data-id="' + escapeAttr(a.id) + '">' +
      '<td><input type="text" data-f="name" value="' + escapeAttr(a.name || '') + '"></td>' +
      '<td><input type="text" data-f="discordId" value="' + escapeAttr(a.discordId || '') + '"></td>' +
      '<td><select data-f="role">' +
        '<option value="user"' + (a.role !== 'admin' ? ' selected' : '') + '>user</option>' +
        '<option value="admin"' + (a.role === 'admin' ? ' selected' : '') + '>admin</option>' +
      '</select></td>' +
      '<td><select data-f="tier">' + tierOptions(a.tier || config.defaultTier) + '</select></td>' +
      '<td><input type="number" data-f="tokenBalance" min="0" value="' + (a.tokenBalance ?? 0) + '"></td>' +
      '<td class="mono">' + fmtInt(a.tokenUsed ?? 0) + '</td>' +
      '<td class="mono">' + fmtInt((Number(a.tokenBalance ?? 0) - Number(a.tokenUsed ?? 0))) + '</td>' +
      '<td><input type="number" data-f="creditBalance" min="0" step="0.01" value="' +
        (Number(a.creditBalance ?? 0)).toFixed(2) + '"></td>' +
      '<td class="mono">' + fmtMoney(a.creditUsed ?? 0) + '</td>' +
      planCell(a) +
      '<td><span class="pill ' + (a.status === 'banned' ? 'banned' : 'active') + '">' +
        (a.status === 'banned' ? 'banned' : 'active') + '</span></td>' +
      '<td><div class="actions">' +
        '<button data-act="save">Simpan</button>' +
        '<button data-act="ban">' + (a.status === 'banned' ? 'Unban' : 'Ban') + '</button>' +
        '<button data-act="delete" class="danger">Hapus</button>' +
      '</div></td>' +
    '</tr>';
  });
  $('accountRows').innerHTML = rows.join('') ||
    '<tr><td colspan="13" style="color:var(--muted)">' +
    (query ? 'Tidak ada akun yang cocok.' :
      'Belum ada akun. Akun otomatis dibuat saat user login Discord.') +
    '</td></tr>';
  setStatus($('accountsInfo'),
    (query ? visible.length + ' dari ' + currentAccounts.length : currentAccounts.length) + ' akun',
    null);
}

if ($('accountSearch')) {
  $('accountSearch').addEventListener('input', renderAccounts);
}

async function refreshAccountsAndUsage() {
  // Jangan menimpa input yang sedang diketik admin.
  const active = document.activeElement;
  const editing = active && active.tagName === 'INPUT' &&
    active.closest && active.closest('#accountRows');
  try {
    const data = await api('GET', '/api/admin/accounts');
    currentAccounts = data.accounts || [];
    if (!editing) renderAccounts();
    await loadUsageLogs();
  } catch (e) {
    setStatus($('accountsInfo'), String(e.message || e), false);
  }
}

async function showApp() {
  // Jangan tinggalkan secret di DOM setelah autentikasi berhasil.
  if ($('adminKey')) $('adminKey').value = '';
  if ($('securityChipText')) $('securityChipText').textContent = 'Sesi aman';
  $('login').style.display = 'none';
  $('app').style.display = 'flex';
  await refreshAll();
  // Browser kadang memulihkan isi form setelah reload; mulai dari form kosong.
  resetServerForm();
  populateVendorSelects();
  showView(sessionStorage.getItem('pb_admin_view') || 'server');
  // Pantau daemon tiap server (CPU/RAM/disk/network + log).
  if (managerTimer) clearInterval(managerTimer);
  managerTimer = setInterval(() => loadAllManagers(), 6000);
  loadAllManagers();
  // Status token/kredit per akun diperbarui otomatis (live).
  if (usageTimer) clearInterval(usageTimer);
  usageTimer = setInterval(() => refreshAccountsAndUsage(), 15000);
  // Log pemakaian (sukses + gagal), API key, perangkat & ACC — live.
  if (logTimer) clearInterval(logTimer);
  logTimer = setInterval(() => refreshLogsLive(), 5000);
}

document.querySelectorAll('.nav-item').forEach((btn) => {
  btn.addEventListener('click', () => showView(btn.dataset.view));
});

// Drawer menu kanan (HP/tablet): buka-tutup supaya konten tidak terpotong.
const navDrawer = document.querySelector('#app .sidebar');
function setDrawer(open) {
  if (!navDrawer) return;
  navDrawer.classList.toggle('open', open);
  const app = $('app');
  if (app) app.classList.toggle('nav-open', open);
  const toggle = $('menuToggle');
  if (toggle) toggle.setAttribute('aria-expanded', open ? 'true' : 'false');
  document.body.classList.toggle('nav-open', open);
}
if ($('menuToggle')) {
  $('menuToggle').addEventListener('click', () => {
    setDrawer(!navDrawer.classList.contains('open'));
  });
}
if ($('navClose')) $('navClose').addEventListener('click', () => setDrawer(false));
if ($('navBackdrop')) {
  $('navBackdrop').addEventListener('click', () => setDrawer(false));
}
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') setDrawer(false);
});
window.addEventListener('resize', () => {
  if (window.innerWidth > 980) setDrawer(false);
});
document.querySelectorAll('.nav-item').forEach((btn) => {
  btn.addEventListener('click', () => setDrawer(false));
});

$('refreshView').addEventListener('click', async () => {
  await refreshAll();
  if (currentView === 'server') {
    await loadGatewayData(true);
    await loadAllManagers();
  } else if (currentView === 'providers') {
    await loadApiProviders();
  } else if (currentView === 'devices') {
    await loadDeviceLogs();
  }
});

$('loginBtn').addEventListener('click', async () => {
  adminKey = $('adminKey').value.trim();
  if (!adminKey) {
    setStatus($('loginStatus'), 'Admin key wajib diisi.', false);
    return;
  }
  try {
    await api('GET', '/api/admin/health');
    await showApp();
  } catch (e) {
    const msg = String(e.message || e);
    if (msg.includes('Missing target URL')) {
      setStatus($('loginStatus'),
        'API tidak terjangkau: /api di domain ini masih diteruskan ke proxy '
        + 'CORS. Pasang route piercingblow.ai.id/api* di Cloudflare '
        + '(jalankan "npx wrangler deploy" di folder proxy).', false);
    } else if (msg.includes('NOT_FOUND') || msg.includes('not found')) {
      setStatus($('loginStatus'),
        'Endpoint admin tidak ada (404). Worker belum mengambil alih /api — '
        + 'jalankan "npx wrangler deploy" di folder proxy (route '
        + 'piercingblow.ai.id/api* sudah dipasang).', false);
    } else if (msg.includes('ADMIN_KEY is not set')) {
      setStatus($('loginStatus'),
        'Worker belum punya ADMIN_KEY. Jalankan: wrangler secret put ADMIN_KEY',
        false);
    } else if (msg.includes('Invalid admin key')) {
      setStatus($('loginStatus'), 'Admin key salah.', false);
    } else if (msg.includes('Failed to fetch')) {
      setStatus($('loginStatus'),
        'Tidak bisa menghubungi server. Pastikan halaman dibuka dari '
        + 'https://piercingblow.ai.id/admin/ dan worker aktif.', false);
    } else {
      setStatus($('loginStatus'), msg, false);
    }
  }
});

$('copyRedirect').addEventListener('click', async () => {
  const value = $('dsRedirect').value.trim() || DEFAULT_REDIRECT_URI;
  try {
    await navigator.clipboard.writeText(value);
    setStatus($('discordStatus'), 'Disalin: ' + value, true);
  } catch (e) {
    setStatus($('discordStatus'),
      'Gagal menyalin otomatis — salin manual: ' + value, false);
  }
});

$('logoutBtn').addEventListener('click', () => {
  adminKey = '';
  managerKeyCache.clear();
  if ($('adminKey')) $('adminKey').value = '';
  if ($('securityChipText')) $('securityChipText').textContent = 'Keluar';
  if (managerTimer) { clearInterval(managerTimer); managerTimer = null; }
  location.reload();
});

$('saveDiscord').addEventListener('click', async () => {
  const clientId = $('dsClientId').value.trim();
  if (clientId && !/^\d+$/.test(clientId)) {
    setStatus($('discordStatus'), 'Client ID harus angka (Discord Application ID).', false);
    return;
  }
  try {
    await api('PATCH', '/api/admin/config', {
      discord: {
        enabled: $('dsEnabled').checked,
        clientId,
        clientSecret: $('dsSecret').value.trim(),
        redirectUri: $('dsRedirect').value.trim(),
      },
    });
    await loadConfig();
    setStatus($('discordStatus'), 'Konfigurasi Discord disimpan.', true);
  } catch (e) {
    setStatus($('discordStatus'), String(e.message || e), false);
  }
});

$('saveSocials').addEventListener('click', async () => {
  const value = (id) => $(id).value.trim();
  try {
    await api('PATCH', '/api/admin/config', {
      socials: {
        discord: value('socDiscord'),
        instagram: value('socInstagram'),
        whatsapp: value('socWhatsapp'),
        telegram: value('socTelegram'),
      },
    });
    await loadConfig();
    setStatus($('socialsStatus'), 'Media sosial disimpan.', true);
  } catch (e) {
    setStatus($('socialsStatus'), String(e.message || e), false);
  }
});

$('portPhotoFile').addEventListener('change', (ev) => {
  const file = ev.target.files && ev.target.files[0];
  if (!file) return;
  if (file.size > 1200000) {
    setStatus($('portfolioStatus'),
      'Foto terlalu besar (maks. 1,2 MB) — pakai URL saja.', false);
    ev.target.value = '';
    return;
  }
  const reader = new FileReader();
  reader.onload = () => {
    portfolioPhotoData = String(reader.result || '');
    renderPortfolioPhoto(portfolioPhotoData);
    setStatus($('portfolioStatus'),
      'Foto siap. Klik "Simpan portofolio" untuk menyimpan.', true);
  };
  reader.onerror = () => {
    setStatus($('portfolioStatus'), 'Gagal membaca foto.', false);
  };
  reader.readAsDataURL(file);
});

$('savePortfolio').addEventListener('click', async () => {
  try {
    await api('PATCH', '/api/admin/config', {
      portfolio: {
        tagline: $('portTagline').value.trim(),
        about: $('portAbout').value.trim(),
        photoUrl: portfolioPhotoData || $('portPhotoUrl').value.trim(),
      },
    });
    await loadConfig();
    setStatus($('portfolioStatus'),
      'Portofolio disimpan — langsung tampil di aplikasi.', true);
  } catch (e) {
    setStatus($('portfolioStatus'), String(e.message || e), false);
  }
});

$('saveSearchConfig').addEventListener('click', async () => {
  const payload = {
    searchProvider: $('cfgSearchProvider').value,
    webSearchRpm: Number($('cfgWebSearchRpm').value) || 0,
  };
  const key = $('cfgSearchApiKey').value.trim();
  if (key) payload.searchApiKey = key;
  try {
    await api('PATCH', '/api/admin/config', payload);
    await loadConfig();
    setStatus($('searchConfigStatus'),
      'Pengaturan web search disimpan.', true);
  } catch (e) {
    setStatus($('searchConfigStatus'), String((e && e.message) || e), false);
  }
});

$('saveTiers').addEventListener('click', async () => {
  const tiers = $('tiers').value.split(',').map((t) => t.trim()).filter(Boolean);
  if (tiers.length === 0) {
    setStatus($('tierStatus'), 'Minimal satu tier.', false);
    return;
  }
  const guestTokens = Math.max(0, Number($('guestTokens').value) || 10000000);
  const loginTokens = Math.max(0, Number($('loginTokens').value) || 20000000);
  try {
    await api('PATCH', '/api/admin/config', {
      tiers,
      defaultTier: $('defaultTier').value,
      rpm: {
        free: Math.max(0, Number($('rpmFree').value) || 0),
        vip: Math.max(0, Number($('rpmVip').value) || 0),
        pro: Math.max(0, Number($('rpmPro').value) || 0),
        guest: Math.max(0, Number($('rpmGuest').value) || 0),
      },
      rpmResetDays: Number($('rpmResetDays').value) || 1,
      guestTokenBalance: guestTokens,
      loginTokenBalance: loginTokens,
      defaultTokenBalance: loginTokens,
    });
    await loadConfig();
    setStatus($('tierStatus'), 'Kuota RPM & tier berhasil disimpan.', true);
  } catch (e) {
    setStatus($('tierStatus'), String(e.message || e), false);
  }
});

$('saveBot').addEventListener('click', async () => {
  try {
    await api('PATCH', '/api/admin/config', {
      botSecretKey: $('botSecretKey').value.trim(),
    });
    await loadConfig();
    setStatus($('botStatus'), 'Pengaturan API Bot Discord disimpan.', true);
  } catch (e) {
    setStatus($('botStatus'), String(e.message || e), false);
  }
});

async function saveSystemPrompt(value) {
  try {
    await api('PATCH', '/api/admin/config', { systemPrompt: value });
    await loadConfig();
    setStatus($('sysPromptStatus'),
      value ? 'System prompt disimpan — berlaku untuk semua model di aplikasi.'
        : 'System prompt dikosongkan — aplikasi memakai prompt bawaan.', true);
  } catch (e) {
    setStatus($('sysPromptStatus'), String(e.message || e), false);
  }
}

$('saveSystemPrompt').addEventListener('click', () => {
  saveSystemPrompt($('sysPrompt').value.trim());
});

$('savePrivacyConfig').addEventListener('click', async () => {
  try {
    await api('PATCH', '/api/admin/config', {
      zdrMode: $('cfgZdr').checked,
      ipRpm: Number($('cfgIpRpm').value) || 0,
    });
    await loadConfig();
    setStatus($('privacyStatus'),
      'Pengaturan privasi & batas IP disimpan.', true);
  } catch (e) {
    setStatus($('privacyStatus'), String(e.message || e), false);
  }
});

$('clearSystemPrompt').addEventListener('click', () => {
  if (!confirm('Kosongkan system prompt global? Aplikasi akan memakai prompt '
    + 'bawaannya.')) return;
  $('sysPrompt').value = '';
  saveSystemPrompt('');
});

// ─── Model skills (file MD) ────────────────────────────────────────
$('uploadSkillsBtn').addEventListener('click', async () => {
  const files = Array.from($('skillFiles').files || []);
  if (!files.length) {
    setStatus($('skillStatus'), 'Pilih file .md dulu.', false);
    return;
  }
  const notes = [];
  for (const file of files) {
    if (file.size > 160000) {
      notes.push(file.name + ': terlalu besar (maks 160 KB)');
      continue;
    }
    try {
      const md = (await file.text()).trim();
      if (!md) {
        notes.push(file.name + ': file kosong');
        continue;
      }
      // Kategori & model ditentukan SERVER dari nama file — otomatis.
      const result = await api('POST', '/api/admin/model-skills', {
        filename: file.webkitRelativePath || file.name,
        md,
      });
      const last = (result.skills || []).slice(-1)[0];
      notes.push(file.name + ' → ' + (last ? last.category : '?') +
        (result.duplicate ? ' (sudah ada)' : ''));
    } catch (e) {
      notes.push(file.name + ': ' + String((e && e.message) || e));
    }
  }
  $('skillFiles').value = '';
  await loadModelSkills();
  setStatus($('skillStatus'), notes.join(' · '), true);
});

$('refreshSkillsBtn').addEventListener('click', () => loadModelSkills());

$('skillRows').addEventListener('click', async (ev) => {
  const btn = ev.target.closest('[data-skill-del]');
  if (!btn) return;
  if (!confirm('Cabut skill ini? Skill lain tetap tersimpan.')) return;
  try {
    await api('DELETE', '/api/admin/model-skills/' +
      encodeURIComponent(btn.dataset.skillDel));
    await loadModelSkills();
    setStatus($('skillStatus'), 'Skill dicabut.', true);
  } catch (e) {
    setStatus($('skillStatus'), String((e && e.message) || e), false);
  }
});

// ─── Plans & ACC ─────────────────────────────────────────────────
$('saveWallets').addEventListener('click', async () => {
  const wallets = walletFromInputs();
  if (wallets.length === 0) {
    setStatus($('walletsStatus'),
      'Isi minimal satu ACC (ShopeePay/GoPay).', false);
    return;
  }
  try {
    await api('POST', '/api/admin/wallets', { wallets });
    setStatus($('walletsStatus'), 'ACC pembayaran disimpan.', true);
  } catch (e) {
    setStatus($('walletsStatus'), String(e.message || e), false);
  }
});

$('confirmAddPlan').addEventListener('click', () => {
  const name = $('planName').value.trim();
  if (!name) {
    setStatus($('plansStatus'), 'Nama paket wajib diisi.', false);
    $('planName').focus();
    return;
  }
  const num = (id) => Math.max(0, Math.floor(Number($(id).value) || 0));
  const plan = {
    id: 'plan-' + Date.now().toString(36),
    name,
    kind: $('planKind').value,
    priceIdr: num('planPrice'),
    saleType: $('planSaleType').value,
    discountPercent: Math.min(99, num('planDiscount')),
    saleEvent: $('planEvent').value.trim().slice(0, 80),
    saleUntil: dateInputToEpoch($('planUntil').value),
    saleStock: num('planStock'),
    credits: Math.max(0, Number($('planCredits').value) || 0),
    tokenBonus: num('planTokens'),
    reqQuota: num('planReq'),
    dailyReqLimit: num('planDailyReq'),
    tier: $('planTier').value || 'none',
    durationDays: num('planDuration'),
    description: $('planDescription').value.trim(),
    active: $('planActive').checked,
  };
  const tbody = $('planRows');
  const current = collectPlans();
  current.push(plan);
  renderPlanRows(current);
  closeFormDialog('planDialog');
  // Kosongkan form supaya pemakaian berikutnya benar-benar baru.
  ['planName', 'planEvent', 'planUntil', 'planDescription'].forEach((id) => {
    $(id).value = '';
  });
  setStatus($('plansStatus'), 'Paket ditambahkan — jangan lupa Simpan semua.', true);
});

$('savePlans').addEventListener('click', async () => {
  const plans = collectPlans().filter((p) => p.name);
  if (plans.length === 0) {
    setStatus($('plansStatus'), 'Minimal satu subscribe dengan nama.', false);
    return;
  }
  try {
    await api('POST', '/api/admin/plans', { plans });
    await loadPlansAdmin();
    setStatus($('plansStatus'), 'Subscribe tersimpan.', true);
  } catch (e) {
    setStatus($('plansStatus'), String(e.message || e), false);
  }
});

$('planRows').addEventListener('input', (ev) => {
  const tr = ev.target.closest('tr[data-id]');
  if (tr) updateSaleHint(tr);
});

$('planRows').addEventListener('change', (ev) => {
  const tr = ev.target.closest('tr[data-id]');
  if (tr) updateSaleHint(tr);
});

$('planRows').addEventListener('click', (ev) => {
  const btn = ev.target.closest('.delPlan');
  if (!btn) return;
  const tr = btn.closest('tr');
  if (tr) tr.remove();
});

document.querySelectorAll('.ordersTab').forEach((btn) => {
  btn.addEventListener('click', () => loadPlanOrders(btn.dataset.orders));
});
$('refreshOrderLogs').addEventListener('click', loadOrderLogs);
$('orderLogSearch').addEventListener('input', loadOrderLogs);
$('orderLogRows').addEventListener('click', (ev) => {
  const proofBtn = ev.target.closest('.proof-btn');
  if (proofBtn) {
    const item = proofCache[Number(proofBtn.dataset.proofI)];
    if (item) openMediaLightbox(item.src, item.kind);
  }
});

$('planOrderRows').addEventListener('click', async (ev) => {
  const proofBtn = ev.target.closest('.proof-btn');
  if (proofBtn) {
    const item = proofCache[Number(proofBtn.dataset.proofI)];
    if (item) openMediaLightbox(item.src, item.kind);
    return;
  }
  const approveBtn = ev.target.closest('.approvePlan');
  const rejectBtn = ev.target.closest('.rejectPlan');
  const target = approveBtn || rejectBtn;
  if (!target) return;
  const id = target.dataset.id;
  if (approveBtn) {
    if (!confirm('Setujui pesanan ini? Kredit/token/tier akan ditambahkan ke akun.')) {
      return;
    }
    try {
      await api('POST',
        `/api/admin/plan-orders/${encodeURIComponent(id)}/approve`);
      await loadPlanOrders('pending');
      setStatus($('planOrdersStatus'),
        'Pesanan disetujui — saldo masuk ke akun.', true);
    } catch (e) {
      setStatus($('planOrdersStatus'), String(e.message || e), false);
    }
    return;
  }
  const reason = prompt('Alasan penolakan:',
    'Bukti tidak valid / nominal tidak sesuai.');
  if (reason === null) return;
  try {
    await api('POST',
      `/api/admin/plan-orders/${encodeURIComponent(id)}/reject`,
      { reason });
    await loadPlanOrders('pending');
    setStatus($('planOrdersStatus'), 'Pesanan ditolak.', true);
  } catch (e) {
    setStatus($('planOrdersStatus'), String(e.message || e), false);
  }
});

$('tiers').addEventListener('change', () => {
  const tiers = $('tiers').value.split(',').map((t) => t.trim()).filter(Boolean);
  if (tiers.length) {
    config = { ...config, tiers };
    fillTierSelects();
  }
});

$('addAccount').addEventListener('click', async () => {
  const name = $('newName').value.trim();
  if (!name) {
    setStatus($('accountsInfo'), 'Nama akun wajib diisi.', false);
    return;
  }
  const id = 'acc_' + Date.now() + '_' + Math.floor(Math.random() * 65536);
  try {
    await api('POST', '/api/admin/accounts/' + encodeURIComponent(id), {
      id,
      name,
      discordId: $('newDiscordId').value.trim(),
      tier: $('newTier').value,
      role: 'user',
      tokenBalance: config.defaultTokenBalance ?? 0,
      creditBalance: 0,
      status: 'active',
    });
    $('newName').value = '';
    $('newDiscordId').value = '';
    const data = await api('GET', '/api/admin/accounts');
    currentAccounts = data.accounts || [];
    renderAccounts();
    setStatus($('accountsInfo'), 'Akun "' + name + '" dibuat.', true);
  } catch (e) {
    setStatus($('accountsInfo'), String(e.message || e), false);
  }
});

$('refreshAccounts').addEventListener('click', async () => {
  try {
    const data = await api('GET', '/api/admin/accounts');
    currentAccounts = data.accounts || [];
    renderAccounts();
  } catch (e) {
    setStatus($('accountsInfo'), String(e.message || e), false);
  }
});

$('accountRows').addEventListener('click', async (ev) => {
  const btn = ev.target.closest('button[data-act]');
  if (!btn) return;
  const tr = btn.closest('tr');
  const id = tr.dataset.id;
  const act = btn.dataset.act;
  try {
    if (act === 'delete') {
      if (!confirm('Hapus akun ini?')) return;
      await api('DELETE', '/api/admin/accounts/' + encodeURIComponent(id));
    } else if (act === 'plan-vip' || act === 'plan-pro' ||
               act === 'plan-extend' || act === 'plan-clear') {
      const tier = act === 'plan-vip' ? 'vip'
        : act === 'plan-pro' ? 'pro'
        : act === 'plan-extend' ? (btn.dataset.tier || 'vip')
        : 'none';
      if (act === 'plan-clear' && !confirm('Hapus subscribe dari akun ini?')) return;
      await api('POST', '/api/admin/accounts/' + encodeURIComponent(id), {
        id,
        planAction: act === 'plan-clear' ? 'clear' : 'set',
        planTier: tier,
        planDays: 30,
      });
    } else {
      const account = rowAccount(tr);
      if (act === 'ban') {
        const existing = currentAccounts.find((a) => a.id === id);
        account.status = existing && existing.status === 'banned' ? 'active' : 'banned';
      }
      await api('POST', '/api/admin/accounts/' + encodeURIComponent(id), account);
    }
    const data = await api('GET', '/api/admin/accounts');
    currentAccounts = data.accounts || [];
    renderAccounts();
    setStatus($('accountsInfo'),
      act === 'delete' ? 'Akun dihapus.' : 'Akun diperbarui.', true);
  } catch (e) {
    setStatus($('accountsInfo'), String(e.message || e), false);
  }
});

$('adminKey').addEventListener('keydown', (ev) => {
  if (ev.key === 'Enter') $('loginBtn').click();
});

// Selalu mulai dari layar login. Tidak ada auto-login dari secret tersimpan.
adminKey = '';

// ── Server manager (KV) ─────────────────────────────────────────────────
// Server + model + pricing diedit dari sini. Daemon manager hanya dipakai
// untuk status CPU/RAM/disk/network, log, start/stop.

let editingServerId = null;
let modelServerId = null;
let editingModelId = null;

function pricingLabel(model) {
  const p = model.pricing || {};
  const inReq = Number(p.inputPerReq) || 0;
  const in1M = Number(p.inputPer1M) || 0;
  const outReq = Number(p.outputPerReq) || 0;
  const out1M = Number(p.outputPer1M) || 0;
  const perReq = inReq + outReq;
  if (perReq > 0) {
    // /req = flat per panggilan. Dulu admin mengisi input & output terpisah,
    // jadi totalnya dijumlahkan dan ditampilkan apa adanya.
    return 'Per request: ' + fmtCredit(perReq) + ' (flat)' +
      (outReq > 0 ? ' = ' + fmtCredit(inReq) + ' + ' + fmtCredit(outReq) : '');
  }
  if (in1M > 0 || out1M > 0) {
    return '/1M: input ' + fmtPrice(in1M) + ' · output ' + fmtPrice(out1M);
  }
  return 'Gratis · pakai kuota token';
}

function pricingMode() {
  if ($('smModeReq').checked) return 'req';
  if ($('smMode1M').checked) return '1m';
  return 'free';
}

/// Tampilkan hanya field yang relevan dengan mode harga terpilih.
function updatePricingModeFields() {
  const mode = pricingMode();
  if ($('smPerReqGroup')) {
    $('smPerReqGroup').style.display = mode === 'req' ? 'flex' : 'none';
  }
  if ($('smPer1MGroup')) {
    $('smPer1MGroup').style.display = mode === '1m' ? 'flex' : 'none';
  }
  updateBillingModeHint();
}

/// Nama file model (`qwen2.5-coder-1.5b-instruct-q4_k_m.gguf`) → nama model
/// yang enak dibaca (`Qwen2.5 Coder 1.5B`). Sama dengan Worker & aplikasi.
function friendlyModelName(raw) {
  const original = String(raw || '').trim();
  if (!original) return '';
  let name = original.split(/[/\\]/).pop() || original;
  name = name.replace(
    /\.(gguf|ggml|litertlm|task|bin|safetensors|onnx|pt|pth)$/i, '');
  name = name.replace(/[-_.](i?q\d+(_[a-z0-9]+)*|f16|f32|bf16)$/i, '');
  name = name.replace(/[-_.](instruct|chat|it|hf)$/i, '');
  name = name.replace(/[-_]+/g, ' ').trim();
  if (!name) return original;
  return name
      .split(' ')
      .filter(Boolean)
      .map((word) => {
        if (/^\d/.test(word)) {
          return word.replace(/b$/i, 'B').replace(/m$/i, 'M');
        }
        return word.charAt(0).toUpperCase() + word.slice(1);
      })
      .join(' ');
}

/// Ikon kemampuan (emoji) supaya badge model cepat dipindai.
function capabilityIcon(value) {
  return ({
    text: '💬',
    image: '🖼️',
    vision: '👁️',
    file: '📄',
    pdf: '📕',
    tools: '🛠️',
    audio: '🎧',
    video: '🎬',
    'text-to-image': '💬→🖼️',
    'image-to-video': '🖼️→🎬',
    'text-to-voice': '💬→🔊',
    'video-to-voice': '🎬→🔊',
    'video-to-video': '🎬→🎬',
  }[String(value || '').toLowerCase()]) || '';
}

/// Label kemampuan singkat untuk badge di daftar model.
function capabilityLabel(value) {
  return ({
    text: 'Teks',
    image: 'Gambar',
    vision: 'Vision',
    file: 'File',
    pdf: 'PDF',
    tools: 'Tools',
    audio: 'Audio',
    video: 'Video',
    'text-to-image': 'Teks -> Gambar',
    'image-to-video': 'Gambar -> Video',
    'text-to-voice': 'Teks -> Suara',
    'video-to-voice': 'Video -> Suara',
    'video-to-video': 'Video -> Video',
  }[String(value || '').toLowerCase()]) || escapeHtml(String(value || ''));
}
function capabilityChips(model) {
  const caps = Array.isArray(model && model.capabilities) &&
    model.capabilities.length
    ? model.capabilities
    : ['text'];
  return '<span class="tag info">' +
    caps.map((c) => {
      const icon = capabilityIcon(c);
      return (icon ? icon + ' ' : '') + capabilityLabel(c);
    }).join(' · ') +
    '</span>';
}

/// Status operasional model: `active` (default), `maintenance`, `offline`.
/// Dipakai untuk badge di admin & dipropagasikan ke aplikasi user.
function normalizeHealth(value) {
  const raw = String(value == null ? '' : value).trim().toLowerCase();
  if (raw === 'maintenance') return 'maintenance';
  if (raw === 'offline' || raw === 'down') return 'offline';
  return 'active';
}

function healthMeta(value, note) {
  const status = normalizeHealth(value);
  const label = status === 'maintenance' ? 'Maintenance'
    : (status === 'offline' ? 'Offline' : 'Active');
  const cls = status === 'maintenance' ? 'warn'
    : (status === 'offline' ? 'off' : 'on');
  return { status, label, cls, note: String(note || '').trim() };
}

function healthBadge(model) {
  const meta = healthMeta(model && model.healthStatus, model && model.healthNote);
  return '<span class="tag ' + meta.cls + '"' +
    (meta.note ? ' title="' + escapeAttr(meta.note) + '"' : '') + '>' +
    meta.label + '</span>';
}

/// Select status untuk baris daftar model (perubahan langsung tersimpan).
function healthSelectRow(modelId, value) {
  const cur = normalizeHealth(value);
  const opts = [['active', 'Active'], ['maintenance', 'Maintenance'],
    ['offline', 'Offline']];
  return '<select class="health-select st-' + cur + '" data-model-health="' +
    escapeAttr(modelId) + '" title="Status model">' +
    opts.map(([id, text]) =>
      '<option value="' + id + '"' + (cur === id ? ' selected' : '') + '>' +
      text + '</option>').join('') + '</select>';
}

function healthSelect(field, value) {
  const cur = normalizeHealth(value);
  const opts = [['active', 'Active'], ['maintenance', 'Maintenance'],
    ['offline', 'Offline']];
  return '<select data-f="' + escapeAttr(field) + '" title="Status model">' +
    opts.map(([id, text]) =>
      '<option value="' + id + '"' + (cur === id ? ' selected' : '') + '>' +
      text + '</option>').join('') + '</select>';
}

const VENDORS = [
  ['auto', 'Auto — deteksi dari nama model'],
  ['anthropic', 'Anthropic'],
  ['openai', 'OpenAI'],
  ['deepseek', 'DeepSeek'],
  ['google', 'Google'],
  ['meta', 'Meta'],
  ['mistral', 'Mistral'],
  ['xai', 'xAI'],
  ['qwen', 'Qwen'],
  ['moonshot', 'Kimi (Moonshot)'],
  ['zhipu', 'Zhipu (GLM)'],
  ['minimax', 'MiniMax'],
  ['cohere', 'Cohere'],
  ['groq', 'Groq'],
  ['nvidia', 'NVIDIA'],
  ['nous', 'Nous Research'],
  ['bytedance', 'ByteDance'],
  ['other', 'Lainnya'],
];

function vendorOptions(selected) {
  const cur = String(selected || 'auto').trim().toLowerCase();
  return VENDORS.map(([id, label]) =>
    '<option value="' + escapeAttr(id) + '"' +
    (id === cur ? ' selected' : '') + '>' +
    escapeHtml(label) + '</option>').join('');
}

function vendorLabel(id) {
  const key = String(id || '').trim().toLowerCase();
  const found = VENDORS.find(([vid]) => vid === key);
  if (found) return found[1];
  return 'Lainnya';
}

function populateVendorSelects() {
  const sel = $('smVendor');
  if (sel) sel.innerHTML = vendorOptions('auto');
}

function modelRowHtml(model) {
  const tiers = (model.tierAccess || []).join(', ') || '-';
  const backend = model.backendModelId && model.backendModelId !== model.modelId
    ? ' · backend <span class="mono">' + escapeHtml(model.backendModelId) + '</span>'
    : '';
  // Model yang AI-nya belum jalan ditandai (harga/tier tetap tersimpan).
  const activeTag = model.active === false
    ? ' <span class="tag off">AI mati</span>'
    : ' <span class="tag on">aktif</span>';
  // Model yang disembunyikan admin: tidak muncul di aplikasi & request ditolak.
  const hidden = model.enabled === false;
  const hiddenTag = hidden ? ' <span class="tag off">disembunyikan</span>' : '';
  // Nama model saja — nama file .gguf tidak ditampilkan.
  const title = escapeHtml(model.name || friendlyModelName(model.modelId));
  const vendorTag = ' <span class="tag info">' +
    escapeHtml(vendorLabel(model.vendor)) + '</span>';
  const server = model.serverName ? ' · ' + escapeHtml(model.serverName) : '';
  // Cache hit/miss & pemakaian per model (dari endpoint /api/admin/model-stats).
  const stat = modelStats[String(model.modelId)] || null;
  const cacheMeta = stat
    ? ' · cache ' + (stat.hitRate || 0) + '% (hit ' + (stat.hits || 0) +
      ' / miss ' + (stat.misses || 0) + ') · ' + (stat.requests || 0) + ' req' +
      (stat.tokensPerSec > 0 ? ' · tok/s ' + (stat.tokensPerSec) : '')
    : '';
  return '<div class="model-row">' +
    '<div><b>' + title + '</b> ' +
    '<span class="tag">' + escapeHtml(tiers) + '</span>' + activeTag +
    ' ' + healthBadge(model) + hiddenTag + vendorTag +
    (model.rpmEnabled !== false
      ? ' <span class="tag on">RPM</span>'
      : ' <span class="tag info">bebas RPM</span>') +
    '<div class="meta">' + server +
    ' · ctx ' + (model.contextSize || 0) +
    ' · max ' + (model.maxOutput || 0) + cacheMeta +
    ' · id <span class="mono">' +
    escapeHtml(model.publicId || model.modelId) + '</span>' +
    backend + '</div>' +
    '<div class="price">' + escapeHtml(pricingLabel(model)) + '</div>' +
    capabilityChips(model) + '</div>' +
    '<div class="actions">' +
    healthSelectRow(model.modelId, model.healthStatus) +
    '<button data-model-toggle="' + escapeAttr(model.modelId) + '" ' +
    'data-model-enabled="' + (hidden ? '0' : '1') + '">' +
    (hidden ? 'Tampilkan' : 'Sembunyikan') + '</button>' +
    '<button data-model-edit="' + escapeAttr(model.modelId) + '">Edit</button>' +
    '</div></div>';
}

function nextServerId() {
  let n = gatewayServers.length + 1;
  while (gatewayServers.some((s) => String(s.id) === 'server-' + n)) n++;
  return 'server-' + n;
}

function renderGatewayServers() {
  const list = $('gatewayServerList');
  if (!list) return;
  if (!gatewayServers.length) {
    list.innerHTML = '<div class="hint">Belum ada server. Isi Manager URL + ' +
      'secret key manager VPS di form atas, lalu tekan ' +
      '<b>Tambah server &amp; deteksi model</b>.</div>';
    return;
  }
  list.innerHTML = gatewayServers.map((s) => {
    const models = serverModels.filter((m) => String(m.serverId || '') === String(s.id));
    const cache = managerCache[String(s.id)];
    const daemons = daemonsFor(s);
    const live = daemons[0] || null;
    const st = (live && live.stats) || {};
    const ramRatio = st.ramTotalMb ? (st.ramUsedMb / st.ramTotalMb) * 100 : 0;
    const diskRatio = st.diskTotalGb ? (st.diskUsedGb / st.diskTotalGb) * 100 : 0;
    const enabled = s.enabled !== false;
    const running = daemons.filter((d) => d.running).length;
    const liveTag = daemons.length
      ? '<span class="tag ' + (running ? 'on' : 'off') + '">' +
        running + '/' + daemons.length + ' running</span>'
      : '<span class="tag off">' +
        (s.managerUrl ? 'Daemon offline' : 'Tanpa manager URL') + '</span>';
    const mgrKeyTag = s.hasManagerKey
      ? '<span class="tag on">Manager key ✓</span>'
      : (s.managerUrl ? '<span class="tag off">Manager key kosong</span>' : '');
    let stats;
    if (live) {
      stats = '<div class="stats">' +
        statTile('CPU', fmtNum(st.cpuPercent, 0) + '%', st.cpuPercent) +
        statTile('RAM', fmtNum(st.ramUsedMb, 0) + ' MB', ramRatio) +
        statTile('Disk', fmtNum(st.diskUsedGb, 0) + ' GB', diskRatio) +
        statTile('Net', fmtNum(st.netDownMbps, 1) + '↓ ' +
          fmtNum(st.netUpMbps, 1) + '↑') +
        '</div>';
    } else if (!String(s.managerUrl || '').trim()) {
      stats = '<div class="hint" style="margin-top:8px">Manager URL belum ' +
        'diisi — CPU/RAM/network VPS ini belum bisa dipantau.</div>';
    } else if (cache && !cache.ok) {
      stats = '<div class="hint" style="margin-top:8px">Gagal menghubungi ' +
        'daemon manager: ' + escapeHtml(cache.error || '') + '</div>';
    } else {
      stats = '<div class="hint" style="margin-top:8px">Memuat statistik ' +
        'daemon…</div>';
    }
    const daemonBlock = daemons.length
      ? '<div class="model-head"><h3>Proses AI (' + daemons.length + ')</h3></div>' +
        daemons.map((d) => {
          const key = s.id + '::' + d.id;
          const open = !!managerLogsOpen[key];
          return '<div class="model-row">' +
            '<div><b>' + escapeHtml(d.name || d.id) + '</b> ' +
            '<span class="tag ' + (d.running ? 'on' : 'off') + '">' +
            (d.running ? 'Running' : 'Stopped') + '</span>' +
            '<div class="meta"><span class="mono">' + escapeHtml(d.id) + '</span>' +
            (d.runtime ? ' · ' + escapeHtml(d.runtime) : '') +
            (d.port ? ' · port ' + d.port : '') +
            (d.apiUrl ? ' · ' + escapeHtml(d.apiUrl) : '') + '</div></div>' +
            '<div class="actions">' +
            (d.running
              ? '<button class="danger" data-mgr-action="stop" data-server="' +
                escapeAttr(s.id) + '" data-daemon="' + escapeAttr(d.id) +
                '">Stop</button>'
              : '<button class="primary" data-mgr-action="start" data-server="' +
                escapeAttr(s.id) + '" data-daemon="' + escapeAttr(d.id) +
                '">Start AI</button>') +
            '<button data-mgr-action="logs" data-server="' + escapeAttr(s.id) +
            '" data-daemon="' + escapeAttr(d.id) + '">' +
            (open ? 'Tutup log' : 'Lihat log') + '</button>' +
            '</div></div>' +
            (open
              ? '<div class="logs" id="logs-' + escapeAttr(key) + '">' +
                ((managerLogsText[key] || []).length
                  ? managerLogsText[key].map((l) =>
                    '<div>' + escapeHtml(l) + '</div>').join('')
                  : 'memuat…') + '</div>'
              : '');
        }).join('')
      : '';
    const modelBlock =
      '<div class="model-head"><h3>Model (' + models.length + ') · otomatis</h3>' +
      '<button data-srv-detect="' + escapeAttr(s.id) + '">Deteksi model</button>' +
      '</div>' +
      (models.length
        ? models.map(modelRowHtml).join('')
        : '<div class="empty">Belum ada model terdeteksi. Tekan ' +
          '<b>Deteksi model</b> untuk mengambil daftar dari daemon VPS.</div>');
    return '<div class="srv">' +
      '<div class="srv-head"><b>' + escapeHtml(s.name || s.id) + '</b>' +
      '<span class="tag ' + (enabled ? 'on' : 'off') + '">' +
      (enabled ? 'Aktif' : 'Nonaktif') + '</span>' +
      (s.runtime ? '<span class="tag">' + escapeHtml(s.runtime) + '</span>' : '') +
      mgrKeyTag + liveTag + '</div>' +
      '<div class="srv-sub"><span class="mono">' + escapeHtml(s.id) + '</span> · ' +
      (s.managerUrl
        ? 'daemon <span class="mono">' + escapeHtml(s.managerUrl) + '</span>'
        : 'Manager URL belum diisi') +
      (s.notes ? ' · ' + escapeHtml(s.notes) : '') + '</div>' +
      stats +
      daemonBlock +
      '<div>' + modelBlock + '</div>' +
      '<div class="srv-actions">' +
      '<button data-srv-edit="' + escapeAttr(s.id) + '">Edit server</button>' +
      '<button class="danger" data-srv-del="' + escapeAttr(s.id) + '">Hapus server</button>' +
      '</div>' +
      '</div>';
  }).join('');
}

/// Ringkasan + daftar semua model (VPS + provider API) dengan statusnya.
function renderModelHealth() {
  const list = $('modelHealthList');
  const summary = $('modelHealthSummary');
  if (!list) return;
  // Kumpulkan entri seragam: { key, id, name, source, health, note }.
  const entries = [];
  for (const m of serverModels) {
    entries.push({
      kind: 'server',
      id: String(m.modelId),
      name: m.name || friendlyModelName(m.modelId),
      source: m.serverName || 'Server VPS',
      health: normalizeHealth(m.healthStatus),
      note: m.healthNote || '',
      enabled: m.enabled !== false,
    });
  }
  for (const p of apiProviders) {
    providerModelsOf(p).forEach((m, index) => {
      entries.push({
        kind: 'provider',
        id: String(p.id) + '|' + index,
        name: m.name || m.modelId,
        source: (p.name || p.id) + ' · API',
        health: normalizeHealth(m.healthStatus),
        note: m.healthNote || '',
        enabled: m.enabled !== false,
      });
    });
  }
  if (summary) {
    const count = (st) => entries.filter((e) => e.health === st).length;
    summary.innerHTML =
      '<span class="mh-pill all">' + entries.length + ' model</span>' +
      '<span class="mh-pill st-active">' + count('active') + ' active</span>' +
      '<span class="mh-pill st-maintenance">' + count('maintenance') +
      ' maintenance</span>' +
      '<span class="mh-pill st-offline">' + count('offline') +
      ' offline</span>';
  }
  if (!entries.length) {
    list.innerHTML = '<div class="hint">Belum ada model di dashboard.</div>';
    return;
  }
  // Urutkan: yang bermasalah dulu supaya cepat terlihat.
  const order = { offline: 0, maintenance: 1, active: 2 };
  const sorted = entries.slice().sort((a, b) =>
    (order[a.health] ?? 3) - (order[b.health] ?? 3) ||
    a.name.localeCompare(b.name));
  list.innerHTML = sorted.map((e) => {
    const attr = ' data-mh-kind="' + e.kind + '" data-mh-id="' +
      escapeAttr(e.id) + '"';
    return '<div class="mh-row">' +
      '<div class="mh-info"><b>' + escapeHtml(e.name) + '</b>' +
      healthBadge({ healthStatus: e.health, healthNote: e.note }) +
      (e.enabled ? '' : '<span class="tag off">disembunyikan</span>') +
      '<div class="mh-meta">' + escapeHtml(e.source) +
      (e.note ? ' · ' + escapeHtml(e.note) : '') + '</div></div>' +
      '<select class="health-select st-' + e.health + '"' + attr + '>' +
      [['active', 'Active'], ['maintenance', 'Maintenance'],
        ['offline', 'Offline']].map(([id, text]) =>
        '<option value="' + id + '"' +
        (e.health === id ? ' selected' : '') + '>' + text +
        '</option>').join('') + '</select>' +
      '</div>';
  }).join('');
}

$('modelHealthList') && $('modelHealthList').addEventListener('change',
  async (ev) => {
    const sel = ev.target.closest('select[data-mh-kind]');
    if (!sel) return;
    const kind = sel.getAttribute('data-mh-kind');
    const id = sel.getAttribute('data-mh-id');
    const status = normalizeHealth(sel.value);
    sel.classList.remove('st-active', 'st-maintenance', 'st-offline');
    sel.classList.add('st-' + status);
    const el = $('modelHealthStatus') || $('serverModelStatus');
    try {
      if (kind === 'server') {
        await api('POST', '/api/admin/server-models', {
          modelId: id, healthStatus: status,
        });
      } else {
        const [providerId, indexRaw] = id.split('|');
        const p = apiProviders.find((x) => String(x.id) === String(providerId));
        if (!p) return;
        const models = providerModelsOf(p).map((m, index) => ({
          ...m,
          healthStatus: index === Number(indexRaw)
            ? status : normalizeHealth(m.healthStatus),
        }));
        await api('POST', '/api/admin/api-providers', {
          id: p.id,
          name: p.name,
          baseUrl: p.baseUrl,
          apiKey: '',
          gatewayId: p.gatewayId || '',
          format: p.format,
          tierAccess: p.tierAccess,
          enabled: p.enabled !== false,
          models,
        });
        apiProviders = apiProviders.map((x) =>
          String(x.id) === String(p.id) ? { ...x, models } : x);
      }
      await loadGatewayData(true);
      setStatus(el, 'Status model → ' + healthMeta(status).label + '.', true);
    } catch (e) {
      await loadGatewayData(true).catch(() => {});
      setStatus(el, String(e.message || e), false);
    }
  });

async function loadGatewayData(silent) {
  try {
    const [srv, mods, stats, providers] = await Promise.all([
      api('GET', '/api/admin/servers'),
      api('GET', '/api/admin/server-models'),
      api('GET', '/api/admin/model-stats').catch(() => ({ models: [] })),
      api('GET', '/api/admin/api-providers').catch(() => ({ providers: [] })),
    ]);
    gatewayServers = srv.servers || [];
    serverModels = mods.models || [];
    apiProviders = providers.providers || apiProviders;
    // Cache hit/miss & jumlah pemakaian per model.
    modelStats = {};
    for (const m of (stats && stats.models) || []) {
      if (m && m.modelId) modelStats[String(m.modelId)] = m;
    }
    renderGatewayServers();
    renderModelHealth();
    if (!silent) {
      setStatus($('serverModelStatus'),
        gatewayServers.length + ' server · ' + serverModels.length + ' model', true);
    }
  } catch (e) {
    setStatus($('serverModelStatus'), String(e.message || e), false);
  }
}

function fillModelFormFrom(model) {
  $('smModelId').value = model ? model.modelId : '';
  // ID yang dilihat client di /v1/models — bukan path file VPS.
  if ($('smPublicId')) {
    $('smPublicId').textContent = model && model.publicId
      ? 'ID publik gateway: ' + model.publicId
      : '';
  }
  $('smName').value = model ? (model.name || '') : '';
  // RPM per model bisa dimatikan. Default: aktif.
  const rpmModel = model || {};
  $('smRpmEnabled').checked =
    model ? rpmModel.rpmEnabled !== false : true;
  // Kemampuan terdeteksi otomatis — tampilkan saja (read-only).
  const capsAuto = $('smCapsAuto');
  if (capsAuto) {
    const caps = model && Array.isArray(model.capabilities) &&
        model.capabilities.length
      ? model.capabilities
      : ['text'];
    capsAuto.innerHTML = model
      ? 'Terdeteksi: <b>' + caps.map(capabilityLabel).join(', ') +
        '</b>'
      : '';
  }
  // Vendor/perusahaan pembuat model (logo di aplikasi). 'auto' = deteksi
  // dari nama model.
  const smVendor = $('smVendor');
  if (smVendor) smVendor.value = model && model.vendor ? model.vendor : 'auto';
  // Context & max output diisi otomatis oleh Worker dari `/props` server saat
  // deteksi model. Nilainya hanya bisa diubah manual di kode bila perlu.
  const smOutputMode = $('smOutputMode');
  if (smOutputMode) {
    smOutputMode.value = (model && model.outputMode) || 'auto';
  }
  const smMaxManual = $('smMaxOutputManual');
  if (smMaxManual) {
    const configured = model ? Number(model.maxOutput) || 0 : 0;
    const ctxLimit = model ? Number(model.contextSize) || 0 : 0;
    smMaxManual.max = ctxLimit > 0 ? ctxLimit : 1048576;
    smMaxManual.value = configured;
  }
  const smReasoning = $('smReasoning');
  if (smReasoning) {
    smReasoning.checked = !!(model && (model.reasoning || model.thinking));
  }
  const autoLimits = $('smAutoLimits');
  if (autoLimits) {
    autoLimits.innerHTML = model
      ? 'Context &amp; max output terisi otomatis dari server ' +
        '(llama-server <span class="mono">/props</span>) saat ' +
        '<b>Deteksi model</b>. Ditampilkan hanya sebagai informasi.'
      : '';
  }
  const tiers = (model && model.tierAccess) || ['free', 'pro', 'vip'];
  $('smTierFree').checked = tiers.includes('free');
  $('smTierPro').checked = tiers.includes('pro');
  $('smTierVip').checked = tiers.includes('vip');
  const p = (model && model.pricing) || {};
  const inReq = Number(p.inputPerReq) || 0;
  const outReq = Number(p.outputPerReq) || 0;
  const in1M = Number(p.inputPer1M) || 0;
  const out1M = Number(p.outputPer1M) || 0;
  // /req punya harga input & output terpisah. Total tagihan = input + output.
  $('smInputPerReq').value = inReq || 0;
  $('smOutputPerReq').value = outReq || 0;
  $('smInputPer1M').value = in1M || 0;
  $('smOutputPer1M').value = out1M || 0;
  if (inReq > 0 || outReq > 0) {
    $('smModeReq').checked = true;
  } else if (in1M > 0 || out1M > 0) {
    $('smMode1M').checked = true;
  } else {
    $('smModeFree').checked = true;
  }
  $('smEnabled').checked = !model || model.enabled !== false;
  if ($('smHealthStatus')) {
    $('smHealthStatus').value = normalizeHealth(model && model.healthStatus);
  }
  if ($('smHealthNote')) {
    $('smHealthNote').value = (model && model.healthNote) || '';
  }
  const smEvent = $('smEventEndAt');
  if (smEvent) {
    const end = Number(model && model.eventEndAt) || 0;
    smEvent.value = end > 0 ? new Date(end).toISOString().slice(0, 10) : '';
  }
  updatePricingModeFields();
}

/// Aturan tagihan (sama dengan Worker):
///   model berlabel FREE  → dipotong dari kuota TOKEN user
///   model berlabel PRO/VIP → dipotong dari KREDIT user
/// /req = flat per panggilan, /1M = volume token input/output.
function updateBillingModeHint() {
  const el = $('smBillingMode');
  if (!el) return;
  const isFree = $('smTierFree').checked;
  const mode = pricingMode();
  const inReq = Number($('smInputPerReq').value) || 0;
  const outReq = Number($('smOutputPerReq').value) || 0;
  const perReq = inReq + outReq;
  const in1M = Number($('smInputPer1M').value) || 0;
  const out1M = Number($('smOutputPer1M').value) || 0;
  const priced = mode === 'req'
    ? perReq > 0
    : (mode === '1m' ? (in1M > 0 || out1M > 0) : false);
  const label = isFree ? 'FREE' : 'PRO/VIP';
  const wallet = isFree ? 'kuota <b>TOKEN</b> user' : '<b>KREDIT</b> user';
  let text = 'Label model: <b>' + label + '</b> → pemakaian dipotong dari ' +
    wallet + '.';
  if (!priced) {
    text += ' Tanpa harga → <b>gratis</b> (tidak ada pemotongan kredit).';
  } else if (mode === 'req') {
    text += ' Skema <b>/req</b>: input ' + fmtCredit(inReq) +
      ' + output ' + fmtCredit(outReq) + ' = ' + fmtCredit(perReq) +
      ' per panggilan (flat, berapa pun panjang jawabannya).';
  } else {
    text += ' Skema <b>/1M</b>: input ' + fmtPrice(in1M) +
      ' + output ' + fmtPrice(out1M) + ' per 1 juta token. Contoh 1.000 token' +
      ' input + 1.000 token output = ' +
      fmtCredit((in1M + out1M) / 1000) + '.';
  }
  el.innerHTML = text;
}

['smTierFree', 'smTierPro', 'smTierVip', 'smInputPerReq', 'smOutputPerReq',
  'smInputPer1M', 'smOutputPer1M'].forEach((id) => {
  const node = $(id);
  if (node) node.addEventListener('input', updateBillingModeHint);
});

['smModeFree', 'smModeReq', 'smMode1M'].forEach((id) => {
  const node = $(id);
  if (node) node.addEventListener('change', updatePricingModeFields);
});

function fillServerFormFrom(server) {
  $('srvId').value = server ? server.id : '';
  $('srvId').readOnly = !!server;
  $('srvName').value = server ? (server.name || '') : '';
  $('srvIp').value = server ? (server.ip || '') : '';
  $('srvPort').value = server ? (server.port || '') : '';
  $('srvManagerKey').value = '';
  $('srvManagerKey').placeholder = server && server.hasManagerKey
    ? 'Tersimpan — kosongkan = tidak diubah'
    : 'secret key tool Python';
  $('srvEnabled').value = server && server.enabled === false ? '0' : '1';
  $('srvNotes').value = server ? (server.notes || '') : '';
}

function resetServerForm() {
  editingServerId = null;
  fillServerFormFrom(null);
  $('srvFormTitle').textContent = 'Tambah server AI (VPS baru)';
  $('saveServerEntry').textContent = 'Tambah server & deteksi model';
  setStatus($('serverModelStatus'), '', null);
}

function editServerEntry(id) {
  const server = gatewayServers.find((s) => String(s.id) === String(id));
  if (!server) return;
  editingServerId = server.id;
  fillServerFormFrom(server);
  $('srvFormTitle').textContent = 'Edit server: ' + (server.name || server.id);
  $('saveServerEntry').textContent = 'Simpan perubahan';
  $('srvIp').focus();
  $('srvFormTitle').scrollIntoView({ behavior: 'smooth', block: 'center' });
}

function openModelDialog(serverId, modelId) {
  const server = gatewayServers.find((s) => String(s.id) === String(serverId));
  if (!server) return;
  const model = serverModels.find((m) => String(m.modelId) === String(modelId));
  if (!model) {
    setStatus($('serverModelStatus'), 'Model tidak ditemukan — deteksi ulang.',
      false);
    return;
  }
  modelServerId = server.id;
  editingModelId = model.modelId;
  fillModelFormFrom(model);
  $('modelDialogTitle').textContent = 'Edit model · ' +
    (model.name || friendlyModelName(model.modelId));
  $('modelDialogServer').innerHTML = 'Server: <b>' +
    escapeHtml(server.name || server.id) + '</b>' +
    (model.apiUrl || server.baseUrl
      ? ' · <span class="mono">' +
        escapeHtml(model.apiUrl || server.baseUrl) + '</span>'
      : '') +
    (model.daemonId ? ' · daemon <span class="mono">' +
      escapeHtml(model.daemonId) + '</span>' : '') +
    (model.backendModelId && model.backendModelId !== model.modelId
      ? ' · backend <span class="mono">' +
        escapeHtml(model.backendModelId) + '</span>'
      : '');
  setStatus($('modelDialogStatus'), '', null);
  $('modelDialog').showModal();
  setTimeout(() => $('smName').focus(), 50);
}

function closeModelDialog() {
  editingModelId = null;
  modelServerId = null;
  if ($('modelDialog').open) $('modelDialog').close();
}

$('saveServerEntry').addEventListener('click', async () => {
  const ip = $('srvIp').value.trim();
  const port = Number($('srvPort').value) || 0;
  if (!ip || !port) {
    setStatus($('serverModelStatus'),
      'IP VPS + port /manager wajib diisi.', false);
    (ip ? $('srvPort') : $('srvIp')).focus();
    return;
  }
  const wasEditing = !!editingServerId;
  const id = $('srvId').value.trim() ||
    (wasEditing ? editingServerId : nextServerId());
  const serverBody = {
    id,
    name: $('srvName').value.trim() ||
      (wasEditing ? id : 'Server ' + (gatewayServers.length + 1)),
    ip,
    port,
    enabled: $('srvEnabled').value === '1',
    notes: $('srvNotes').value.trim(),
  };
  // Secret kosong saat edit = pertahankan key lama di server.
  const managerKey = $('srvManagerKey').value.trim();
  if (managerKey) {
    serverBody.managerKey = managerKey;
    managerKeyCache.set(id, managerKey);
  }
  setStatus($('serverModelStatus'), 'Menyimpan server & mendeteksi model…', null);
  try {
    const result = await api('POST', '/api/admin/servers', serverBody);
    const savedId = (result.server && result.server.id) || id;
    await loadGatewayData(true);
    resetServerForm();
    const detection = result.detection || {};
    if (detection.ok) {
      setStatus($('serverModelStatus'),
        (wasEditing ? 'Server "' + savedId + '" diperbarui. ' :
          'Server "' + savedId + '" ditambahkan. ') +
        detection.count + ' model terdeteksi dari ' +
        (detection.daemons || 0) + ' proses AI' +
        (detection.added && detection.added.length
          ? ' · baru: ' + detection.added.join(', ') : '') +
        (detection.removed && detection.removed.length
          ? ' · dihapus: ' + detection.removed.join(', ') : '') + '.', true);
    } else {
      setStatus($('serverModelStatus'),
        'Server "' + savedId + '" disimpan, tapi deteksi model gagal: ' +
        (detection.error || 'tidak diketahui') +
        ' — periksa Manager URL + secret manager, lalu tekan Deteksi model.',
        false);
    }
    await loadManagerFor(result.server || { id: savedId });
    renderGatewayServers();
  } catch (e) {
    setStatus($('serverModelStatus'), String(e.message || e), false);
  }
});

async function detectServerModels(serverId) {
  const server = gatewayServers.find((s) => String(s.id) === String(serverId));
  if (!server) return;
  setStatus($('serverModelStatus'),
    'Mendeteksi model dari daemon ' + (server.managerUrl || server.id) + '…',
    null);
  try {
    const result = await api('POST',
      '/api/admin/servers/' + encodeURIComponent(server.id) + '/detect-models');
    await loadGatewayData(true);
    setStatus($('serverModelStatus'),
      (result.count || 0) + ' model terdeteksi di "' + server.id + '"' +
      (result.added && result.added.length
        ? ' · baru: ' + result.added.join(', ') : '') +
      (result.removed && result.removed.length
        ? ' · dihapus: ' + result.removed.join(', ') : '') + '.', true);
    await loadManagerFor(server);
    renderGatewayServers();
  } catch (e) {
    setStatus($('serverModelStatus'), 'Deteksi model gagal: ' +
      String(e.message || e), false);
  }
}

$('saveModelEntry').addEventListener('click', async () => {
  const server = gatewayServers.find((s) => String(s.id) === String(modelServerId));
  if (!server) {
    setStatus($('modelDialogStatus'), 'Pilih server dulu.', false);
    return;
  }
  const modelId = $('smModelId').value.trim();
  if (!modelId) {
    setStatus($('modelDialogStatus'), 'Model ID wajib diisi.', false);
    return;
  }
  const tierAccess = [];
  if ($('smTierFree').checked) tierAccess.push('free');
  if ($('smTierPro').checked) tierAccess.push('pro');
  if ($('smTierVip').checked) tierAccess.push('vip');
  if (!tierAccess.length) {
    setStatus($('modelDialogStatus'), 'Minimal satu tier harus dipilih.', false);
    return;
  }
  const model = serverModels.find((m) => String(m.modelId) === String(modelId));
  // Context diisi worker dari /props server; output mengikuti mode Auto/Manual.
  const ctx = model ? Number(model.contextSize) || 0 : 0;
  const outputMode = ($('smOutputMode') || {}).value || 'auto';
  const rawMax = Number(($('smMaxOutputManual') || {}).value) || 0;
  const max = outputMode === 'manual'
    ? Math.min(ctx > 0 ? ctx : 1048576, Math.max(0, rawMax))
    : (model ? Number(model.maxOutput) || 0 : 0);
  // Satu mode harga saja: /req (flat), /1M (token), atau gratis.
  const mode = pricingMode();
  const pricing = {
    inputPerReq: mode === 'req' ? (Number($('smInputPerReq').value) || 0) : 0,
    outputPerReq: mode === 'req' ? (Number($('smOutputPerReq').value) || 0) : 0,
    inputPer1M: mode === '1m' ? (Number($('smInputPer1M').value) || 0) : 0,
    outputPer1M: mode === '1m' ? (Number($('smOutputPer1M').value) || 0) : 0,
  };
  const eventRaw = ($('smEventEndAt') || {}).value || '';
  const eventEndAt = eventRaw
    ? new Date(eventRaw + 'T23:59:59').getTime()
    : 0;
  try {
    await api('POST', '/api/admin/server-models', {
      modelId,
      backendModelId: (model && model.backendModelId) || modelId,
      name: $('smName').value.trim() || modelId,
      serverId: server.id,
      // serverUrl/apiUrl/runtime mengikuti server; Worker mempertahankan
      // nilai lama kalau field ini tidak dikirim.
      contextSize: ctx,
      maxOutput: max,
      outputMode,
      reasoning: !!($('smReasoning') && $('smReasoning').checked),
      tierAccess,
      pricing,
      rpmEnabled: $('smRpmEnabled').checked,
      // Kemampuan terdeteksi otomatis oleh Worker — tidak dikirim dari sini.
      vendor: $('smVendor') ? $('smVendor').value : 'auto',
      enabled: $('smEnabled').checked,
      healthStatus: ($('smHealthStatus') || {}).value || 'active',
      healthNote: (($('smHealthNote') || {}).value || '').trim(),
      eventEndAt,
    });
    await loadGatewayData(true);
    closeModelDialog();
    setStatus($('serverModelStatus'),
      'Model "' + modelId + '" diperbarui.', true);
  } catch (e) {
    setStatus($('modelDialogStatus'), String(e.message || e), false);
  }
});

$('cancelModelDialog').addEventListener('click', closeModelDialog);
$('modelDialog').addEventListener('cancel', (ev) => {
  ev.preventDefault();
  closeModelDialog();
});

// Jendela modal form (provider / plan): buka & tutap dari satu tempat.
function openFormDialog(id) {
  const dlg = $(id);
  if (dlg && !dlg.open) dlg.showModal();
}
function closeFormDialog(id) {
  const dlg = $(id);
  if (dlg && dlg.open) dlg.close();
}
document.querySelectorAll('[data-open-dialog]').forEach((btn) => {
  btn.addEventListener('click', () => openFormDialog(btn.dataset.openDialog));
});
document.querySelectorAll('[data-close-dialog]').forEach((btn) => {
  btn.addEventListener('click', () => closeFormDialog(btn.dataset.closeDialog));
});
document.querySelectorAll('dialog.form-dialog').forEach((dlg) => {
  dlg.addEventListener('click', (ev) => {
    if (ev.target === dlg) dlg.close();
  });
  dlg.addEventListener('cancel', (ev) => {
    ev.preventDefault();
    dlg.close();
  });
});
if ($('openProviderDialog')) {
  $('openProviderDialog').addEventListener('click', () => {
    openFormDialog('providerDialog');
  });
}

// Ubah status model langsung dari daftar (Active / Maintenance / Offline).
$('gatewayServerList').addEventListener('change', async (ev) => {
  const sel = ev.target.closest('select[data-model-health]');
  if (!sel) return;
  const modelId = sel.getAttribute('data-model-health');
  const model = serverModels.find((m) =>
    String(m.modelId) === String(modelId));
  if (!model) return;
  const status = normalizeHealth(sel.value);
  sel.classList.remove('st-active', 'st-maintenance', 'st-offline');
  sel.classList.add('st-' + status);
  try {
    await api('POST', '/api/admin/server-models', {
      modelId: model.modelId,
      healthStatus: status,
    });
    await loadGatewayData(true);
    setStatus($('serverModelStatus'),
      'Status "' + (model.name || model.modelId) + '" → ' +
      healthMeta(status).label + '.', true);
  } catch (e) {
    await loadGatewayData(true).catch(() => {});
    setStatus($('serverModelStatus'), String(e.message || e), false);
  }
});

$('resetServerForm').addEventListener('click', resetServerForm);
$('refreshGatewayServers').addEventListener('click', () => loadGatewayData(false));

$('gatewayServerList').addEventListener('click', async (ev) => {
  const btn = ev.target.closest('button');
  if (!btn) return;
  try {
    if (btn.dataset.srvEdit) {
      editServerEntry(btn.dataset.srvEdit);
      return;
    }
    if (btn.dataset.srvDetect) {
      await detectServerModels(btn.dataset.srvDetect);
      return;
    }
    if (btn.dataset.mgrAction) {
      const serverId = btn.dataset.server;
      const daemonId = btn.dataset.daemon;
      if (btn.dataset.mgrAction === 'start') {
        await mgrStart(serverId, daemonId);
      } else if (btn.dataset.mgrAction === 'stop') {
        await mgrStop(serverId, daemonId);
      } else if (btn.dataset.mgrAction === 'logs') {
        await mgrLogs(serverId, daemonId);
      }
      return;
    }
    if (btn.dataset.modelToggle) {
      const model = serverModels.find((m) =>
        String(m.modelId) === String(btn.dataset.modelToggle));
      if (!model) return;
      const nextEnabled = btn.dataset.modelEnabled !== '1';
      await api('POST', '/api/admin/server-models', {
        modelId: model.modelId,
        enabled: nextEnabled,
      });
      await loadGatewayData(true);
      setStatus($('serverModelStatus'),
        'Model "' + (model.name || model.modelId) + '" ' +
        (nextEnabled ? 'ditampilkan ke user.' : 'disembunyikan dari user.'), true);
      return;
    }
    if (btn.dataset.modelEdit) {
      const model = serverModels.find((m) =>
        String(m.modelId) === String(btn.dataset.modelEdit));
      if (!model) return;
      openModelDialog(model.serverId, model.modelId);
      return;
    }
    if (btn.dataset.srvDel) {
      const id = btn.dataset.srvDel;
      if (!confirm('Hapus server "' + id + '" beserta modelnya?')) return;
      await api('DELETE', '/api/admin/servers/' + encodeURIComponent(id));
      await loadGatewayData(true);
      if (editingServerId === id) resetServerForm();
      setStatus($('serverModelStatus'), 'Server "' + id + '" dihapus.', true);
    }
  } catch (e) {
    setStatus($('serverModelStatus'), String(e.message || e), false);
  }
});

// ── API Key Logs ────────────────────────────────────────────────────────

// ── Provider API eksternal ─────────────────────────────────────────────
// Admin cukup mengisi base URL + API key. Model provider tampil di aplikasi
// sebagai `api:<id>`; request tetap lewat gateway supaya API key aman.
let apiProviders = [];
let editingProviderId = '';
let apiModelSeq = 0;

// Model efektif provider. Data KV format lama hanya punya satu `model`.
function providerModelsOf(provider) {
  if (Array.isArray(provider.models) && provider.models.length) {
    return provider.models;
  }
  if (provider.model) {
    return [{
      key: 'default',
      modelId: provider.model,
      name: provider.name || provider.model,
      contextSize: provider.contextSize || 0,
      maxOutput: provider.maxOutput || 0,
      dailyRequestLimit: provider.dailyRequestLimit || 0,
      pricing: provider.pricing || {},
      enabled: true,
    }];
  }
  return [];
}

// Helper kecil: input field untuk baris model provider (dipakai providerModelRowHtml).
function input(field, type, value, extra) {
  return '<input type="' + type + '" data-f="' + escapeAttr(field) +
    '" value="' + escapeAttr(value == null ? '' : value) + '"' +
    (extra || '') + '>';
}

function providerModelRowHtml(model) {
  const m = model || {};
  const pricing = m.pricing || {};
  const id = 'apm_' + (++apiModelSeq);
  return '<div class="ap-model-row" data-row="' + id + '">' +
    input('name', 'text', m.name || '', ' placeholder="Nama model"') +
    input('modelId', 'text', m.modelId || '',
      ' placeholder="@cf/moonshotai/kimi-k2.6"') +
    input('inputPer1M', 'number', pricing.inputPer1M || 0, ' min="0" step="0.01" placeholder="0"') +
    input('outputPer1M', 'number', pricing.outputPer1M || 0, ' min="0" step="0.01" placeholder="0"') +
    input('inputPerReq', 'number', pricing.inputPerReq || 0, ' min="0" step="0.0001" placeholder="0"') +
    input('outputPerReq', 'number', pricing.outputPerReq || 0, ' min="0" step="0.0001" placeholder="0"') +
    '<label class="ap-on" title="Jatah RPM user dipotong model ini. Hapus centang kalau model ini bebas dipakai tanpa memotong RPM.">' +
    '<input type="checkbox" data-f="rpmEnabled"' +
    (m.rpmEnabled !== false ? ' checked' : '') + '> RPM</label>' +
    '<label class="ap-on"><input type="checkbox" data-f="enabled"' +
    (m.enabled !== false ? ' checked' : '') + '> On</label>' +
    '<button type="button" data-ap-remove-row="' + id +
    '" class="danger" title="Hapus model">×</button>' +
    '<div class="ap-caps" style="grid-column:1 / -1;display:flex;flex-wrap:wrap;gap:6px 14px;padding:4px 0 2px;border-top:1px dashed var(--line);margin-top:4px">' +
      '<div style="width:100%;display:flex;align-items:center;gap:8px;margin-bottom:2px">' +
        '<label style="margin:0;font-size:11px;color:var(--muted);white-space:nowrap">Vendor</label>' +
        '<select data-f="vendor" style="flex:1">' + vendorOptions(m.vendor) + '</select>' +
      '</div>' +
      '<div style="width:100%;display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:2px">' +
        '<label style="margin:0;font-size:11px;color:var(--muted);white-space:nowrap">Mode output</label>' +
        '<select data-f="outputMode" style="width:auto;min-width:150px">' +
          '<option value="auto"' + (m.outputMode !== 'manual' ? ' selected' : '') + '>Auto (aman, 4k–16k)</option>' +
          '<option value="manual"' + (m.outputMode === 'manual' ? ' selected' : '') + '>Manual</option>' +
        '</select>' +
        '<label style="margin:0;font-size:11px;color:var(--muted);white-space:nowrap">Max output</label>' +
        '<input type="number" data-f="maxOutput" min="0" step="512" ' +
          'max="' + Number(m.contextSize || 1048576) + '" ' +
          'value="' + escapeAttr(m.maxOutput || 0) + '" ' +
          'placeholder="0 = otomatis" style="width:120px">' +
        '<label style="margin:0;font-size:11px;color:var(--muted);display:flex;align-items:center;gap:4px">' +
          '<input type="checkbox" data-f="reasoning"' + (m.reasoning ? ' checked' : '') + '> Reasoning / thinking</label>' +
      '</div>' +
        '<label style="margin:0;font-size:11px;color:var(--muted);white-space:nowrap">Event berakhir</label>' +
        '<input type="date" data-f="eventEndAt" style="width:150px" ' +
          'value="' + escapeAttr(m.eventEndAt ? new Date(Number(m.eventEndAt)).toISOString().slice(0, 10) : '') + '">' +
      '</div>' +
      '<div style="width:100%;display:flex;align-items:center;gap:8px;flex-wrap:wrap;margin-bottom:2px">' +
        '<label style="margin:0;font-size:11px;color:var(--muted);white-space:nowrap">Status model</label>' +
        healthSelect('healthStatus', m.healthStatus) +
        '<input type="text" data-f="healthNote" maxlength="240" ' +
          'value="' + escapeAttr(m.healthNote || '') + '" ' +
          'placeholder="Catatan status (opsional, tampil di pesan error user)" ' +
          'style="flex:1;min-width:180px">' +
      '</div>' +
      '<div style="width:100%;font-size:10.5px;color:var(--muted)">Auto memakai 80% sisa context (maks 16k; reasoning minimal 4k). Manual dibatasi maks 32k &amp; sisa context. Kemampuan model terdeteksi otomatis.</div>' +
    '</div>' +
    '</div>';
}

function appendProviderModelRow(model) {
  $('apModelRows').insertAdjacentHTML('beforeend', providerModelRowHtml(model));
  refreshApModelListMeta();
}

/// Filter visual daftar model yang sudah ditambahkan (tanpa menghapus baris).
function refreshApModelListMeta() {
  const rows = Array.from($('apModelRows').querySelectorAll('.ap-model-row'));
  const query = ($('apModelSearch').value || '').trim().toLowerCase();
  let visible = 0;
  for (const row of rows) {
    const match = !query || (row.textContent || '').toLowerCase().includes(query);
    row.classList.toggle('filtered-out', !match);
    if (match) visible++;
  }
  $('apModelCount').textContent = rows.length
    ? visible + ' / ' + rows.length + ' model'
    : 'Belum ada model';
}

function collectProviderModels() {
  const rows = Array.from(
    $('apModelRows').querySelectorAll('.ap-model-row'));
  return rows.map((row) => {
    const get = (field) => row.querySelector('[data-f="' + field + '"]');
    const checked = (field) => !!(get(field) && get(field).checked);
    return {
      name: get('name').value.trim(),
      modelId: get('modelId').value.trim(),
      limitsAuto: true,
      pricing: {
        inputPer1M: Number(get('inputPer1M').value) || 0,
        outputPer1M: Number(get('outputPer1M').value) || 0,
        inputPerReq: Number(get('inputPerReq').value) || 0,
        outputPerReq: Number(get('outputPerReq').value) || 0,
      },
      rpmEnabled: checked('rpmEnabled'),
      enabled: checked('enabled'),
      outputMode: (get('outputMode') || {}).value || 'auto',
      maxOutput: Math.min(
        Number((get('maxOutput') || {}).max) || 1048576,
        Math.max(0, Number((get('maxOutput') || {}).value) || 0)),
      reasoning: checked('reasoning'),
      // Status operasional: active / maintenance / offline.
      healthStatus: normalizeHealth((get('healthStatus') || {}).value),
      healthNote: ((get('healthNote') || {}).value || '').trim(),
      // Kemampuan terdeteksi otomatis oleh Worker — tidak dikirim dari sini.
      vendor: (get('vendor') || {}).value || 'auto',
      eventEndAt: (() => {
        const v = (get('eventEndAt') || {}).value || '';
        return v ? new Date(v + 'T23:59:59').getTime() : 0;
      })(),
    };
  }).filter((m) => m.modelId);
}

function providerFormatLabel(value) {
  const labels = {
    'auto': 'Auto',
    'openai': 'OpenAI-compatible',
    'anthropic': 'Anthropic Messages',
    'cloudflare': 'Cloudflare Workers AI (path)',
    'cloudflare-universal': 'Cloudflare REST /ai/run',
    'google': 'Google Gemini (v1beta)',
  };
  return labels[value] || 'Auto';
}

/// Cermin aturan worker: tentukan jenis API dari base URL + model ID.
function guessProviderMode(format, baseUrl, modelId) {
  if (['openai', 'anthropic', 'cloudflare', 'cloudflare-universal', 'google']
    .includes(format)) {
    return format;
  }
  const base = String(baseUrl || '').trim().replace(/\/+$/, '');
  if (/(^|\/\/)generativelanguage\.googleapis\.com\//i.test(base)) return 'google';
  const model = String(modelId || '').trim();
  const anthropicHost = /(^|\/\/)api\.anthropic\.com\//i.test(base);
  const anthropicModel = /^anthropic\//i.test(model) || /^claude/i.test(model);
  if (/\/ai\/run\/.+/i.test(base)) return 'cloudflare';
  if (/\/ai\/run$/i.test(base)) {
    return model.startsWith('@cf/') ? 'cloudflare' : 'cloudflare-universal';
  }
  if (/\/accounts\/[^/]+$/i.test(base)) return 'cloudflare-universal';
  if (/\/ai\/v1\/messages$/i.test(base) || /\/v1\/messages$/i.test(base)) {
    return 'anthropic';
  }
  if (/\/ai\/v1(\/chat\/completions)?$/i.test(base)) {
    return anthropicModel ? 'anthropic' : 'openai';
  }
  if (/\/chat\/completions$/i.test(base)) return 'openai';
  if (/\/compat(\/chat\/completions)?$/i.test(base)) return 'openai';
  if (anthropicHost) return 'anthropic';
  return 'openai';
}

/// URL akhir yang dipanggil gateway (untuk ditampilkan ke admin).
function providerEndpointUrl(format, baseUrl, modelId) {
  const raw = String(baseUrl || '').trim();
  if (!raw) return '';
  const base = raw.replace(/\/+$/, '');
  const model = String(modelId || '').trim().replace(/^\/+/, '');
  const mode = guessProviderMode(format, base, model);
  if (mode === 'google') {
    let root = base.replace(/\/models(\/[^/]*)?$/i, '');
    root = root.replace(/\/v\d[a-z0-9.]*$/i, '');
    // Mirip worker: tambah versi /v1beta.
    return `${root}/v1beta/models/${model}:generateContent`;
  }
  if (mode === 'cloudflare') {
    if (/\/ai\/run\/.+/i.test(base)) return base;
    if (/\/ai\/run$/i.test(base)) return base + '/' + model;
    if (/\/accounts\/[^/]+$/i.test(base)) return base + '/ai/run/' + model;
    return base;
  }
  if (mode === 'cloudflare-universal') {
    if (/\/ai\/run$/i.test(base)) return base;
    if (/\/ai\/v1$/i.test(base)) {
      return base.replace(/\/ai\/v1$/i, '') + '/ai/run';
    }
    if (/\/accounts\/[^/]+$/i.test(base)) return base + '/ai/run';
    return base;
  }
  if (mode === 'anthropic') {
    if (/\/messages$/i.test(base)) return base;
    if (/\/ai\/v1$/i.test(base) || /\/v\d+$/i.test(base)) {
      return base + '/messages';
    }
    return base + '/v1/messages';
  }
  if (/\/chat\/completions$/i.test(base)) return base;
  if (/\/compat$/i.test(base)) return base + '/chat/completions';
  if (/\/ai\/run$/i.test(base)) {
    return base.replace(/\/ai\/run$/i, '') + '/ai/v1/chat/completions';
  }
  if (/\/ai\/v1$/i.test(base) || /\/v\d+$/i.test(base)) {
    return base + '/chat/completions';
  }
  return base + '/v1/chat/completions';
}

function updateApiEndpointPreview() {
  const host = $('apEndpointPreview');
  if (!host) return;
  const models = collectProviderModels();
  const modelId = (models[0] && models[0].modelId) || '';
  const url = providerEndpointUrl(
    $('apFormat').value, $('apBaseUrl').value.trim(), modelId);
  host.textContent = url ||
    'Isi Base URL + model untuk melihat URL akhirnya.';
}

function providerFormValues() {
  return {
    id: editingProviderId || undefined,
    name: $('apName').value.trim(),
    baseUrl: $('apBaseUrl').value.trim(),
    apiKey: $('apApiKey').value.trim(),
    apiKeys: $('apApiKeys').value.split('\n')
      .map((line) => line.trim()).filter(Boolean),
    gatewayId: $('apGatewayId').value.trim(),
    format: $('apFormat').value,
    pool: $('apPool').value,
    models: collectProviderModels(),
    tierAccess: [
      $('apTierFree').checked ? 'free' : '',
      $('apTierPro').checked ? 'pro' : '',
      $('apTierVip').checked ? 'vip' : '',
    ].filter(Boolean),
    enabled: $('apEnabled').checked,
  };
}

function resetApiProviderForm() {
  editingProviderId = '';
  $('apiProviderFormTitle').textContent = 'Tambah provider API';
  $('saveApiProvider').textContent = 'Simpan provider';
  $('apName').value = '';
  $('apBaseUrl').value = '';
  $('apApiKey').value = '';
  $('apApiKey').placeholder = 'Bearer token provider';
  $('apApiKeys').value = '';
  $('apGatewayId').value = '';
  $('apFormat').value = 'auto';
  $('apPool').value = 'free';
  $('apTierFree').checked = true;
  $('apTierPro').checked = true;
  $('apTierVip').checked = true;
  $('apEnabled').checked = true;
  $('apModelRows').innerHTML = '';
  appendProviderModelRow({});
  updateApiEndpointPreview();
  $('apiProviderStatus').textContent = '';
  $('apiProviderStatus').className = 'status';
}

function editApiProvider(id) {
  const p = apiProviders.find((x) => String(x.id) === String(id));
  if (!p) return;
  editingProviderId = String(p.id);
  $('apiProviderFormTitle').textContent = 'Edit provider: ' + (p.name || p.id);
  $('saveApiProvider').textContent = 'Simpan perubahan';
  $('apName').value = p.name || '';
  $('apBaseUrl').value = p.baseUrl || '';
  $('apApiKey').value = '';
  $('apApiKey').placeholder = p.hasApiKey
    ? 'Tersimpan — kosongkan = tidak diubah' : 'Bearer token provider';
  $('apApiKeys').value = '';
  $('apApiKeys').placeholder = (p.keyPoolSize || 0) > 1
    ? `${p.keyPoolSize} key tersimpan — kosongkan = tidak diubah`
    : 'Satu key per baris — dipakai otomatis saat 429/5xx/timeout';
  $('apGatewayId').value = p.gatewayId || '';
  $('apFormat').value = p.format || 'auto';
  $('apPool').value = p.pool || 'free';
  const tiers = p.tierAccess || ['free', 'pro', 'vip'];
  $('apTierFree').checked = tiers.includes('free');
  $('apTierPro').checked = tiers.includes('pro');
  $('apTierVip').checked = tiers.includes('vip');
  $('apEnabled').checked = p.enabled !== false;
  const models = providerModelsOf(p);
  $('apModelRows').innerHTML = '';
  if (models.length) {
    models.forEach((m) => appendProviderModelRow(m));
  } else {
    appendProviderModelRow({});
  }
  updateApiEndpointPreview();
  $('apiProviderStatus').textContent = '';
  $('apiProviderStatus').className = 'status';
  $('view-providers').scrollIntoView({ behavior: 'smooth', block: 'start' });
}

function renderApiProviders() {
  const host = $('apiProviderList');
  if (!host) return;
  const countEl = $('apiProviderCount');
  if (countEl) countEl.textContent = apiProviders.length + ' provider';
  if (!apiProviders.length) {
    host.innerHTML = '<div class="hint">Belum ada provider API. Isi base URL + ' +
      'API key di form atas (mis. Cloudflare Workers AI), tambahkan model, ' +
      'lalu tekan <b>Simpan provider</b>.</div>';
    return;
  }
  const query = (($('apiProviderSearch') || {}).value || '').trim().toLowerCase();
  const visible = query
    ? apiProviders.filter((p) => {
        const haystack = [
          p.name, p.id, p.baseUrl, p.format, p.pool,
          ...providerModelsOf(p).map((m) => m.name + ' ' + m.modelId),
        ].join(' ').toLowerCase();
        return haystack.includes(query);
      })
    : apiProviders;
  if (countEl) {
    countEl.textContent = visible.length + ' / ' + apiProviders.length +
      ' provider';
  }
  host.innerHTML = visible.length ? visible.map((p) => {
    const enabled = p.enabled !== false;
    const tiers = (p.tierAccess || []).join(', ') || '-';
    const keyTag = p.hasApiKey
      ? '<span class="tag on">API key ✓</span>'
      : '<span class="tag off">API key kosong</span>';
    const models = providerModelsOf(p);
    const modelRows = models.map((m, index) => {
      const on = m.enabled !== false;
      const price = pricingLabel({ pricing: m.pricing || {} });
      const health = healthMeta(m.healthStatus, m.healthNote);
      return '<div class="ap-model-line">' +
        '<div><b>' + escapeHtml(m.name || m.modelId) + '</b> ' +
        healthBadge(m) +
        '<span class="tag ' + (on ? 'on' : 'off') + '">' +
        (on ? 'tampil' : 'disembunyikan') + '</span>' +
        '<span class="tag ' + (m.rpmEnabled !== false ? 'on' : 'info') + '">' +
        (m.rpmEnabled !== false ? 'RPM' : 'bebas RPM') + '</span>' +
        '<span class="tag info">' + escapeHtml(vendorLabel(m.vendor)) + '</span>' +
        '<div class="meta mono">' + escapeHtml(m.modelId || '-') + '</div>' +
        '<div class="meta">tier ' + escapeHtml(tiers) +
        (health.note ? ' · ' + escapeHtml(health.note) : '') + '</div>' +
        capabilityChips(m) +
        '<div class="price">' + escapeHtml(price) + '</div></div>' +
        '<div class="actions">' +
        '<select class="health-select st-' + health.status + '"' +
        ' data-ap-health="' + escapeAttr(p.id + '|' + index) + '"' +
        ' title="Status model">' +
        [['active', 'Active'], ['maintenance', 'Maintenance'],
          ['offline', 'Offline']].map(([id, text]) =>
          '<option value="' + id + '"' +
          (health.status === id ? ' selected' : '') + '>' + text +
          '</option>').join('') + '</select>' +
        '<button data-ap-toggle="' + escapeAttr(p.id + '|' + index) + '">' +
        (on ? 'Matikan' : 'Aktifkan') + '</button>' +
        '</div></div>';
    }).join('');
    return '<div class="ap-model-card ap-provider-card">' +
      '<div class="srv-head"><b>' + escapeHtml(p.name || p.id) + '</b> ' +
      '<span class="tag ' + (enabled ? 'on' : 'off') + '">' +
      (enabled ? 'provider aktif' : 'provider nonaktif') + '</span> ' +
      keyTag + '</div>' +
      '<div class="meta mono" style="color:var(--muted);font-size:11.5px">' +
      escapeHtml(p.baseUrl || '-') + '</div>' +
      '<div class="meta mono" style="color:#9ecbff;font-size:11.5px">→ ' +
      escapeHtml(providerEndpointUrl(p.format || 'auto', p.baseUrl || '',
        (models[0] && models[0].modelId) || '')) + '</div>' +
      '<div class="meta" style="color:var(--muted);font-size:11.5px">' +
      escapeHtml(providerFormatLabel(p.format || 'auto')) +
      (p.gatewayId ? ' · gateway ' + escapeHtml(p.gatewayId) : '') +
      ' · ' + models.length + ' model</div>' +
      (modelRows || '<div class="empty">Belum ada model.</div>') +
      '<div class="srv-actions">' +
      '<button data-ap-edit="' + escapeAttr(p.id) + '">Edit provider</button>' +
      '<button data-ap-delete="' + escapeAttr(p.id) + '" class="danger">Hapus</button>' +
      '</div></div>';
  }).join('') : '<div class="hint">Tidak ada provider yang cocok dengan "' +
    escapeHtml(query) + '".</div>';
}

// Simpan perubahan cepat (mis. on/off satu model) dengan API key lama yang
// tetap tersimpan di server (apiKey kosong = tidak diubah).
async function saveProvider(payload) {
  await api('POST', '/api/admin/api-providers', payload);
  await loadApiProviders();
  await loadGatewayData(true).catch(() => {});
}

const TEL_METRICS = {};

function telAnimate(el, key, to, fmt) {
  if (!el) return;
  const from = Number(TEL_METRICS[key] || 0);
  TEL_METRICS[key] = to;
  const start = performance.now();
  const step = (t) => {
    const p = Math.min(1, (t - start) / 400);
    const eased = 1 - Math.pow(1 - p, 3);
    el.textContent = fmt(from + (to - from) * eased);
    if (p < 1) requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}

function telCompact(n) {
  n = Number(n) || 0;
  if (n >= 1000000) return (n / 1000000).toFixed(1) + 'jt';
  if (n >= 1000) return (n / 1000).toFixed(1) + 'rb';
  return String(Math.round(n));
}

function telKpiHtml(items) {
  return items.map(([label, value, sub, key, fmt]) =>
    '<div class="tel-card"><div class="tel-label">' + escapeHtml(label) + '</div>' +
    '<div class="tel-value" data-kpi="' + key + '">' + escapeHtml(value) + '</div>' +
    '<div class="tel-sub">' + escapeHtml(sub) + '</div></div>').join('');
}

function telRenderBars(buckets) {
  const rows = Array.isArray(buckets) ? buckets : [];
  const total = rows.map((b) => Number(b.success || 0) + Number(b.failed || 0) +
    Number(b.rejected || 0) + Number(b.cancelled || 0));
  const max = Math.max(1, ...total);
  $('telBars').innerHTML = rows.map((b, i) => {
    const seg = [
      ['success', '#10B981'], ['failed', '#EF4444'],
      ['rejected', '#F59E0B'], ['cancelled', '#64748B'],
    ].map(([k, c]) => {
      const v = Number(b[k] || 0);
      return v ? '<span style="height:' + (v / max * 100).toFixed(2) +
        '%;background:' + c + '"></span>' : '';
    }).join('');
    return '<div class="tel-bar" title="' + escapeHtml(String(b.at || '')) +
      ' · ' + total[i] + ' request">' + seg + '</div>';
  }).join('');
  const sum = (k) => rows.reduce((n, b) => n + Number(b[k] || 0), 0);
  $('telBuckets').innerHTML = [
    ['Ditolak autentikasi', sum('rejected'), '#F59E0B'],
    ['4xx lain / 429 dibatasi', sum('cancelled'), '#64748B'],
    ['5xx server / gagal', sum('failed'), '#EF4444'],
    ['Berhasil', sum('success'), '#10B981'],
  ].map(([label, v, c]) => '<span><i style="display:inline-block;width:8px;' +
    'height:8px;border-radius:2px;background:' + c + ';margin-right:5px"></i>' +
    escapeHtml(label) + ': <b>' + v + '</b></span>').join('');
}

function telRenderFeed(feed) {
  $('telFeed').innerHTML = (Array.isArray(feed) ? feed : []).slice(0, 20).map((e) => {
    const d = new Date(e.at);
    const time = d.toLocaleTimeString('id-ID', { hour12: false });
    const status = Number(e.status) || 0;
    const color = status >= 500 ? '#EF4444' : status === 429 || status === 499
      ? '#F59E0B' : status >= 400 ? '#F59E0B' : '#10B981';
    const src = e.source === 'BOT' ? 'bot' : 'web';
    return '<div class="tel-row"><time>' + escapeHtml(time) + '</time>' +
      '<span class="tel-src ' + src + '">' + src.toUpperCase() + '</span>' +
      '<span class="tel-model" title="' + escapeHtml(e.model || '') + '">' +
      escapeHtml(e.model || '—') + '</span>' +
      '<span class="tel-status-code" style="color:' + color + '">' +
      status + '</span></div>';
  }).join('') || '<div class="hint">Belum ada request.</div>';
}

function startTelemetryPolling() {
  if (window.__telTimer) return;
  window.__telTimer = setInterval(() => {
    if (typeof currentView !== 'undefined' && currentView === 'health') {
      loadHealthMetrics();
    }
  }, 5000);
}

async function loadHealthMetrics() {
  startTelemetryPolling();
  const fmt = (n) => Number(n || 0).toLocaleString('id-ID');
  const rupiah = (n) => new Intl.NumberFormat('id-ID', {
    style: 'currency', currency: 'IDR', maximumFractionDigits: 0,
  }).format(Number(n) || 0);
  let data = null;
  let tel = null;
  try {
    [tel, data] = await Promise.all([
      api('GET', '/api/admin/telemetry').catch(() => null),
      api('GET', '/api/admin/metrics'),
    ]);
  } catch (error) {
    if (isMissingEndpoint(error)) tel = null;
    else {
      setStatus($('healthStatus'), String((error && error.message) || error), false);
      return;
    }
  }
  data = data || {};

  $('healthIncome').textContent = rupiah(data.income);
  $('healthIncomeSub').textContent = fmt(data.approvedOrders) +
    ' order disetujui · ' + fmt(data.pendingOrders) + ' menunggu verifikasi';
  $('healthCost').textContent = fmt(data.credits) + ' kredit';

  if (!tel) {
    $('telConnection').textContent = 'MENYAMBUNG ULANG...';
    $('telConnection').parentElement.classList.add('warn');
    $('telViewers').textContent = '● 0 sedang menonton';
    $('telKpis').innerHTML = Array(8).fill(0).map(() =>
      '<div class="tel-card tel-skeleton"><div class="tel-label">&nbsp;</div>' +
      '<div class="tel-value">&nbsp;</div><div class="tel-sub">&nbsp;</div></div>').join('');
    $('telBars').innerHTML = '<div class="hint">Menunggu worker versi terbaru.</div>';
    $('telFeed').innerHTML = '<div class="hint">Belum ada data.</div>';
  } else {
    $('telConnection').textContent = tel.status === 'live' ? 'LIVE' : 'MENYAMBUNG ULANG...';
    $('telConnection').parentElement.classList.toggle('warn', tel.status !== 'live');
    $('telViewers').textContent = '● ' + fmt(tel.viewers) + ' sedang menonton';
    $('telUpdated').textContent = 'Diperbarui ' +
      new Date(tel.updatedAt).toLocaleTimeString('id-ID', { hour12: false }) + ' WIB';

    const items = [
      ['Total requests', fmt(tel.total), 'BOT ' + fmt(tel.botRequests) +
        ' · WEB ' + fmt(tel.webRequests), 'total', Number(tel.total) || 0, fmt],
      ['Total tokens', telCompact(tel.totalTokens), 'semua waktu',
        'tokens', Number(tel.totalTokens) || 0, telCompact],
      ['Active users / bots', fmt(tel.accounts), fmt(tel.uniqueVisitors) + ' unik',
        'accounts', Number(tel.accounts) || 0, fmt],
      ['Auth success rate', (Number(tel.authSuccessRate) || 0).toFixed(1) + '%',
        fmt(tel.total) + ' request', 'auth', Number(tel.authSuccessRate) || 0,
        (v) => v.toFixed(1) + '%'],
      ['Traffic / 60s', fmt(tel.traffic60), 'trafik saat ini', 'traffic',
        Number(tel.traffic60) || 0, fmt],
      ['System latency 5m', ((Number(tel.latencyAvgMs) || 0) / 1000).toFixed(2) + 's',
        'p95 ' + ((Number(tel.latencyP95Ms) || 0) / 1000).toFixed(2) + 's',
        'latency', Number(tel.latencyAvgMs) || 0,
        (v) => (v / 1000).toFixed(2) + 's'],
      ['Unique visitors', fmt(tel.uniqueVisitors),
        fmt(tel.viewers) + ' sedang menonton', 'visitors',
        Number(tel.uniqueVisitors) || 0, fmt],
      ['Active AI models 5m', fmt(tel.modelsActive), 'model melayani request',
        'models', Number(tel.modelsActive) || 0, fmt],
    ];
    $('telKpis').innerHTML = telKpiHtml(items);
    items.forEach(([label, value, sub, key, numeric, formatter]) => {
      telAnimate($('telKpis').querySelector('[data-kpi="' + key + '"]'),
        key, numeric, (v) => formatter(v));
    });
    telRenderBars(tel.buckets);
    telRenderFeed(tel.feed);
  }

  $('healthModels').querySelector('tbody').innerHTML =
    (data.topModels || []).map((m) =>
      '<tr><td>' + escapeHtml(m.name || m.modelId) + '</td>' +
      '<td>' + fmt(m.requests) + '</td>' +
      '<td>' + fmt(m.promptTokens) + '</td>' +
      '<td>' + fmt(m.completionTokens) + '</td></tr>').join('') ||
    '<tr><td colspan="4">Belum ada pemakaian model.</td></tr>';
  $('healthProviders').querySelector('tbody').innerHTML =
    (data.providers || []).map((p) =>
      '<tr><td>' + escapeHtml(p.name || p.id) + '</td>' +
      '<td>' + escapeHtml(p.pool || 'free') + '</td>' +
      '<td>' + (p.enabled ? 'Aktif' : 'Nonaktif') + '</td>' +
      '<td>' + Number(p.keyPoolSize || 0) + '</td></tr>').join('') ||
    '<tr><td colspan="4">Belum ada provider.</td></tr>';
  setStatus($('healthStatus'),
    'Diperbarui ' + (data.today || new Date().toISOString().slice(0, 10)) +
    ' · ' + fmt(data.requests) + ' request hari ini', true);
}

async function loadApiProviders() {
  try {
    const data = await api('GET', '/api/admin/api-providers');
    apiProviders = data.providers || [];
    renderApiProviders();
  } catch (e) {
    setStatus($('apiProviderStatus'), String(e.message || e), false);
  }
}

$('addApiModel').addEventListener('click', () => appendProviderModelRow({}));
$('apModelSearch').addEventListener('input', refreshApModelListMeta);

// Ambil otomatis SEMUA model yang tersedia dari provider (base URL + key).
$('discoverProviderModels').addEventListener('click', async () => {
  const status = $('discoverModelsStatus');
  const baseUrl = $('apBaseUrl').value.trim();
  const apiKey = $('apApiKey').value.trim();
  if (!/^https?:\/\//i.test(baseUrl) || !apiKey) {
    setStatus(status,
      'Isi Base URL (http/https) dan API key dulu untuk mengambil daftar model.',
      false);
    return;
  }
  setStatus(status, 'Mengambil daftar model dari provider…', true);
  try {
    const data = await api('POST', '/api/admin/api-providers/discover-models', {
      baseUrl,
      apiKey,
      format: $('apFormat').value,
      gatewayId: $('apGatewayId').value.trim(),
    });
    const models = data.models || [];
    if (!models.length) {
      setStatus(status, 'Provider tidak mengembalikan daftar model.', false);
      return;
    }
    $('apModelRows').innerHTML = '';
    for (const id of models) {
      appendProviderModelRow({ name: id, modelId: id });
    }
    refreshApModelListMeta();
    updateApiEndpointPreview();
    setStatus(status, 'Berhasil mengambil ' + models.length + ' model. '
      + 'Harga & RPM bisa disesuaikan per baris.', true);
  } catch (error) {
    if (isMissingEndpoint(error)) {
      setStatus(status,
        'Auto-discover belum tersedia di worker aktif. Deploy worker '
        + 'versi terbaru, atau tambahkan model manual lewat "+ Tambah model".',
        false);
      return;
    }
    setStatus(status, String(error.message || error), false);
  }
});

// URL akhir yang dipanggil mengikuti base URL + tipe API + model pertama.
$('apBaseUrl').addEventListener('input', updateApiEndpointPreview);
$('apFormat').addEventListener('change', updateApiEndpointPreview);
$('apModelRows').addEventListener('input', updateApiEndpointPreview);
$('apModelRows').addEventListener('change', updateApiEndpointPreview);




$('apModelRows').addEventListener('click', (ev) => {
  const rowId = ev.target.getAttribute('data-ap-remove-row');
  if (!rowId) return;
  const row = $('apModelRows').querySelector('[data-row="' + rowId + '"]');
  if (row) row.remove();
  if (!$('apModelRows').querySelector('.ap-model-row')) {
    appendProviderModelRow({});
  }
  refreshApModelListMeta();
});

$('saveApiProvider').addEventListener('click', async () => {
  const values = providerFormValues();
  if (!values.baseUrl || !/^https?:\/\//i.test(values.baseUrl)) {
    setStatus($('apiProviderStatus'),
      'Base URL wajib diisi dan diawali http:// atau https://.', false);
    return;
  }
  if (!values.models.length) {
    setStatus($('apiProviderStatus'),
      'Tambahkan minimal satu model (isi kolom Model / endpoint ID).', false);
    return;
  }
  if (!values.tierAccess.length) {
    setStatus($('apiProviderStatus'),
      'Pilih minimal satu tier yang boleh akses.', false);
    return;
  }
  try {
    const data = await api('POST', '/api/admin/api-providers', values);
    const savedName = (data.provider && data.provider.name) || values.name;
    await loadApiProviders();
    resetApiProviderForm();
    setStatus($('apiProviderStatus'),
      'Provider disimpan: ' + savedName + '. ' + values.models.length +
      ' model kini muncul di Model List aplikasi.', true);
    await loadGatewayData(true).catch(() => {});
  } catch (e) {
    setStatus($('apiProviderStatus'), String(e.message || e), false);
  }
});

$('testApiProvider').addEventListener('click', async () => {
  const values = providerFormValues();
  if (!values.models.length) {
    setStatus($('apiProviderStatus'),
      'Isi minimal satu model sebelum mengetes koneksi.', false);
    return;
  }
  setStatus($('apiProviderStatus'), 'Menguji koneksi ke provider…', null);
  try {
    const data = await api('POST', '/api/admin/api-providers/test', values);
    const where = data.target
      ? ' → ' + data.target + (data.mode ? ' (' + data.mode + ')' : '')
      : '';
    if (data.ok) {
      setStatus($('apiProviderStatus'),
        'Koneksi OK (HTTP ' + data.status + ')' + where + '. ' +
        (data.preview ? data.preview.slice(0, 120) : ''), true);
    } else {
      setStatus($('apiProviderStatus'),
        'Provider membalas HTTP ' + data.status + where + '. ' +
        (data.preview ? data.preview.slice(0, 160) : ''), false);
    }
  } catch (e) {
    setStatus($('apiProviderStatus'), String(e.message || e), false);
  }
});

$('resetApiProviderForm').addEventListener('click', resetApiProviderForm);
$('refreshApiProviders').addEventListener('click', loadApiProviders);
$('apiProviderSearch').addEventListener('input', renderApiProviders);

// Ubah status satu model provider (Active / Maintenance / Offline).
$('apiProviderList').addEventListener('change', async (ev) => {
  const sel = ev.target.closest('select[data-ap-health]');
  if (!sel) return;
  const [providerId, indexRaw] = sel.getAttribute('data-ap-health').split('|');
  const p = apiProviders.find((x) => String(x.id) === String(providerId));
  if (!p) return;
  const status = normalizeHealth(sel.value);
  const models = providerModelsOf(p).map((m, index) => ({
    ...m,
    healthStatus: index === Number(indexRaw)
      ? status : normalizeHealth(m.healthStatus),
  }));
  try {
    await saveProvider({
      id: p.id,
      name: p.name,
      baseUrl: p.baseUrl,
      apiKey: '',
      gatewayId: p.gatewayId || '',
      format: p.format,
      tierAccess: p.tierAccess,
      enabled: p.enabled !== false,
      models,
    });
    setStatus($('apiProviderStatus'),
      'Status model → ' + healthMeta(status).label + '.', true);
  } catch (e) {
    setStatus($('apiProviderStatus'), String(e.message || e), false);
  }
});

$('apiProviderList').addEventListener('click', async (ev) => {
  const editId = ev.target.getAttribute('data-ap-edit');
  if (editId) {
    editApiProvider(editId);
    return;
  }
  const toggle = ev.target.getAttribute('data-ap-toggle');
  if (toggle) {
    const [providerId, indexRaw] = toggle.split('|');
    const p = apiProviders.find((x) => String(x.id) === String(providerId));
    if (!p) return;
    const models = providerModelsOf(p).map((m, index) => ({
      ...m,
      enabled: index === Number(indexRaw) ? m.enabled === false : m.enabled !== false,
    }));
    try {
      await saveProvider({
        id: p.id,
        name: p.name,
        baseUrl: p.baseUrl,
        apiKey: '',
        gatewayId: p.gatewayId || '',
        format: p.format,
        tierAccess: p.tierAccess,
        enabled: p.enabled !== false,
        models,
      });
      setStatus($('apiProviderStatus'),
        'Status model diperbarui.', true);
    } catch (e) {
      setStatus($('apiProviderStatus'), String(e.message || e), false);
    }
    return;
  }
  const delId = ev.target.getAttribute('data-ap-delete');
  if (!delId) return;
  if (!confirm('Hapus provider ini? Semua modelnya akan hilang dari aplikasi.')) return;
  try {
    await api('DELETE', '/api/admin/api-providers/' + encodeURIComponent(delId));
    if (editingProviderId === delId) resetApiProviderForm();
    await loadApiProviders();
    setStatus($('apiProviderStatus'), 'Provider dihapus.', true);
  } catch (e) {
    setStatus($('apiProviderStatus'), String(e.message || e), false);
  }
});

async function loadApiKeyLogs() {
  try {
    const data = await api('GET', '/api/admin/api-key-logs');
    const all = (data.logs || []).filter((l) => !isHiddenLog(l));
    const q = ($('apiKeyLogSearch').value || '').trim().toLowerCase();
    const logs = q
      ? all.filter((l) => [l.accountId, l.accountName, l.action, l.keyPrefix]
          .map((v) => String(v || '').toLowerCase())
          .some((v) => v.includes(q)))
      : all;
    if (!logs.length) {
      $('apiKeyLogRows').innerHTML =
        '<tr><td colspan="5" style="color:var(--muted)">' +
        (all.length ? 'Tidak ada log yang cocok.' : 'Belum ada log.') +
        '</td></tr>';
      return;
    }
    // Semua baris dirender; tinggi tabel dibatasi CSS (10 baris) + scroll.
    $('apiKeyLogRows').innerHTML = logs.slice(0, 500).map((l) => {
      const d = new Date(l.timestamp);
      const ts = d.toLocaleDateString('id-ID') + ' ' +
        d.toLocaleTimeString('id-ID', { hour12: false });
      return '<tr>' +
        '<td>' + escapeHtml(ts) + '</td>' +
        '<td>' + escapeHtml(l.accountName || l.accountId || '') + '</td>' +
        '<td>' + escapeHtml(l.action || '') +
          (l.keyName ? ' <span class="tag">' +
            escapeHtml(l.keyName) + '</span>' : '') + '</td>' +
        '<td><code>' + escapeHtml(l.keyPrefix || '') + '</code></td>' +
        '<td class="actions">' +
        '<button class="danger" data-log-del="' + escapeAttr(l.id || '') +
        '"' + (l.id ? '' : ' disabled') + '>Hapus</button></td>' +
      '</tr>';
    }).join('');
    setStatus($('apiKeyLogStatus'), logs.length + ' log' +
      (q ? ' (difilter "' + escapeHtml(q) + '")' : ''), null);
  } catch (e) {
    setStatus($('apiKeyLogStatus'), String(e.message || e), false);
  }
}

$('refreshApiKeyLogs').addEventListener('click', loadApiKeyLogs);
$('apiKeyLogSearch').addEventListener('input', () => loadApiKeyLogs());

// Hapus satu baris log API key.
document.addEventListener('click', async (ev) => {
  const btn = ev.target.closest('[data-log-del]');
  if (!btn) return;
  const id = btn.getAttribute('data-log-del');
  if (!id) return;
  ev.preventDefault();
  try {
    await api('DELETE', '/api/admin/api-key-logs', { id });
    setStatus($('apiKeyLogStatus'), 'Log dihapus.', true);
    await loadApiKeyLogs();
  } catch (e) {
    setStatus($('apiKeyLogStatus'), String(e.message || e), false);
  }
});

// Hapus semua log API key.
$('clearApiKeyLogs').addEventListener('click', async () => {
  if (!confirm('Hapus semua log API key?')) return;
  try {
    await api('DELETE', '/api/admin/api-key-logs', { all: true });
    setStatus($('apiKeyLogStatus'), 'Semua log dihapus.', true);
    await loadApiKeyLogs();
  } catch (e) {
    setStatus($('apiKeyLogStatus'), String(e.message || e), false);
  }
});

// ── Usage Logs (token & kredit) ──────────────────────────────────────────

async function loadUsageLogs() {
  try {
    const data = await api('GET', '/api/admin/usage-logs');
    const all = (data.logs || []).filter((l) => !isHiddenLog(l));
    const q = ($('usageLogSearch').value || '').trim().toLowerCase();
    const logs = q
      ? all.filter((l) => [l.accountName, l.accountId, l.modelName, l.modelId,
          l.source]
          .map((v) => String(v || '').toLowerCase())
          .some((v) => v.includes(q)))
      : all;
    if (!logs.length) {
      $('usageLogRows').innerHTML =
        '<tr><td colspan="7" style="color:var(--muted)">' +
        (all.length ? 'Tidak ada pemakaian yang cocok.' : 'Belum ada pemakaian.') +
        '</td></tr>';
      return;
    }
    // Semua baris dirender; tinggi tabel dibatasi CSS (10 baris) + scroll.
    $('usageLogRows').innerHTML = logs.slice(0, 500).map((l) => {
      const d = new Date(l.timestamp);
      const ts = d.toLocaleDateString('id-ID') + ' ' +
        d.toLocaleTimeString('id-ID', { hour12: false });
      // Tampilkan SATU jenis pemakaian sesuai mode: token ATAU kredit.
      const isCredit = l.mode === 'credit';
      const usage = isCredit
        ? fmtCredit(l.credits || 0)
        : fmtInt(l.tokens || 0) + ' token';
      const failed = l.ok === false;
      const partial = l.partial === true && !failed;
      const statusLabel = failed ? 'Gagal' : (partial ? 'Parsial' : 'Sukses');
      const statusClass = failed ? 'banned' : (partial ? 'info' : 'active');
      const detail = [
        l.status ? 'status ' + l.status : '',
        l.error || '',
        l.finishReason ? 'finish_reason: ' + l.finishReason : '',
        l.sentMaxTokens ? 'sent_max_tokens: ' + l.sentMaxTokens : '',
      ].filter(Boolean).join(' · ');
      return '<tr>' +
        '<td>' + escapeHtml(ts) + '</td>' +
        '<td>' + escapeHtml(l.accountName || l.accountId || '') + '</td>' +
        '<td><code>' + escapeHtml(l.modelName || l.modelId || '') + '</code></td>' +
        '<td class="mono">' + usage + '</td>' +
        '<td><span class="pill ' + (isCredit ? 'info' : 'active') +
          '">' + escapeHtml(l.mode || 'token') + '</span></td>' +
        '<td>' + sourceBadge(l.source) + '</td>' +
        '<td><span class="pill ' + statusClass + '" title="' +
          escapeAttr(detail) + '">' + statusLabel + '</span>' +
          (detail ? '<div class="hint" style="margin:0;font-size:11px">' +
            escapeHtml(detail) + '</div>' : '') + '</td>' +
      '</tr>';
    }).join('');
    setStatus($('usageLogStatus'), logs.length + ' pemakaian' +
      (q ? ' (difilter "' + escapeHtml(q) + '")' : ''), null);
  } catch (e) {
    setStatus($('usageLogStatus'), String(e.message || e), false);
  }
}

$('refreshUsageLogs').addEventListener('click', loadUsageLogs);

// ── API keys per akun + status/pemakaian per user ────────────────────────

// Badge sumber request: API (API key), WEB (aplikasi web), BOT (Discord).
function sourceBadge(value) {
  const src = String(value || '').toUpperCase();
  if (src === 'API') return '<span class="pill info">API</span>';
  if (src === 'BOT') return '<span class="pill warn">BOT</span>';
  if (src === 'WEB') return '<span class="pill active">WEB</span>';
  return '<span class="pill">—</span>';
}

function keyStatusBadge(k) {
  if (k.status === 'pending') {
    return '<span class="pill warn">Menunggu hapus</span>';
  }
  if (k.status === 'expired') return '<span class="pill off">Kedaluwarsa</span>';
  return '<span class="pill active">Aktif</span>';
}

function fmtDateMs(ms) {
  if (!ms) return '—';
  return new Date(Number(ms)).toLocaleDateString('id-ID');
}

// Semua API key gateway, dikelompokkan per akun. Bisa dicari (nama akun,
// nama key, prefix, status) dan dicabut langsung dari dashboard.
async function loadApiKeys() {
  try {
    const data = await api('GET', '/api/admin/api-keys');
    const all = data.keys || [];
    const q = ($('apiKeyListSearch').value || '').trim().toLowerCase();
    const rows = q
      ? all.filter((k) => [k.accountName, k.accountId, k.name, k.prefix,
          k.status, k.tier, (k.allowedModels || []).join(' ')]
          .map((v) => String(v || '').toLowerCase())
          .some((v) => v.includes(q)))
      : all;
    if (!rows.length) {
      $('apiKeyListRows').innerHTML =
        '<tr><td colspan="8" style="color:var(--muted)">' +
        (all.length ? 'Tidak ada key yang cocok.' : 'Belum ada API key.') +
        '</td></tr>';
    } else {
      $('apiKeyListRows').innerHTML = rows.slice(0, 500).map((k) =>
        '<tr>' +
        '<td>' + escapeHtml(k.accountName || k.accountId || '') +
          (k.tier ? ' <span class="tag">' + escapeHtml(k.tier) + '</span>' : '') +
          '</td>' +
        '<td>' + escapeHtml(k.name || 'API key') + '</td>' +
        '<td><code>' + escapeHtml(k.prefix || '') + '</code></td>' +
        '<td>' + keyStatusBadge(k) + '</td>' +
        '<td>' + escapeHtml(k.expiresAt ? fmtDateMs(k.expiresAt) : 'Never') +
          '</td>' +
        '<td>' + escapeHtml(k.allowedModels && k.allowedModels.length
          ? k.allowedModels.length + ' model' : 'Semua model') + '</td>' +
        '<td>' + escapeHtml(fmtDateMs(k.createdAt)) + '</td>' +
        '<td class="actions"><button class="danger" data-key-del="' +
          escapeAttr(k.id || '') + '"' + (k.id ? '' : ' disabled') +
          '>Cabut</button></td>' +
        '</tr>').join('');
    }
    setStatus($('apiKeyListStatus'), rows.length + ' key' +
      (q ? ' (difilter "' + escapeHtml(q) + '")' : ''), null);
  } catch (e) {
    setStatus($('apiKeyListStatus'), String(e.message || e), false);
  }
}

// Status akun + total pemakaian, dipisah sumbernya API / WEB / BOT.
async function loadAccountUsage() {
  try {
    const data = await api('GET', '/api/admin/account-usage');
    const all = data.rows || [];
    const q = ($('accountUsageSearch').value || '').trim().toLowerCase();
    const rows = q
      ? all.filter((r) => [r.name, r.accountId, r.status, r.tier]
          .map((v) => String(v || '').toLowerCase())
          .some((v) => v.includes(q)))
      : all;
    if (!rows.length) {
      $('accountUsageRows').innerHTML =
        '<tr><td colspan="9" style="color:var(--muted)">' +
        (all.length ? 'Tidak ada akun yang cocok.' : 'Belum ada pemakaian akun.') +
        '</td></tr>';
    } else {
      $('accountUsageRows').innerHTML = rows.slice(0, 500).map((r) => {
        const src = r.sources || {};
        return '<tr>' +
          '<td>' + escapeHtml(r.name || r.accountId || '') +
            (r.tier ? ' <span class="tag">' + escapeHtml(r.tier) + '</span>' : '') +
            '</td>' +
          '<td><span class="pill ' +
            (r.status === 'banned' ? 'banned' : 'active') + '">' +
            escapeHtml(r.status || 'active') + '</span></td>' +
          '<td class="mono">' + fmtInt(r.requests || 0) + '</td>' +
          '<td>' + sourceBadge('API') + ' ' + fmtInt(src.API || 0) + '</td>' +
          '<td>' + sourceBadge('WEB') + ' ' + fmtInt(src.WEB || 0) + '</td>' +
          '<td>' + sourceBadge('BOT') + ' ' + fmtInt(src.BOT || 0) + '</td>' +
          '<td class="mono">' + fmtInt(r.promptTokens || 0) + ' / ' +
            fmtInt(r.completionTokens || 0) + '</td>' +
          '<td class="mono">' + fmtCredit(r.credits || 0) + '</td>' +
          '<td>' + escapeHtml(r.lastUsedAt
            ? new Date(r.lastUsedAt).toLocaleString('id-ID') : '—') + '</td>' +
          '</tr>';
      }).join('');
    }
    setStatus($('accountUsageStatus'), rows.length + ' akun', null);
  } catch (e) {
    setStatus($('accountUsageStatus'), String(e.message || e), false);
  }
}

$('refreshApiKeys').addEventListener('click', loadApiKeys);
$('apiKeyListSearch').addEventListener('input', () => loadApiKeys());
$('refreshAccountUsage').addEventListener('click', loadAccountUsage);
$('accountUsageSearch').addEventListener('input', () => loadAccountUsage());

// Cabut satu API key (langsung dihapus dari gateway).
document.addEventListener('click', async (ev) => {
  const btn = ev.target.closest('[data-key-del]');
  if (!btn) return;
  const id = btn.getAttribute('data-key-del');
  if (!id) return;
  if (!confirm('Cabut API key ini sekarang? Key langsung tidak berlaku.')) {
    return;
  }
  try {
    await api('DELETE', '/api/admin/api-keys', { id });
    setStatus($('apiKeyListStatus'), 'Key dicabut.', true);
    await loadApiKeys();
    await loadApiKeyLogs();
  } catch (e) {
    setStatus($('apiKeyListStatus'), String(e.message || e), false);
  }
});

// ── Perangkat & IP ───────────────────────────────────────────────────────

function devicePlatformText(l) {
  const parts = [];
  if (l.platform) parts.push(l.platform);
  else if (l.osName) parts.push(l.osName + (l.osVersion ? ' ' + l.osVersion : ''));
  if (l.deviceModel) parts.push(l.deviceModel);
  return parts.join(' · ');
}

function deviceBrowserText(l) {
  const parts = [];
  if (l.browser) parts.push(l.browser);
  if (l.screen) parts.push('Layar ' + l.screen);
  return parts.join(' · ');
}

function deviceHardwareText(l) {
  const parts = [];
  if (l.cpuModel) parts.push('CPU: ' + l.cpuModel);
  if (l.gpuModel) parts.push('GPU: ' + l.gpuModel);
  if (l.ramGB) parts.push('RAM ' + l.ramGB + ' GB');
  if (l.availableRamGB) parts.push('Available ' + l.availableRamGB + ' GB');
  if (l.architecture) parts.push(l.architecture);
  if (l.appVersion) parts.push('v' + l.appVersion);
  return parts.join(' · ');
}

async function loadDeviceLogs() {
  try {
    const data = await api('GET', '/api/admin/device-logs');
    const all = (data.logs || []).filter((l) => !isHiddenLog(l));
    const q = ($('deviceLogSearch').value || '').trim().toLowerCase();
    const logs = q
      ? all.filter((l) => [
          l.user, l.userId, l.accountId, l.ip, l.platform, l.osName,
          l.osVersion, l.browser, l.deviceModel, l.cpuModel, l.gpuModel, l.app,
        ].map((v) => String(v || '').toLowerCase())
          .some((v) => v.includes(q)))
      : all;
    if (!logs.length) {
      $('deviceLogRows').innerHTML =
        '<tr><td colspan="7" style="color:var(--muted)">' +
        (all.length ? 'Tidak ada perangkat yang cocok.' : 'Belum ada perangkat.') +
        '</td></tr>';
      setStatus($('deviceLogStatus'),
        all.length ? '0 dari ' + all.length + ' perangkat' : '', null);
      return;
    }
    // Semua baris dirender; tinggi tabel dibatasi CSS (10 baris) + scroll.
    $('deviceLogRows').innerHTML = logs.slice(0, 500).map((l) => {
      const d = new Date(Number(l.lastSeen) || 0);
      const ts = d.toLocaleDateString('id-ID') + ' ' +
        d.toLocaleTimeString('id-ID', { hour12: false });
      const app = String(l.app || 'web').toLowerCase();
      const appLabel = app === 'desktop' ? 'Desktop'
        : (app === 'web' ? 'Web' : (l.app || '—'));
      const appPill = app === 'desktop' ? 'info' : 'active';
      const userIdText = l.userId && l.userId !== l.accountId
        ? '<div class="hint" style="margin:0;font-size:11px">ID ' +
          escapeHtml(l.userId) + '</div>'
        : '';
      const guestPill = l.guest ? ' <span class="pill">tamu</span>' : '';
      const platform = escapeHtml(devicePlatformText(l) || '—');
      const browserText = escapeHtml(deviceBrowserText(l));
      const hardware = escapeHtml(deviceHardwareText(l));
      return '<tr>' +
        '<td>' + escapeHtml(ts) + '</td>' +
        '<td>' + escapeHtml(l.user || (l.guest ? 'Tamu' : l.accountId || '—')) +
          guestPill + userIdText + '</td>' +
        '<td><span class="pill ' + appPill + '">' + escapeHtml(appLabel) +
          '</span></td>' +
        '<td>' + platform +
          (browserText ? '<div class="hint" style="margin:0;font-size:11px">' +
            browserText + '</div>' : '') +
          (hardware ? '<div class="hint" style="margin:0;font-size:11px">' +
            hardware + '</div>' : '') + '</td>' +
        '<td><code>' + escapeHtml(l.ip || '—') + '</code></td>' +
        '<td>' + fmtInt(l.visits || 1) + '</td>' +
        '<td class="actions"><button class="danger" data-device-del="' +
          escapeAttr(l.id || '') + '">Hapus</button> <button class="warn" data-device-ban="' +
          escapeAttr(l.id || '') + '">Ban</button></td>' +
      '</tr>';
    }).join('');
    setStatus($('deviceLogStatus'), logs.length + ' perangkat' +
      (q ? ' (difilter "' + escapeHtml(q) + '")' : ''), null);
  } catch (e) {
    setStatus($('deviceLogStatus'), String(e.message || e), false);
  }
}

$('refreshDeviceLogs').addEventListener('click', loadDeviceLogs);
$('deviceLogSearch').addEventListener('input', () => loadDeviceLogs());

document.addEventListener('click', async (ev) => {
  const btn = ev.target.closest('[data-device-del]');
  if (btn) {
    const id = btn.getAttribute('data-device-del');
    if (!id) return;
    ev.preventDefault();
    try {
      await api('DELETE', '/api/admin/device-logs', { id });
      setStatus($('deviceLogStatus'), 'Perangkat dihapus.', true);
      await loadDeviceLogs();
    } catch (e) {
      setStatus($('deviceLogStatus'), String(e.message || e), false);
    }
    return;
  }
  const banBtn = ev.target.closest('[data-device-ban]');
  if (banBtn) {
    const id = banBtn.getAttribute('data-device-ban');
    if (!id) return;
    ev.preventDefault();
    try {
      await api('POST', '/api/admin/device-logs/ban', { id });
      setStatus($('deviceLogStatus'), 'Perangkat di-ban.', true);
      await loadDeviceLogs();
    } catch (e) {
      setStatus($('deviceLogStatus'), String(e.message || e), false);
    }
    return;
  }
});

$('clearDeviceLogs').addEventListener('click', async () => {
  if (!confirm('Hapus semua log perangkat?')) return;
  try {
    await api('DELETE', '/api/admin/device-logs', { all: true });
    setStatus($('deviceLogStatus'), 'Semua log perangkat dihapus.', true);
    await loadDeviceLogs();
  } catch (e) {
    setStatus($('deviceLogStatus'), String(e.message || e), false);
  }
});

// ── Update & Download ────────────────────────────────────────────────────

async function loadUpdateConfig() {
  const status = $('updVersionStatus');
  try {
    const data = await api('GET', '/api/admin/config');
    $('updVersion').value = (data && data.releaseVersion) || '';
    $('updWindowsUrl').value = (data && data.releaseWindowsUrl) || '';
    $('updAndroidUrl').value = (data && data.releaseAndroidUrl) || '';
    $('updIosUrl').value = (data && data.releaseIosUrl) || '';
    const v = (data && data.releaseVersion) || '';
    setStatus(status, v
      ? 'Versi update diset dari admin: ' + v
      : 'Belum ada versi update dari admin.', true);
  } catch (e) {
    setStatus(status, String(e.message || e), false);
  }
}

async function saveUpdVersion() {
  const status = $('updVersionStatus');
  const v = ($('updVersion').value || '').trim();
  const windowsUrl = ($('updWindowsUrl').value || '').trim();
  const androidUrl = ($('updAndroidUrl').value || '').trim();
  const iosUrl = ($('updIosUrl').value || '').trim();
  if (!v) {
    setStatus(status, 'Isi dulu versi yang mau disimpan (mis. 24.33.4).', false);
    return;
  }
  try {
    await api('PATCH', '/api/admin/config', {
      releaseVersion: v,
      releaseWindowsUrl: windowsUrl,
      releaseAndroidUrl: androidUrl,
      releaseIosUrl: iosUrl,
    });
    setStatus(status, 'Versi & link update tersimpan: ' + v, true);
    await loadUpdateConfig();
  } catch (e) {
    setStatus(status, String(e.message || e), false);
  }
}

$('saveUpdVersion').addEventListener('click', saveUpdVersion);
$('loadUpdVersion').addEventListener('click', loadUpdateConfig);

// ── Pratinjau fullscreen bukti (foto & video) ───────────────────────────
function openMediaLightbox(src, kind) {
  const box = $('mediaLightbox');
  if (!box) return;
  const body = $('mediaLightboxBody');
  body.innerHTML = '';
  if (kind === 'video') {
    const v = document.createElement('video');
    v.src = src;
    v.controls = true;
    v.autoplay = true;
    v.playsInline = true;
    v.setAttribute('controlslist', 'nodownload');
    body.appendChild(v);
    const cap = document.createElement('div');
    cap.className = 'lb-caption';
    cap.textContent = 'Bukti pembayaran (video)';
    body.appendChild(cap);
  } else {
    const img = document.createElement('img');
    img.src = src;
    img.alt = 'Bukti pembayaran';
    body.appendChild(img);
    const cap = document.createElement('div');
    cap.className = 'lb-caption';
    cap.textContent = 'Bukti pembayaran (gambar)';
    body.appendChild(cap);
  }
  box.classList.add('open');
  box.setAttribute('aria-hidden', 'false');
}
function closeMediaLightbox() {
  const box = $('mediaLightbox');
  if (!box) return;
  box.classList.remove('open');
  box.setAttribute('aria-hidden', 'true');
  const body = $('mediaLightboxBody');
  body.innerHTML = '';
}
$('mediaLightboxClose').addEventListener('click', closeMediaLightbox);
$('mediaLightbox').addEventListener('click', (ev) => {
  if (ev.target === $('mediaLightbox')) closeMediaLightbox();
});
document.addEventListener('keydown', (ev) => {
  if (ev.key === 'Escape') closeMediaLightbox();
});
$('usageLogSearch').addEventListener('input', () => loadUsageLogs());
