# Panduan pindah ke laptop utama / setup ulang project

Panduan ini berisi **arsitektur terkini**, daftar perubahan, dan langkah
instalasi/build/update depuis awal. Dibuat 2026-11-30.

---

## 1. Arsitektur terkini (yang sudah berubah)

| Komponen | Sebelum | Sekarang |
|---|---|---|
| Penyimpanan state | Cloudflare KV → D1 | **Turso (libSQL)** via HTTP `/v2/pipeline`, fallback D1 → KV |
| Discord bot | Poll Cloudflare Cron tiap 1 menit | **Durable Object Gateway real-time** (WebSocket ke Discord), cron tetap sebagai fallback |
| Balasan bot | Teks biasa, ID numerik | **Mention username** (`<@id>` → tampil `@username`), streaming sampai selesai, reply ke pesan yang di-tag |
| Req Discord | Per user / per channel | **Per server (guild)**, ada antrean per server + perintah `/limit` |
| Admin dashboard | Versi lama | Responsif (HP/desktop), search server & model, Discord ID field diperlebar |
| Akses model | Langsung | Selalu lewat Worker `/api/gateway/*` (Turso **hanya database**, bukan penjadwal/API) |

**Penting:** Turso tidak menerima event Discord dan tidak menjalankan logika.
Worker tetap otaknya. Web/admin hanya memanggil Worker API, jadi **tidak perlu
diubah** saat database diganti.

**Production:**
- Web + admin: `https://piercingblow.ai.id/`
- Worker route: `piercingblow.ai.id/api*`
- Repo source: `https://github.com/arjunakelvin/cross-platform-llm-client.git` (remote `fork`)
- Repo deploy web: `https://github.com/arjunakelvin/client-llm-ai-chat-kelvin.git` (di `build/web-deploy`)

---

## 2. Prasyarat laptop baru

- **Flutter SDK** (Dart 3.13.7 dipakai; pubspec: `sdk >=3.3.0 <4.0.0`)
- **Node.js 20+** dan npm (untuk Wrangler 4.x)
- **Git**
- Akun Cloudflare + akses ke Worker `piercingblow-api`
- Akun Turso + kredensial database `pbkv`
- Akses push ke dua repo di atas

---

## 3. Clone & setup awal

```bash
git clone https://github.com/arjunakelvin/cross-platform-llm-client.git web-llm-ai
cd web-llm-ai

flutter pub get
dart analyze lib
flutter test

cd proxy
npx wrangler whoami          # pastikan login ke akun yang benar
```

> `build/web-deploy` adalah **git repo terpisah**. Kalau belum ada, clone juga:
> ```bash
> git clone https://github.com/arjunakelvin/client-llm-ai-chat-kelvin.git build/web-deploy
> ```

---

## 4. Secrets (WAJIB, jangan pernah masuk source)

Semua kredensial disimpan sebagai **wrangler secret**. Jalankan dari folder
`proxy/`:

```bash
npx wrangler secret put ADMIN_KEY
npx wrangler secret put DISCORD_BOT_TOKEN
npx wrangler secret put DISCORD_PUBLIC_KEY
npx wrangler secret put DISCORD_CLIENT_ID
npx wrangler secret put TURSO_URL
npx wrangler secret put TURSO_AUTH_TOKEN
```

Format `TURSO_URL`: `libsql://pbkv-<org>.aws-ap-southeast-1.turso.io`
(Worker otomatis mengubahnya ke `https://...` untuk HTTP pipeline).

**Aturan penting:**
- Jangan menaruh token di `wrangler.toml`, `.dart`, `.js`, atau file apa pun di repo.
- Token yang pernah ditempel di chat/DOKUMEN harus di-**rotate** di dashboard
  masing-masing, lalu update secret di atas.
- Cek kebocoran: `git log --all -S'<potongan-token>' --oneline`.

---

## 5. Turso: setup, schema, migrasi

