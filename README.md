# PiercingBlow

[![Live Web App](https://img.shields.io/badge/Live_Demo-Try_Web_App-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://ai-chat-orailnoor.web.app/)

A production-ready, cross-platform AI chat client built with Flutter. It unifies local on-device LLM inference (Android) with cloud API access, giving users full control over how their models run.

![Image generation tested on Moto G71 (Snapdragon), Oneplus 10r (Mediatek), Pixel 6A (Tensor), Poco F1 (Snapdragon), Samsung s23 (Snapdragon) 4 steps fast](PrivateLM.png)
_Image generation tested on Moto G71 (Snapdragon), Oneplus 10r (Mediatek), Pixel 6A (Tensor), Poco F1 (Snapdragon), Samsung s23 (Snapdragon) 4 steps fast_

![Generated on pixel 6 with 20 step](IMG_2390.png)
_Generated on pixel 6 with 20 step_

---

> **Pindah ke laptop baru / setup ulang?** Baca
> [PANDUAN-PINDAH-LAPTOP.md](PANDUAN-PINDAH-LAPTOP.md) — berisi arsitektur
> terkini (Turso, Durable Object Discord), daftar perubahan, secrets, build,
> deploy worker/web, migrasi data, dan troubleshooting.

## Daftar Isi

0. [Panduan pindah laptop / setup ulang](PANDUAN-PINDAH-LAPTOP.md)
1. [Fitur AI Server Manager (baru)](#fitur-ai-server-manager-baru)
2. [Alur dari nol: VPS → dashboard → aplikasi](#alur-dari-nol-vps--dashboard--aplikasi)
3. [Cara pakai dashboard admin](#cara-pakai-dashboard-admin)
4. [Aturan token vs kredit](#aturan-token-vs-kredit)
5. [API key user (Settings → AI API key)](#api-key-user-settings--ai-api-key)
6. [Gateway AI (OpenAI-compatible)](#gateway-ai-openai-compatible)
7. [Endpoint API](#endpoint-api)
8. [Keamanan](#keamanan)
9. [Menjalankan & menguji lokal](#menjalankan--menguji-lokal)
10. [Deploy ke produksi](#deploy-ke-produksi)
11. [What It Does](#what-it-does)
12. [Technical Architecture](#technical-architecture)
13. [Supported Platforms](#supported-platforms)
14. [Build Configuration](#build-configuration)
15. [Editor HTML/CSS/JS (web)](#editor-htmlcssjs-web)

---

## Fitur AI Server Manager (baru)

Semua AI server sekarang dikelola per **VPS** (satu kartu = satu VPS), dan
user memakai AI server tersebut lewat **gateway** dengan **API key sendiri**.

| Fitur | Penjelasan |
| --- | --- |
| **Server per VPS** | Satu kartu = satu VPS. Di dashboard cukup isi **IP** + **port /manager** + **secret key** — path `/manager` ditambahkan otomatis oleh Worker. |
| **Tool Python di VPS** | `server/manager.py` — TUI terminal untuk atur **IP**, **port**, **secret key**, dan **file model (GGUF)** (dengan file picker), jalankan/matikan AI server, lihat status & log. Sekaligus serve endpoint `/manager` untuk dashboard. |
| **Deteksi model otomatis** | Saat server disimpan, dashboard membaca daftar model **yang sedang aktif** langsung dari AI server (OpenAI-compatible, header `X-Secret-Key`). Model ID **tidak bisa ditambah manual**. |
| **Model aktif vs nonaktif** | Kalau AI-nya mati/tidak bisa dihubungi, model ditandai **"AI mati"** — harga/tier admin tetap tersimpan, tapi modelnya tidak ditawarkan ke user sampai AI-nya jalan lagi. |
| **Edit per model** | Admin hanya mengedit: nama, tier (free/pro/vip), **harga input/output** (`/req` atau `/1M`), **context size**, dan **max output**. |
| **Monitoring per VPS** | CPU, RAM, Disk, Network (traffic up/down) tiap VPS, plus tombol **Start / Stop / Lihat log** untuk **setiap proses AI** di VPS tersebut. |
| **Gateway OpenAI-compatible** | `POST https://piercingblow.ai.id/api/gateway/v1/chat/completions` dengan `Authorization: Bearer pb_...` (API key milik user) **atau** session token login. Mendukung streaming (SSE). |
| **API key per akun** | User buat key sendiri di aplikasi (Settings → AI API key). Nilai penuhnya hanya ditampilkan sekali, disimpan terenkripsi di perangkat. **Belum punya AI API key pun chat Local AI tetap jalan** — aplikasi memakai session login ke gateway, jadi secret AI server tidak pernah menyentuh perangkat. |
| **Nama model rapi** | Nama file model (`qwen2.5-coder-1.5b-instruct-q4_k_m.gguf`) otomatis diubah jadi nama tampilan (`Qwen2.5 Coder 1.5B`) — nama file tidak muncul di chat maupun Model List. |
| **Token & kredit** | Model berlabel **FREE** memotong kuota token; model berlabel **PRO/VIP** memotong kredit (tidak tercampur). Sisa & terpakai tampil real-time di aplikasi. |
| **Log pemakaian** | Tiap request tercatat (akun, model, token, kredit, mode) → tabel **Log pemakaian AI** di dashboard. |
| **Log API key** | Siapa membuat API key tercatat di dashboard (**API Key Logs**). |
| **Cache hit rate** | Statistik cache daftar model 24 jam → tampil di halaman **Settings → AI API key**. |

---

## Editor HTML/CSS/JS (web)

Chat web bisa langsung dipakai membangun halaman: jawaban AI yang berisi blok
```html, ```css, atau ```js memunculkan **kartu kode** dengan tombol **View**.

| Fitur | Penjelasan |
| --- | --- |
| **Tab Editor dinamis** | Tab Editor hanya muncul di navigasi setelah ada proyek, dan bisa ditutup (ikon ×). Proyek tetap tersimpan dan bisa dibuka lagi lewat View. |
| **Merge sebagian** | Blok hanya mengganti bahasa yang dikirim. Minta "ganti CSS-nya saja" tidak menghapus HTML/JS yang sudah ada. |
| **Edit langsung** | Sub-tab **Preview / HTML / CSS / JS**, monospace, nomor baris (bisa dimatikan), dan highlighting ringan. Setiap perubahan langsung masuk ke state proyek. |
| **Live preview** | HTML/CSS/JS digabung ke dokumen `<!DOCTYPE html>` di iframe `srcdoc` dengan sandbox. Debounce **400 ms**, iframe dijeda saat pindah tab. |
| **Console mini** | `console.log/info/warn/error`, `window.onerror`, dan promise yang ditolak dari preview tampil di panel console yang bisa di-toggle. |
| **Konteks ke AI** | Selama proyek aktif, HTML/CSS/JS terkini ikut dikirim di system prompt setiap pesan, jadi model tidak perlu meminta kode yang sudah ada. |
| **Penyimpanan lokal** | Proyek disimpan di Hive (`web_editor_project_v1`), tanpa mengubah kontrak backend/gateway. |

Format jawaban yang diharapkan dari model: tiga blok terpisah (HTML hanya
markup tanpa `<style>`/`<script>` inline, CSS di blok css, JS di blok js), kode
lengkap tanpa placeholder.

---

## Provider API eksternal (base URL + API key)

Menu **Provider API** di dashboard menambah penyedia AI lain tanpa perlu VPS
sendiri — cukup **base URL** + **API key**. Pilih **Auto**, lalu tempel base
URL yang biasa dipakai di dokumentasi provider; gateway memilih endpoint yang
benar dan menampilkan **URL akhir** di form.

### Base URL per jenis provider

| Jenis | Base URL | Contoh model | API key |
| --- | --- | --- | --- |
| **Cloudflare Workers AI** | `https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/run` | `@cf/moonshotai/kimi-k2.6` | Cloudflare API token (permission **Workers AI Read**) |
| **Cloudflare REST — OpenAI / Anthropic / Google** | `https://api.cloudflare.com/client/v4/accounts/<ACCOUNT_ID>/ai/run` | `openai/gpt-4.1`, `anthropic/claude-sonnet-4`, `google/gemini-3-flash` | Cloudflare API token yang sama |
| **OpenAI-compatible lain** | `https://api.openai.com/v1`, `https://api.deepseek.com/v1`, dsb. | `gpt-4.1`, `deepseek-chat` | API key provider |
| **Anthropic langsung** | `https://api.anthropic.com/v1` | `claude-sonnet-4-20250514` | Anthropic API key |

Cara kerja **Auto**:

- base URL berakhiran `/ai/run/<model>` → model sudah ada di URL;
- base URL `/ai/run` + model `@cf/...` → endpoint Workers AI path;
- base URL `/ai/run` + model `openai/...` atau `anthropic/...` → endpoint REST
  universal dengan body `{model, input}` (persis seperti contoh `curl`
  Cloudflare);
- base URL `/ai/v1` atau `/v1` → OpenAI-compatible `/chat/completions`
  (`/ai/v1/messages` untuk model `anthropic/...`);
- base URL `api.anthropic.com` → Anthropic Messages (`x-api-key` +
  `anthropic-version`).

Isi **Gateway ID Cloudflare** kalau memakai gateway tertentu; untuk model
`@cf/` gateway `default` dipakai otomatis sebagai header
`cf-aig-gateway-id`.

| Fitur | Penjelasan |
| --- | --- |
| **Tambah provider** | Isi nama (internal admin), base URL, API key, dan jenis API (`auto` / `openai` / `anthropic` / `cloudflare` / `cloudflare-universal`). API key disimpan di KV dan **tidak pernah dikirim ke aplikasi**. |
| **Banyak model per provider** | Satu provider bisa memuat beberapa model sekaligus. Tiap model tampil di Model List dengan id `api:<provider>:<model>` (data lama tetap memakai `api:<provider>`). |
| **Hanya nama model** | Nama provider tidak ditampilkan ke user — aplikasi hanya menampilkan nama model dan tag **API**. |
| **Context & max output per model** | Admin mengisi sendiri jumlah context dan max output tiap model. Gateway memakai nilai itu untuk membatasi `max_tokens`; prompt yang melebihi context ditolak **413** dengan pesan jelas. |
| **Harga per model** | Harga input/output bisa `/1M token` atau `/req`, diatur per model supaya tidak rugi. |
| **On/off per model** | Model bisa disembunyikan tanpa dihapus; request ke id-nya ditolak gateway. |
| **Status model (Active / Maintenance / Offline)** | Diatur per model, baik model VPS maupun provider API — dari baris model di tab **Server & model**, dari editor provider, atau dari panel **Status semua model** (satu tempat, diurutkan yang bermasalah dulu). Model maintenance/offline tetap tampil di aplikasi dengan badge status dan tombol pakai dinonaktifkan; request lama tetap ditolak gateway **503** (`model_maintenance` / `model_offline`) plus catatan opsional yang ditampilkan ke user. |
| **RPM per model per akun** | Jatah RPM (request per model) dari konfigurasi tier di tab **Tier & kuota token** (default FREE 15, VIP 30, PRO 45, Guest 5). Jatah per user sama untuk semua model — pemakaian dihitung per model, jadi pakai satu model tidak memotong jatah model lain. Reset periode bisa di-set admin: **Harian** (default) atau **7 hari** sekali. RPM habis dibalas **429** `{limit, used, resetAt, resetDays}`. |
| **Batas burst per akun & IP** | Selain RPM, gateway punya backstop anti-abuse per menit. User login dibatasi **per akun** (FREE 120, VIP 240, PRO 300 req/menit), tamu **per IP** (20). Batas per IP hanya backstop dengan default tinggi (600, diatur di **Privasi & anti-abuse**), jadi banyak user di satu WiFi/NAT tidak saling memblokir. Kelebihan batas dibalas **429** `code: ip_rate_limit` + `Retry-After`. |
| **Normalisasi respons** | Respons Cloudflare `{result:{response}}`, REST universal `{result:{choices}}`, dan Anthropic `{content:[{text}],usage:{input_tokens,...}}` diubah Worker ke format OpenAI (non-stream & SSE), jadi aplikasi tidak perlu diubah. |

**Jawaban parsial tidak pernah dibuang.** Kalau provider memutus stream, kena
CORS, timeout, atau membalas error di tengah jawaban, teks yang sudah mengalir
**tetap dikirim ke chat apa adanya** dan error-nya hanya muncul sebagai
notifikasi (toast) — bukan menghapus jawaban. Saat jawaban terpotong karena
batas output, aplikasi otomatis mencoba melanjutkannya (maks 3x) sebelum
melaporkan status ke user.

**Context window ala opencode (web & semua platform).** Header chat menampilkan
pemakaian context model aktif (mis. `6.2K / 128K`) dengan ring progres. Saat
percakapan mendekati batas (85% dari jendela yang bisa dipakai), pesan lama
**otomatis diringkas** menjadi penanda `------------session complicat-------------`
berisi ringkasan, lalu context kembali kecil dan chat berlanjut tanpa perlu
mulai dari nol. Tombol **Ringkas sekarang** tersedia di panel context untuk
kompaksi manual. Aturan yang sama berlaku untuk model dashboard (context dari
admin) maupun provider API luar (context default provider).

> **Batas RPM tetap memblokir sementara.** Kalau jatah request per periode
> habis, kolom chat diganti panel **hitung mundur reset** sampai periode
> berikutnya.

---


## Alur dari nol: VPS → dashboard → aplikasi

```
┌──────────────┐   GET /v1/models      ┌────────────────────┐
│  VPS         │ ────────────────────► │  Dashboard admin   │
│  AI server   │   (X-Secret-Key)      │  /admin/           │
│  + tool      │ ◄──────────────────── │  (X-Admin-Key)     │
│  manager.py  │   daftar model aktif  └─────────┬──────────┘
└──────┬───────┘                                  │ simpan ke KV
       │                                          ▼
       │                                 ┌────────────────────┐
       │  chat/completions               │  Cloudflare Worker │
       │  + X-Secret-Key (ditambah worker)│  /api/*             │
       │ ◄────────────────────────────────│  gateway + config  │
       │                                 └─────────┬──────────┘
       │                                           │ /api/gateway/v1
       │                                           │ (API key user)
       │                                           ▼
       │                                 ┌────────────────────┐
       │                                 │  Aplikasi Flutter   │
       │                                 │  Model List / Chat  │
       └─────────────────────────────────┴────────────────────┘
```

1. Di VPS: jalankan **tool Python** `server/manager.py` → isi IP, port, secret
   key, dan file model (GGUF) → tekan `s` untuk memuat modelnya. (Bisa juga
   lewat nginx sebagai gerbang secret key.)
2. Di dashboard admin: tempel **base URL AI server** + **secret key** → model
   aktif terdeteksi otomatis.
3. Di aplikasi: user login Discord → pilih model di tab **Model List** → chat.
   Semua request lewat gateway, jadi user tidak pernah memegang secret
   backend. **AI API key opsional** — kalau belum dibuat, aplikasi tetap
   chat lewat gateway pakai session login.

Detail tool Python & nginx: [`server/README.md`](server/README.md).

---

## Cara pakai dashboard admin

Buka **https://piercingblow.ai.id/admin/** (butuh admin key).

### Tambah VPS

| Kolom | Isi |
| --- | --- |
| **IP / host VPS** | alamat VPS tempat tool Python `manager.py` jalan, mis. `203.0.113.10` |
| **Port /manager** | port tool Python (default `8788`) — path `/manager` otomatis |
| **Secret key** | sama dengan secret key tool Python (dikirim sebagai `X-Secret-Key`) |
| Nama / ID / Status / Catatan | opsional |

Tekan **Tambah server & deteksi model**. Setelah tersimpan:

- dashboard membaca **model yang sedang aktif** dari tool Python di VPS itu,
- tiap model ditampilkan dengan tier, harga, context, max output, dan status
  **aktif / AI mati**.

Context & max output masing-masing diisi **otomatis** dari server AI
(llama-server `/props` → `n_ctx` & `n_predict`) saat **Deteksi model**, bukan
ditetapkan manual. Nilai itu yang dipakai gateway (batu loncatan `max_tokens`),
dipakai model, dan tampil di tab Model List aplikasi.

### Edit model

Klik **Edit** pada model → ubah:

- **Tier** yang boleh akses (Free / Pro / VIP),
- **Harga input** & **output**: `$ per request` **atau** `$ per 1M token`
  (kalau `/req` diisi, `/1M` diabaikan untuk sisi itu). Mode `/req` punya
  **dua kolom** — harga input dan output — dan total tagihan per panggilan
  adalah jumlah keduanya,
- **Context size** & **Max output** — keduanya **otomatis terdeteksi** dari
  server AI (`/props`) saat deteksi model; admin hanya mengubah bila perlu
  (mis. context menyisakan prompt panjang). Nilai otomatis menentukan batas
  `max_tokens` yang diterima gateway.

> **Label model** menentukan dompet yang dipotong: berlabel **FREE** →
> kuota **token**, berlabel **PRO/VIP** → **kredit** (tidak tercampur).
> Harga `$0` di sisi itu → mode tersebut **gratis**.

> Model yang AI-nya belum jalan ditandai **"AI mati"**: harga & tier tetap
> disimpan, tapi modelnya tidak muncul di tab Model List pengguna. Nyalakan
> AI-nya (tombol **Start AI** di kartu server), lalu tekan **Deteksi model**
> supaya modelnya aktif lagi.

### Provider API eksternal

1. Buka tab **Provider API** di sidebar.
2. Isi **Nama provider**, **Base URL**, **API key**, lalu pilih **Jenis API**
   (`Auto` disarankan). Form menampilkan **URL yang akan dipanggil gateway**
   supaya base URL tidak perlu dirahasiakan sendiri.
3. Untuk Cloudflare cukup tempel base URL akun
   (`https://api.cloudflare.com/client/v4/accounts/<id>/ai/run`), isi
   **Gateway ID** `default`, lalu model `@cf/...` (Workers AI) atau
   `openai/...` / `anthropic/...` (REST universal). Model ditempel otomatis
   ke path atau dikirim di body sesuai jenis endpoint.
4. Di tabel **Model yang tampil di aplikasi**, tambahkan satu baris per model:
   nama tampilan, model/endpoint ID, context, max output, dan harga
   (`/1M` atau `/req`). RPM per model dihitung otomatis dari tier.
5. Toggle **On** menampilkan model; matikan untuk menyembunyikannya sementara.
6. **Tes koneksi** memanggil model pertama yang aktif (status menampilkan URL
   dan jenis endpoint), lalu **Simpan provider**.

Model langsung muncul di tab **Model List** aplikasi (tag **API**) tanpa nama
provider. Semua request tetap lewat gateway sehingga API key aman di server.

### System prompt

Menu **System prompt** di sidebar dashboard mengatur satu prompt global untuk
semua model di aplikasi (lokal maupun cloud). Prompt ini **menimpa** prompt
bawaan dan tidak bisa diubah dari Settings aplikasi.

- Kosong → aplikasi memakai prompt bawaannya; model **uncensored** tetap
  memakai prompt khususnya sendiri.
- Diisi → prompt itu yang dikirim ke semua model.
- Disimpan di KV worker (`config.systemPrompt`) dan ikut di
  `GET /api/auth/config`, jadi aplikasi menariknya otomatis.

### Monitoring & log

- Kartu server di-refresh otomatis tiap 6 detik (CPU/RAM/Disk/Network + status proses).
- **Log pemakaian AI (token & kredit)** — semua request + biaya yang dipotong.
- **API Key Logs** — siapa membuat API key.

---

## Aturan token vs kredit

Aturan ditentukan oleh **label tier model** yang diatur di dashboard.
Tier model juga menentukan **siapa boleh memakai** model tersebut.

| Label model | Yang dipotong | Tampilan di aplikasi |
| --- | --- | --- |
| **FREE** (tier *Free* dicentang) | kuota **token** | bar **Kuota Token AI** memendek, "terpakai" naik, "sisa" turun |
| **PRO / VIP** (tier *Free* **tidak** dicentang) | **kredit** | bar **Kredit AI** memendek, "terpakai" naik, "sisa" turun |

Jadi **token & kredit tidak pernah tercampur**: satu request hanya akan
memotong satu sisi — model FREE memotong token, model PRO/VIP memotong
kredit. User **Pro/VIP** pun tetap seperti itu: memakai model FREE tetap
memotong tokennya, memakai model PRO/VIP memotong kreditnya.

Harga di dashboard (`$ per request` / `$ per 1M token`) menentukan **berapa**
yang dipotong di sisi tersebut. Harga `$0` di mode itu → **gratis**, tidak
ada pemotongan sama sekali.

Dialog edit model menampilkan label tagihan yang aktif secara langsung
(*"Label model: FREE → pemakaian dipotong dari kuota TOKEN user"*).

Contoh nyata (model PRO/VIP, harga input `$0.0045` per request, saldo awal
`$12`):

| Request | Sisa kredit | Terpakai | Token limit |
| --- | --- | --- | --- |
| 0 | `$12` | `$0` | `20,000,000` (tidak berubah) |
| 1 | `$11.9955` | `$0.0045` | `20,000,000` (tidak berubah) |
| 4 | `$11.982` | `$0.018` | `20,000,000` (tidak berubah) |

Kalau model yang sama dilabeli **FREE**, 4 request itu memotong **token**
(`tokenUsed` naik 4× jumlah token) dan **kredit tetap `$12`**.

Semua angka memakai **pemisah ribuan** (`$1,234.5`, `20,000,000`) dan harga
kecil tetap presisi (`$0.0045`).

### Detail di aplikasi (sheet akun)

- **Bar kuota** menampilkan **sisa** kuota (bar memendek saat terpakai), warna
  **hijau menyala → oranye → merah** sesuai level, plus **persentase** di bawah
  bar.
- Kalau kuota habis → tulisan merah **"Kuota token sudah habis. Kuota akan reset
  otomatis sesuai jadwal di atas."**
- Kalau kredit habis → **"Kredit sudah habis…"** (isi di dashboard admin, atau
  pakai model `$0` yang memakai kuota token).
- Angka saldo **langsung turun** begitu chat selesai (dipakai dari header
  `X-Token-Used` / `X-Credit-Used`, atau event `piercingblow_usage` untuk
  streaming) — tidak menunggu sinkronisasi.

---

## API key user (Settings → AI API key)

1. Login Discord di aplikasi.
2. **Settings → AI servers → AI API key**.
3. **Buat API key** → key hanya ditampilkan sekali → **Salin key**.
4. **Tes koneksi** (daftar model + satu chat singkat lewat gateway).
5. **Hapus key** → ditandai terhapus dalam 3 hari (bisa dipakai lagi selama
   masa tenggang).

Key disimpan terenkripsi di perangkat (SecureKeyStore / keystore), tidak
pernah ikut ke server kecuali sebagai hash, dan tidak pernah ditampilkan lagi
setelah ditutup.

> API key **opsional** untuk chat di aplikasi. Kalau belum dibuat, chat Local
> AI tetap jalan: aplikasi memakai **session token login** sebagai
> autentikasi gateway (Worker menerimanya untuk endpoint yang sama). API key
> tetap berguna kalau mau memakai gateway dari program lain (OpenAI SDK,
> curl, dsb).

---

## Gateway AI (OpenAI-compatible)

Base URL (ditampilkan di aplikasi, **tidak** di dashboard):

```
https://piercingblow.ai.id/api/gateway/v1
```

Contoh:

```bash
curl https://piercingblow.ai.id/api/gateway/v1/models \
  -H "Authorization: Bearer pb_xxxxxxxx"

curl https://piercingblow.ai.id/api/gateway/v1/chat/completions \
  -H "Authorization: Bearer pb_xxxxxxxx" \
  -H "Content-Type: application/json" \
  -d '{"model":"qwen3:8b","messages":[{"role":"user","content":"halo"}]}'
```

- `model` = **model ID publik** (yang tampil di Model List). Kalau nama model
  sama di dua VPS, dashboard memberi prefix: `vps-2/qwen3:8b`.
- Autentikasi: **AI API key user** (`pb_...`) **atau session token login**
  (dipakai aplikasi web secara otomatis). Token ngaco → `401 Invalid API key`.
- Worker memetakan model ID publik → nama model asli di daemon
  (`backendModelId`), lalu meneruskan request ke `apiUrl` VPS tsb dengan
  `X-Secret-Key` backend.
- Streaming (`"stream": true`) diteruskan apa adanya (SSE).

---

## Endpoint API

| Path | Untuk siapa | Auth |
| --- | --- | --- |
| `GET /api/auth/config` | aplikasi (publik) | — (tanpa secret) |
| `GET /api/auth/cache-stats` | aplikasi (publik) | — |
| `GET /api/auth/me` | aplikasi | `Bearer <sesi Discord>` |
| `POST /api/auth/discord` | aplikasi | kode OAuth Discord |
| `POST /api/auth/logout` | aplikasi | `Bearer <sesi Discord>` |
| `GET/POST/DELETE /api/auth/api-key` | aplikasi | `Bearer <sesi Discord>` |
| `GET/POST/PATCH /api/admin/config` | dashboard | `X-Admin-Key` |
| `GET/POST/DELETE /api/admin/accounts[/id]` | dashboard | `X-Admin-Key` |
| `GET/POST/DELETE /api/admin/servers[/id]` | dashboard | `X-Admin-Key` |
| `POST /api/admin/servers/:id/detect-models` | dashboard | `X-Admin-Key` |
| `GET/POST/DELETE /api/admin/server-models[/id]` | dashboard | `X-Admin-Key` |
| `GET /api/admin/usage-logs` | dashboard | `X-Admin-Key` |
| `GET /api/admin/api-key-logs` | dashboard | `X-Admin-Key` |
| `GET /api/bot/verify` | Discord bot | `X-Bot-Key` (**wajib**) |
| `POST /api/bot/sync-tier`, `/api/bot/add-tokens` | Discord bot | `X-Bot-Key` (**wajib**) |
| `GET /api/gateway/models` | aplikasi | `Authorization: Bearer pb_...` |
| `POST /api/gateway/chat/completions` | aplikasi | `Authorization: Bearer pb_...` |
| `GET /api?url=` | proxy CORS provider | hanya target HTTPS publik |

> Endpoint bot **fail-closed**: kalau "Bot API Key" belum diisi di dashboard,
> endpoint-nya mengembalikan 401.

---

## Keamanan

- **Secret backend tidak pernah sampai ke user.** `/api/auth/config` (publik)
  tidak memuat `managerKey`, `apiKey`, atau secret apa pun. Worker yang
  menambahkan `X-Secret-Key` saat meneruskan chat ke VPS.
- **Dashboard admin** (`/api/admin/*`) selalu butuh `X-Admin-Key`.
- **Endpoint bot** selalu butuh `X-Bot-Key`.
- **Gateway** selalu butuh API key user; key dicatat hash-nya saja di KV.
- **Anti open-proxy / SSRF**: `/api?url=` hanya boleh ke target **HTTPS
  publik**; jaringan internal (10.x, 172.16-31.x, 192.168.x, 169.254.x,
  100.64.x, `localhost`, `*.internal`) ditolak, redirect ke host internal
  ditolak, cookie & kunci admin tidak diteruskan, ada batas waktu (120 detik)
  dan batas ukuran respons (32 MB).
- **Route Worker** untuk `/api` polos dipasang eksplisit supaya path itu tidak
  bocor ke origin Vercel.
- **Token admin** dipakai lewat hash-nya di app
  (`AppConstants.adminTokenHash`) — token plaintext tidak pernah disimpan di
  app atau di repo.

---

## Menjalankan & menguji lokal

Butuh Node.js (untuk worker + dev server) dan Flutter (untuk app).

```bash
# 1. Worker + dashboard admin di http://127.0.0.1:8090/admin/  (key: dev-admin-key)
node proxy/dev-server.mjs 8090

# 2. Fake VPS (manager + AI server OpenAI-compatible)
node fake-ai-server.mjs 9101 vps-secret-1 "qwen3:8b,llama3.1:8b"
```

Dev server punya endpoint bantu (hanya lokal, **tidak ada di Worker produksi**):

| Endpoint | Fungsi |
| --- | --- |
| `POST /api/dev/session` | buat akun + sesi uji |
| `POST /api/auth/discord` dengan `code=dev-login[:id]` | login Discord palsu untuk testing |

Tambah server dari dashboard memakai `managerUrl=http://127.0.0.1:9101/manager`
dan secret `vps-secret-1`.

### Tes lokal, tapi pakai domain produksi

Aplikasi bisa dijalankan dari localhost sambil **semua request dikirim ke
domain produksi** (`piercingblow.ai.id`) — berguna untuk menguji build
terbaru persis seperti yang dipakai user:

```bash
flutter build web --release \
  --dart-define=PB_API_ORIGIN=https://piercingblow.ai.id

# serve hasil build (file statis apa saja cukup)
npx serve build/web -l 5173
```

CORS Worker mengizinkan origin `http://localhost:*` dan
`http://127.0.0.1:*`, jadi tidak ada masalah lintas origin.

> Catatan: callback OAuth Discord diarahkan ke domain produksi, jadi kalau
> app-nya dijalankan di `localhost`, sesi login **tidak** ikut tersimpan di
> origin localhost. Untuk tes chat dari build lokal, buat **AI API key** di
> situs produksi (Settings → AI API key) lalu tempel di app lokal
> (Settings → AI API key) — key itu yang dipakai untuk authenticate ke
> gateway produksi.

### AI server lokal + dashboard produksi (tunnel)

Worker produksi berjalan di edge Cloudflare — jadi **tidak bisa** menjangkau
`127.0.0.1` di mesinmu. Pakai **quick tunnel** Cloudflare:

```bash
# 1. Jalankan AI server lokal (dari server/llama/model-ai)
../llama-server.exe -m qwen2.5-coder-1.5b-instruct-q4_k_m.gguf \
  --host 127.0.0.1 --port 8080 --api-key "kuncimu" -c 2048

# 2. Buka tunnel
.\server\start-tunnel.ps1 -Port 8080
#    → TUNNEL URL: https://xxxx.trycloudflare.com
```

Lalu di dashboard admin (**https://piercingblow.ai.id/admin/**) isi:

| Kolom | Isi |
| --- | --- |
| **IP / host VPS** | `xxxx.trycloudflare.com` (hostname → otomatis `https`) |
| **Port /manager** | `443` |
| **Secret key** | sama dengan `--api-key` llama-server |

Worker lalu mendeteksi model secara otomatis dan aplikasi bisa chat lewat
`piercingblow.ai.id` → tunnel → AI server lokal. Kalau tunnel di-restart,
 subdomain-nya berubah → masukkan lagi URL baru di dashboard.

> **Prompt panjang di CPU.** Cloudflare memutus respons yang tidak mengirim
> byte selama ~125 detik. Model 7B di CPU bisa butuh beberapa menit hanya untuk
> memproses prompt, sehingga chat tampak "kadang masuk kadang tidak" (log
> cloudflared: `stream canceled by remote`). Karena itu launcher dan
> `start-tunnel.ps1` menjalankan `server/keepalive_proxy.py` di port AI+1 dan
> mengarahkan cloudflared ke sana: proxy langsung mengirim header SSE +
> komentar `: keepalive` tiap 10 detik, lalu meneruskan token dari
> llama-server apa adanya. Aplikasi (timeout stream 90 detik) dan gateway
> tidak perlu diubah. Kalau ingin melewati proxy, pakai `-NoProxy` atau isi
> `-Target` sendiri.
>
> **Antrean saat server sibuk.** Proxy juga melayani max 1 request
> streaming ke server secara bersamaan (sesuai `--parallel 1`). Request
> berikutnya masuk antrean, dan klien menerima event SSE
> `piercingblow_queue` (`active`, `queued`, `position`, `wait_ms`) tiap
> tick antrean. UI menampilkan **“Antrean ke-N”**, bukan error — saat
> request sampai slot, event `position: 0` datang dan indikator hilang.
> Dashboard admin bisa cek antrean lewat `GET /queue` proxy.

> Untuk alamat tetap, pakai *named tunnel* (`cloudflared tunnel` + domain
> sendiri) supaya IP di dashboard tidak pernah berubah.

### Test

```bash
flutter analyze     # 0 error
flutter test        # 100 test
node --test proxy/*.test.mjs   # config admin + billing worker
```

Test yang relevan:

| File | Isi |
| --- | --- |
| `test/gateway_routing_test.dart` | Local AI memakai gateway + API key user |
| `test/settings_api_key_test.dart` | buat/salin/tes/hapus API key |
| `test/quota_sync_test.dart` | sinkronisasi token & kredit, tanpa dobel hitung |
| `test/quota_bar_test.dart` | bar kuota memendek + berwarna |
| `test/account_sheet_layout_test.dart` | kartu token & kredit (angka ribuan, presisi harga) |
| `test/tier_billing_test.dart` | model FREE → token, model PRO/VIP → kredit |
| `test/friendly_model_name_test.dart` | nama file `.gguf` → nama model |
| `test/display_name_test.dart` | header chat & Model List pakai nama tampilan |
| `proxy/admin-config.test.mjs` | system prompt global + harga `/req` input/output |

---

## Deploy ke produksi

### Worker (backend)

```powershell
powershell -ExecutionPolicy Bypass -File tools\deploy_worker.ps1
```

Scriptnya: login Cloudflare → cek/bikin KV namespace → set secret `ADMIN_KEY`
→ `wrangler deploy` → verifikasi `/api/admin/health`. Route
`piercingblow.ai.id/api*` ikut terpasang.

> Secret `ADMIN_KEY` **tidak boleh diganti** kalau token admin sudah
> dipublish; hash-nya ada di `lib/core/constants.dart`
> (`AppConstants.adminTokenHash`) dan dipakai untuk cek tool
> `tool/hash_check.dart`.

### Web (build)

```bash
flutter build web --release
```

Hasil build ada di `build/web/` (folder ini **adalah repo git sendiri** dengan
remote ke repo web) dan di-deploy otomatis (Vercel) setelah di-push:

```bash
cd build/web
git add -A && git commit -m "Web: ..." && git push origin main
```

Jangan lupa salin `web/admin/index.html` → `build/web/admin/index.html` dan
`web/api/index.js` → `build/web/api/index.js` setelah build.

---

## What It Does

- **Local Inference on Android** — Download and run GGUF models directly on your phone using GPU-accelerated inference (Vulkan). No internet required after download.
- **Cloud API Fallback** — Seamlessly switch to OpenAI, Anthropic, Google Gemini, or Kimi (Moonshot AI) when you need more power or are on unsupported platforms.
- **AI Server Manager** — Kelola banyak VPS AI dari dashboard admin: monitor CPU/RAM/disk/network, start/stop per proses, atur tier & harga per model, dan sajikan lewat gateway + API key per user.
- **Multimodal Chat** — Send text and images in conversations. Vision support works with both local models (Qwen2-VL) and cloud providers.
- **Persistent Sessions** — All chats and settings are stored locally via Hive. Nothing leaves your device unless you explicitly choose cloud mode.
- **Background Services** — Firebase Cloud Messaging integration for push updates and background task handling.
- **Smart Auto-Configuration** — On first launch, the app detects your device's RAM and recommends optimal context size and token limits automatically.
- **Task Management (in development)** — A task view for structured, multi-step AI workflows is being built. It is not available in the app yet.

---

## Technical Architecture

### Stack

- **Framework:** Flutter 3.x (Dart >=3.3.0)
- **State Management:** GetX
- **Local Storage:** Hive
- **Networking:** Dio + `package:http`
- **Background Execution:** `flutter_background_service` + `flutter_local_notifications`
- **Push Notifications:** Firebase Core + Firebase Messaging
- **Backend:** Cloudflare Worker (`proxy/cloudflare-worker.js`) + KV

### Struktur folder penting

| Folder/berkas | Isi |
| --- | --- |
| `proxy/` | Worker (API, gateway, dashboard admin logic) + `dev-server.mjs` untuk lokal |
| `server/` | tool Python `manager.py` (TUI terminal + endpoint `/manager`: IP, port, secret, file GGUF) + contoh nginx |
| `web/admin/index.html` | dashboard admin (privat, butuh admin key) |
| `web/api/` | forwarder Vercel + proxy CORS (hardened) |
| `build/web/` | hasil build web (repo git sendiri, target deploy) |

### Inference Pipeline

```
┌─────────────────────────────────────────────────────────────┐
│                        UI Layer                              │
│   ChatView / ModelView / ServerView / SettingsView          │
└──────────────────────────┬──────────────────────────────────┘
                            │
┌──────────────────────────▼──────────────────────────────────┐
│                    Controllers (GetX)                        │
│   ChatController · TaskController · ModelController         │
│   SettingsController · HomeController                       │
└──────────────────────────┬──────────────────────────────────┘
                            │
┌──────────────────────────▼──────────────────────────────────┐
│                      Services                                │
│  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────┐ │
│  │ InferenceService│  │  CloudService   │  │DownloadSvc  │ │
│  │  (local GGUF)   │  │ (OpenAI/Claude/ │  │ (model dl)  │ │
│  │                 │  │  Gemini/Kimi)   │  │             │ │
│  └─────────────────┘  └─────────────────┘  └─────────────┘ │
│  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────┐ │
│  │  HiveService    │  │ DeviceInfoSvc   │  │ExecutionSvc │ │
│  │  ( persistence) │  │  (RAM/GPU tier) │  │ (bg tasks)  │ │
│  └─────────────────┘  └─────────────────┘  └─────────────┘ │
│  ┌─────────────────┐  ┌─────────────────┐  ┌─────────────┐ │
│  │DashboardConfig  │  │  DiscordService │  │ SecureKey   │ │
│  │ (server+model)  │  │  (login/tier)   │  │  Store      │ │
│  └─────────────────┘  └─────────────────┘  └─────────────┘ │
└─────────────────────────────────────────────────────────────┘
```

### Local Inference (Android)

The app uses `llama_flutter_android`, a custom Flutter plugin wrapping `llama.cpp` for ARM64 devices. At runtime it:

1. **Detects GPU capabilities** via Vulkan to determine offload layers.
2. **Selects thread count** based on device tier (ultra / high / mid / low).
3. **Loads the GGUF model** with progress streaming.
4. **Generates tokens** via `generateChat()` with native chat-template support (ChatML, Llama-3, Gemma, Phi).
5. **Falls back** to manual prompt construction if native templates fail.

Idle detection (5s) and hard timeouts (180s) keep the UX responsive even on underpowered hardware.

### Cloud Inference

`CloudService` normalizes four different API shapes into a single interface:

- **OpenAI** — standard `/v1/chat/completions`
- **Anthropic** — Messages API with separate system param
- **Google Gemini** — `generateContent` with inline image base64
- **Kimi** — OpenAI-compatible endpoint from Moonshot AI

Plus provider **Local AI** yang mengarah ke gateway milik sendiri (pakai API key
user, bukan secret backend).

API keys are stored in Hive and never transmitted anywhere except to the provider's endpoint.

### Backend Worker (API + dashboard admin)

`proxy/cloudflare-worker.js` (Cloudflare Worker) melayani:

| Path | Untuk siapa | Auth |
| --- | --- | --- |
| `/api/admin/*` | dashboard admin | header `X-Admin-Key` |
| `/api/bot/*` | Discord bot | header `X-Bot-Key` (**wajib**; kalau "Bot API Key" kosong di dashboard, endpoint-nya ditutup) |
| `/api/auth/*` | aplikasi | sesi Discord (token), kecuali `/api/auth/config` yang publik |
| `/api/gateway/v1/*` | aplikasi (API key user) | `Authorization: Bearer pb_...` |
| `/api?url=` | proxy CORS untuk provider | hanya target HTTPS publik (jaringan internal/metadata ditolak) |

### AI Server Manager (llama.cpp / tanpa Python)

Cara paling sederhana: **jalanin llama.cpp langsung** — binary-nya sudah ada di
`server/llama/` dan modelnya di `server/llama/model-ai/`.

```bash
# Windows
$env:PB_SECRET = "kuncimu"
.\server\start-llama.ps1

# Linux
PB_SECRET="kuncimu" ./server/start-llama.sh
```

Atau manual:

```bash
cd server/llama/model-ai
../llama-server -m qwen2.5-coder-1.5b-instruct-q4_k_m.gguf \
    --host 0.0.0.0 --port 8080 --api-key "kuncimu" -c 4096
```

Lalu di dashboard admin cukup isi:

| Kolom | Isi |
| --- | --- |
| **IP / host VPS** | `203.0.113.10` (atau `127.0.0.1` untuk lokal) |
| **Port /manager** | `8080` — port **AI server** (Worker coba `/manager` dulu, kalau tidak ada langsung pakai AI server di port yang sama) |
| **Secret key** | sama dengan `--api-key` di atas |

Worker membaca daftar model **yang aktif** dari
`GET http://IP:port/v1/models` (header `X-Secret-Key` + `Authorization:
Bearer`), jadi **tidak butuh daemon Python sama sekali** — dan kalau tool
Python `server/manager.py` dipakai,(fitur start/stop + statistik per VPS),
dashboard tetap bisa memakai **IP + port + secret** yang sama.

> Untuk memakai fitur start/stop + statistik CPU/RAM di dashboard, jalankan
> tool Python `server/manager.py` (lihat [`server/README.md`](server/README.md))
> — dia serve endpoint `/manager` di port sendiri.

Request dari web client selalu membawa header `X-Secret-Key` (atau
`Authorization: Bearer`), jadi server AI hanya menerima request yang memang
diotorisasi — tanpa secret, request tidak dikirim sama sekali.

Di aplikasi, provider **Local AI** memakai model dari dashboard (tab
**Model List**) dan request-nya lewat gateway memakai API key user.

### Web admin & domain

- Dashboard admin privat: **https://piercingblow.ai.id/admin/** (tidak
  ditautkan dari app).
- `www.piercingblow.ai.id` **tidak punya record DNS** — selalu pakai apex
  `piercingblow.ai.id`.
- API backend (`/api/admin/*`, `/api/auth/*`, `/api/bot/*`, `/api/gateway/*`)
  hidup di Cloudflare Worker; situsnya di Vercel. Supaya tidak ketelan rewrite
  `"/api/(.*)"` (yang bikin error `Missing target URL in query parameter
  "url"`), repo ini sudah punya `web/api/worker.js` sebagai forwarder ke
  Worker — set env `WORKER_URL` di project Vercel, atau pasang route Worker
  `piercingblow.ai.id/api*` di Cloudflare. Detailnya di
  [`proxy/README.md`](proxy/README.md).

### Cross-Platform Abstraction

Local inference is conditionally compiled:

- **Android** → `inference_android.dart` (full llama.cpp engine)
- **Web** → `inference_stub.dart` (cloud-only, local coming soon)
- **iOS** → `inference_android.dart` (full llama.cpp engine via Metal GPU)

The `InferenceService` exposes `supportsLocalInference` so the UI can hide local-model UI on unsupported platforms.

---

## Supported Platforms

| Platform | Local Inference | Cloud APIs | Notes                           |
| -------- | --------------- | ---------- | ------------------------------- |
| Android  | ✅ Yes          | ✅ Yes     | CPU offload via NEON; minSdk 28 |
| iOS      | ✅ Yes          | ✅ Yes     | Metal GPU acceleration          |
| Web      | ❌ No           | ✅ Yes     | Cloud-only (local coming soon)  |

### iOS / iPad (Installation via AltServer)
The iOS/iPad release is distributed as a sideloadable IPA file. Due to the RAM requirements for local models, iPad is the recommended iOS target, but it can be installed on iPhones.

Here is how you can install the app using AltStore and AltServer:

**Prerequisites:**
* Ensure **AltServer** is installed and running on your Mac or Windows PC.
* Your iOS device must be connected to the same Wi-Fi network as your computer, or connected directly via a USB cable.
* You must have **AltStore** successfully installed on your iOS device.

**Installation Steps:**
1. **Download the IPA:** Go to the [Releases](https://github.com/orailnoor/cross-platform-llm-client/releases) page on your iOS device (using Safari) and download the latest `PrivateLM-iOS.zip` package, extract it to get the `.ipa` file.
2. **Open in AltStore:**
   * Locate the extracted `.ipa` file in your device's "Files" app.
   * Tap the **Share** button and select **AltStore** from the list of apps.
   * *Alternatively*, you can open the AltStore app, go to the **My Apps** tab, tap the **"+" (plus)** icon in the top-left corner, and select the downloaded IPA file.
3. **Install:** AltStore will begin installing the app. You may be prompted to enter your Apple ID credentials if this is your first time.
4. **Enable Developer Mode:** On iOS 16 and later, ensure "Developer Mode" is enabled in your device's Settings (`Settings > Privacy & Security > Developer Mode`) to launch the sideloaded app.
5. **Launch:** Once installation is finished, PrivateLM will appear in the **My Apps** tab in AltStore and on your device's home screen!

*Note: Sideloaded apps via AltStore expire after 7 days, but AltStore will attempt to automatically refresh them in the background when connected to the same Wi-Fi as your computer running AltServer.*

---

## Build Configuration

### Prerequisites

- Flutter SDK >=3.3.0
- Android SDK (API 26+)
- JDK 17
- NDK (bundled with Android SDK)
- Node.js (untuk Worker & dev server)

### Android

```bash
flutter pub get
flutter build apk --debug
```

Release APKs require a stable signing key. Copy
`android/key.properties.example` to `android/key.properties`, fill in the
keystore values, and keep both the key and its backup. Android accepts an APK
upgrade only when it is signed with the same key as the installed APK.

```bash
cp android/key.properties.example android/key.properties
flutter build apk --release --split-per-abi
```

Never rotate the signing key between GitHub releases. The per-ABI APKs must
also keep increasing the build number in `pubspec.yaml`.

### iOS

```bash
flutter pub get
cd ios
pod install
flutter build ios
```

### Web

```bash
flutter pub get
flutter build web --release
```

---

## License

MIT — see [LICENSE](./LICENSE) for details.
