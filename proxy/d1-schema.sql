-- Penyimpanan state PiercingBlow (pengganti KV, kuota tulis jauh lebih besar).
-- Satu baris per key, kompatibel dengan pola get/put/list KV yang dipakai worker.
CREATE TABLE IF NOT EXISTS kv_store (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL,
  expiresAt INTEGER
);
CREATE INDEX IF NOT EXISTS idx_kv_store_expiry ON kv_store(expiresAt);