### 5.1 Buat database & ambil kredensial

```bash
turso db create pbkv --location aws-ap-southeast-1
turso db show pbkv          # URL
turso db tokens create pbkv # token
```

### 5.2 Buat tabel

File schema: `proxy/d1-schema.sql`

```sql
CREATE TABLE IF NOT EXISTS kv_store (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  expiresAt INTEGER
);
CREATE INDEX IF NOT EXISTS idx_kv_store_expiry ON kv_store(expiresAt);
```

Jalankan lewat `turso db shell pbkv < d1-schema.sql` atau HTTP pipeline.

### 5.3 Migrasi data lama (D1 + KV) ke Turso

Script siap pakai: **`proxy/tools/migrate-to-turso.mjs`** (tidak berisi token).

```bash
cd proxy
TURSO_URL='libsql://...' TURSO_AUTH_TOKEN='...' node tools/migrate-to-turso.mjs
```

Script melakukan:
1. Ekspor semua baris D1 (`SELECT key, value, expiresAt FROM kv_store`).
2. Ekspor daftar key KV + nilainya lewat `wrangler kv key list/get`.
3. UPSERT semuanya ke tabel `kv_store` di Turso (batch 20).

Verifikasi isi Turso:

```bash
node tools/migrate-to-turso.mjs --check
```

Atau lewat SQL:
```sql
SELECT
  (SELECT COUNT(*) FROM kv_store WHERE key LIKE 'account:%') AS accounts,
  (SELECT COUNT(*) FROM kv_store WHERE key LIKE 'session:%') AS sessions,
  (SELECT COUNT(*) FROM kv_store) AS total;
```

### 5.4 Cara kerja adapter di worker

`pbStore(env)` memilih: **Turso → D1 → KV**. Kalau key tidak ada di Turso,
diambil sekali dari fallback lalu ditulis ke Turso (auto-migrasi). Jadi migrasi
manual tidak harus langsung lengkap.

---

## 6. Worker: deploy & verifikasi

`proxy/wrangler.toml` berisi:
- `[[d1_databases]]` binding `PB_D1` (fallback)
- `[durable_objects]` binding `DISCORD_GATEWAY`
- `[[migrations]] tag = "v1"` dengan `new_sqlite_classes = ["DiscordGateway"]`
  — **jangan dihapus/ubah tag-nya**
- `[triggers] crons = ["*/1 * * * *"]` — **harus di paling bawah**

Deploy:

```bash
cd proxy
npx wrangler deploy --config wrangler.toml
```

Verifikasi:

```bash
curl https://piercingblow.ai.id/api/bot/interactions
curl -X POST https://piercingblow.ai.id/api/device/visit \
  -H 'Content-Type: application/json' -d '{"deviceId":"check"}'
npx wrangler tail piercingblow-api --config wrangler.toml
```

**Rollback darurat:** hapus secret `TURSO_URL` & `TURSO_AUTH_TOKEN`
(`npx wrangler secret delete TURSO_URL`) lalu deploy ulang — worker otomatis
pakai D1/KV.

---

## 7. Flutter web + admin dashboard

Build & deploy:

```bash
flutter test
flutter build web --release --no-wasm-dry-run

# Salin artefak ke repo deploy
cp build/web/main.dart.js       build/web-deploy/main.dart.js
cp build/web/flutter_bootstrap.js build/web-deploy/flutter_bootstrap.js
cp web/admin/index.html         build/web-deploy/admin/index.html
cp web/admin/admin.js           build/web-deploy/admin/admin.js
cp web/admin/admin.css          build/web-deploy/admin/admin.css

cd build/web-deploy
git add -A
git commit -m "update web/admin"
git push origin main
```

> Di Windows pakai `Copy-Item ... -Force` PowerShell.
> CSS/JS admin **wajib** di-path absolut `/admin/admin.css` & `/admin/admin.js`.

---

## 8. Discord bot (catatan penting)

