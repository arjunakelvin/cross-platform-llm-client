/// Perhitungan context window yang dipakai chat (web & semua platform).
///
/// Semua fungsi di sini murni (tanpa I/O) supaya bisa diuji langsung dan
/// dipakai bersama oleh controller, view, dan test.
library;

/// Perkiraan token dari jumlah karakter.
///
/// Model modern rata-rata ≈4 karakter per token untuk teks campuran
/// (Inggris + Indonesia). Dibulatkan ke atas dan ditambah sedikit ruang
/// untuk overhead format chat.
int estimateTokensFromChars(int chars, {int overhead = 0}) {
  if (chars <= 0) return overhead <= 0 ? 0 : overhead;
  return (chars / 4).ceil() + 4 + overhead;
}

/// Perkiraan token satu percakapan: system prompt + pesan + pesan baru.
///
/// [messageChars] berisi panjang konten tiap pesan yang dikirim ke model
/// (user/assistant), bukan seluruh riwayat UI (system marker ikut dihitung).
int estimateConversationTokens({
  required int systemChars,
  required Iterable<int> messageChars,
  int pendingChars = 0,
}) {
  var chars = systemChars < 0 ? 0 : systemChars;
  chars += pendingChars < 0 ? 0 : pendingChars;
  var overhead = 0;
  for (final length in messageChars) {
    if (length <= 0) continue;
    chars += length + 8;
    overhead += 4; // role/format per pesan
  }
  return estimateTokensFromChars(chars, overhead: overhead);
}

/// Bagian context window yang boleh dipakai percakapan, menyisakan ruang
/// untuk jawaban model. Contoh: context 8k → jawaban boleh ~2k → chat 6k.
int usableContextTokens(int modelContext, {int? reserveForReply}) {
  if (modelContext <= 0) return 0;
  final reserve = reserveForReply ??
      (modelContext ~/ 4).clamp(512, 8192).toInt();
  final usable = modelContext - reserve;
  return usable < modelContext ~/ 2 ? (modelContext * 3) ~/ 4 : usable;
}

/// Rasio pemakaian 0..1 (0 kalau ukuran context tidak diketahui).
double contextUsageRatio(int usedTokens, int windowSize) {
  if (windowSize <= 0) return 0;
  if (usedTokens <= 0) return 0;
  final ratio = usedTokens / windowSize;
  return ratio.isNaN ? 0 : ratio.clamp(0.0, 1.0).toDouble();
}

/// True kalau percakapan sudah harus diringkas sebelum request berikutnya.
///
/// Ambang default 0.85: cukup awal agar request berikutnya tidak ditolak
/// gateway karena "context penuh", tapi tidak terlalu agresif.
bool shouldCompactContext(
  int usedTokens,
  int windowSize, {
  double threshold = 0.85,
}) {
  if (windowSize <= 0) return false;
  final usable = usableContextTokens(windowSize);
  if (usable <= 0) return false;
  return usedTokens >= usable * threshold;
}

/// Ringkasan pemakaian context window untuk ditampilkan di UI.
class ContextUsage {
  const ContextUsage({
    required this.used,
    required this.window,
  });

  /// Perkiraan token terpakai oleh percakapan saat ini.
  final int used;

  /// Ukuran context window model aktif (token).
  final int window;

  /// 0..1, untuk progress bar.
  double get pct => contextUsageRatio(used, window);

  /// Sisa token yang masih bisa dipakai.
  int get remaining => window <= 0 ? 0 : (window - used).clamp(0, window);

  /// Ambang "hampir penuh" — UI memberi warna peringatan.
  bool get nearLimit => pct >= 0.75;

  /// True kalau request berikutnya sebaiknya dikompaksi dulu.
  bool get shouldCompact => shouldCompactContext(used, window);

  /// Teks ringkas, contoh: "6.2K / 128K".
  String get label => '${_fmtTokens(used)} / ${_fmtTokens(window)}';

  static String _fmtTokens(int v) {
    if (v >= 1000000) {
      final m = v / 1000000;
      return '${m == m.roundToDouble() ? m.toStringAsFixed(0) : m.toStringAsFixed(1)}M';
    }
    if (v >= 1000) {
      final k = v / 1000;
      return '${k == k.roundToDouble() ? k.toStringAsFixed(0) : k.toStringAsFixed(1)}K';
    }
    return '$v';
  }
}

/// Penanda pesan sistem hasil kompaksi context. Pesan lama diganti pesan
/// sistem berisi ringkasan dengan prefix ini, dan UI menampilkannya sebagai
/// kartu "session compacted" (bukan bubble chat biasa).
const String contextCompactMarker = '------------session complicat-------------';

/// Satu pesan ringkas untuk bahan kompaksi context.
typedef CompactSource = ({String role, String content});

/// Bangun ringkasan context dari pesan-pesan lama.
///
/// Aturan sama seperti opencode: yang disimpan hanya inti percakapan
/// (peran + potongan isi), bukan seluruh riwayat. Ringkasan kompaksi
/// sebelumnya ikut dibawa, bukan disalin mentah-mentah.
String buildCompactSummary({
  required Iterable<CompactSource> messages,
  required String reason,
  int maxChars = 3500,
  int perMessageChars = 240,
}) {
  final buffer = StringBuffer()
    ..writeln('ringkasan percakapan sebelumnya ($reason):')
    ..writeln('topik & keputusan penting:');
  for (final message in messages) {
    if (message.role == 'system') {
      if (!message.content.startsWith(contextCompactMarker)) continue;
      final carried =
          message.content.substring(contextCompactMarker.length).trim();
      if (carried.isEmpty) continue;
      buffer.writeln('- ringkasan sebelumnya: $carried');
      continue;
    }
    if (message.role != 'user' && message.role != 'assistant') continue;
    final text = message.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) continue;
    final cut = text.length > perMessageChars
        ? '${text.substring(0, perMessageChars)}…'
        : text;
    buffer.writeln('- ${message.role}: $cut');
  }
  final summary = buffer.toString();
  if (summary.length <= maxChars) return summary;
  return '${summary.substring(0, maxChars)}\n… (diringkas)';
}

/// Pesan yang dipertahankan setelah kompaksi (N pesan terakhir agar alur
/// chat tidak putus).
int compactKeepCount(int totalMessages, {int keep = 2}) =>
    totalMessages > keep * 2 ? keep : totalMessages;

/// Ukuran context default untuk provider API luar yang tidak punya entri
/// di dashboard admin. 0 = tidak diketahui (jangan mengompaksi otomatis).
int defaultContextForProvider(String provider) {
  switch (provider.trim().toLowerCase()) {
    case 'openai':
    case 'anthropic':
    case 'google':
    case 'openrouter':
    case 'deepseek':
    case 'kimi':
    case 'nvidia':
    // Gateway "Local AI" tanpa model terpilih: model di dashboard umumnya
    // ≥128k. Gateway tetap menolak prompt di atas context asli (413), dan
    // jalur error itu sudah memicu kompaksi otomatis.
    case 'local':
      return 128000;
    case 'custom':
      return 32768;
    default:
      return 0;
  }
}