- **Real-time:** DO `DiscordGateway` membuka WebSocket ke Discord. Cek tanda
  hidup dengan query `discord_gateway_active` di `kv_store` (di-refresh tiap
  heartbeat). Kalau tidak ada, cron 1 menit mengambil alih.
- **Message Content Intent** harus aktif di Discord Developer Portal → Bot,
  kalau tidak bot tidak bisa membaca isi pesan.
- Slash command `/pbai prompt:...` dan `/pbping` didaftarkan otomatis lewat cron
  (flag `discord_cmds_synced`, 12 jam).
- Req bot dimiliki **per server**, kunci `discord_reqs:<guildId>`. `/limit`
  menampilkan jatah, terpakai, sisa.
- Balasan selalu diawali `<@userId>` yang Discord tampilkan sebagai `@username`.
- Antrean per server: `discord_queue:<guildId>`, lock `discord_active:<guildId>`.

---

## 9. Rutinitas update

| Perubahan | Perintah |
|---|---|
| Worker (`proxy/cloudflare-worker.js`, `wrangler.toml`) | `cd proxy && npx wrangler deploy --config wrangler.toml` |
| Flutter (`lib/**`) | `flutter test` → `flutter build web --release --no-wasm-dry-run` → salin 2 file JS → commit/push `build/web-deploy` |
| Admin (`web/admin/**`) | Salin 3 file ke `build/web-deploy/admin/` → commit/push |
| Secret | `npx wrangler secret put <NAMA>` lalu deploy ulang |
| Schema DB baru | Tambah SQL di `proxy/d1-schema.sql`, jalankan ke Turso, commit |
| Source code | `git add -A && git commit -m "..." && git push fork main` |

Urutan disarankan: **tes dulu** (`node --test proxy/*.test.mjs`, `flutter test`,
`dart analyze lib`), lalu deploy worker, lalu web/admin.

---

## 10. Troubleshooting

| Gejala | Cek |
|---|---|
| Balasan Discord ±1 menit | `discord_gateway_active` kosong → gateway putus; cron fallback. Cek token bot & intent. |
| Bot tidak merespon sama sekali | `MESSAGE_CONTENT INTENT` aktif? Bot sudah invite ke server? `discord_gateway_active` ada? |
| 503 "Every model we tried was busy" | Provider AI sedang penuh; worker retry 2× + `Retry-After`. Ganti model/provider di admin. |
| Saldo req server tidak berubah | Pastikan pesan punya `guild_id` atau channel terdaftar di `channelGuild`; cek `discord_reqs:<guildId>` di Turso. |
| Error `Wrong number of parameter bindings` | Pastikan `d1Executor` memakai statement hasil `stmt.bind()` (sudah diperbaiki). |
| Web/admin tidak berubah setelah push | Tunggu ±10 detik, hard refresh (Ctrl+F5). Cek konten `/admin/admin.js`. |
| KV/D1 masih terpakai | `pbStore` fallback aktif jika secret Turso tidak terbaca; cek `wrangler secret list`. |
| Secret bocor | Rotate di penyedia, update `wrangler secret put`, hapus history bila perlu. |

---

## 11. Checklist pindah laptop

- [ ] Git clone dua repo (source + `build/web-deploy`)
- [ ] Flutter & Node terpasang, `flutter pub get`, `npx wrangler whoami`
- [ ] Semua wrangler secret diisi ulang (ADMIN_KEY, 3 Discord, 2 Turso)
- [ ] Tabel `kv_store` ada di Turso
- [ ] Migrasi data dijalankan & diverifikasi
- [ ] `node --test proxy/*.test.mjs` → hijau
- [ ] `flutter test` & `dart analyze lib` → hijau
- [ ] `wrangler deploy --config wrangler.toml` → sukses
- [ ] Build web + push `build/web-deploy`
- [ ] Cek `/api/bot/interactions` 200 & mention bot di Discord
