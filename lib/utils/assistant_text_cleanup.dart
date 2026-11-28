/// Pembersih teks jawaban AI dari artefak internal (web & desktop).
///
/// Model kadang menyisipkan format protocol/perfect-call ke jawaban akhir,
/// misalnya:
///
/// - `[[websearch: "volume air danau"]]` — directive pencarian web;
/// - `, ` — sisa format tool-call model berbasis XML;
/// - ` ` / ` ` — tag reasoning yang tidak seimbang.
///
/// Semua itu TIDAK boleh tampil di bubble chat / PDF / ekspor. Utilitas ini
/// dipakai sebelum teks disimpan ke [ChatMessage] maupun saat merender
/// pesan lama yang sudah tersimpan dengan artefak tersebut.
library;

/// Bersihkan directive web search (bisa di mana saja, boleh berkutip).
String stripWebSearchDirectives(String text) {
  var out = text.replaceAll(
    RegExp(r'\[\[websearch:\s*.*?\s*\]\]',
        caseSensitive: false, dotAll: true),
    '',
  );
  // Directive yang terpotong (max tokens / streaming) — buang sisanya,
  // termasuk bentuk setengah jadi seperti `[[web`, `[[websearch`, atau
  // `[[websearch: kueri` tanpa tanda tutup.
  out = out.replaceAll(
    RegExp(r'\[\[\s*web(?:search)?(?:\s*:[^\]\n]*)?\s*$',
        caseSensitive: false),
    '',
  );
  return out.trimRight();
}

/// True kalau jawaban praktisnya hanya kutipan/tautan, bukan teks jawaban.
bool isLinkOnlyAnswer(String text) {
  final stripped = text
      .replaceAll(RegExp(r'\[\d+\]\([^)]*\)'), '')
      .replaceAll(RegExp(r'\[\d+\]'), '')
      .replaceAll(RegExp(r'https?://\S+'), '');
  return stripped.replaceAll(RegExp(r'[\s.,;:•\-–—()]+'), '').length < 24;
}

/// Ambil SEMUA query web search dari teks (bisa beberapa directive dalam
/// satu jawaban / permintaan lanjutan). Urutan tetap dipertahankan.
List<String> extractWebSearchQueries(String text) {
  final found = <String>[];
  final full = RegExp(
    r'\[\[\s*websearch\s*:\s*(.*?)\s*\]\]',
    caseSensitive: false,
    dotAll: true,
  ).allMatches(text);
  for (final match in full) {
    final query = _cleanQuery(match.group(1) ?? '');
    if (query.isNotEmpty && !found.contains(query)) found.add(query);
  }
  // Directive terakhir bisa terpotong (stream habis) — tetap diproses.
  if (full.isEmpty || text.trim().endsWith(']]') == false) {
    final tail = RegExp(
      r'\[\[\s*websearch\s*:\s*(.+?)\s*$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    if (tail != null) {
      final query = _cleanQuery(tail.group(1) ?? '');
      if (query.isNotEmpty && !found.contains(query)) found.add(query);
    }
  }
  return found;
}

String _cleanQuery(String raw) {
  var query = raw.trim();
  if (query.startsWith('"') || query.startsWith("'")) {
    query = query.substring(1).trimLeft();
  }
  if (query.endsWith('"') || query.endsWith("'")) {
    query = query.substring(0, query.length - 1).trimRight();
  }
  return query;
}

/// Ambil query web search pertama dari teks. Mengembalikan `null` bila tidak
/// ada directive. Tanda kutip di sekitar query dibuang.
String? extractWebSearchQuery(String text) {
  final match = RegExp(
    r'\[\[websearch:\s*(.*?)\s*\]\]',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(text);
  var rawQuery = match?.group(1);
  // Model sering memotong directive di tengah (stream habis). Kalau kuerinya
  // sudah terbentuk, tetap pakai supaya pencarian tidak hilang.
  if (rawQuery == null) {
    final partial = RegExp(
      r'\[\[\s*websearch\s*:\s*(.+?)\s*$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(text);
    rawQuery = partial?.group(1);
  }
  if (rawQuery == null) return null;
  var query = rawQuery.trim();
  // Kutipan bisa terpotong (hanya di awal / hanya di akhir).
  if (query.startsWith('"') || query.startsWith("'")) {
    query = query.substring(1).trimLeft();
  }
  if (query.endsWith('"') || query.endsWith("'")) {
    query = query.substring(0, query.length - 1).trimRight();
  }
  return query.isEmpty ? null : query;
}

/// Buang sisa tag/format internal model dari teks jawaban.
String cleanAssistantText(String text) {
  var out = text;

  // Kombinasi paling sering bocor: `</parameter></think>`.
  out = out.replaceAll(
    RegExp(r'</\s*parameter\s*>\s*</\s*think\s*>',
        caseSensitive: false),
    '',
  );

  // Blok tool/function call yang tidak sengaja ikut ke jawaban.
  for (final tag in <String>['tool_call', 'tool_result', 'function_call']) {
    out = out.replaceAll(
      RegExp('<$tag[^>]*>.*?</$tag>', caseSensitive: false, dotAll: true),
      '',
    );
    out = out.replaceAll(
      RegExp(r'</?\s*' + tag + r'\s*>', caseSensitive: false),
      '',
    );
  }

  // Tag XML sisa dari format tool-call (Qwen, Llama, dll).
  out = out.replaceAll(
    RegExp(r'</?\s*parameter\s*>', caseSensitive: false),
    '',
  );

  // Directive web search — jangan pernah tampil di jawaban akhir.
  out = stripWebSearchDirectives(out);

  // Tag model lain yang sering menyisa.
  out = out
      .replaceAll('<|endoftext|>', '')
      .replaceAll('<|im_end|>', '')
      .replaceAll('<|im_start|>', '')
      .replaceAll('<|end|>', '');

  // `</think>` yatim (tanpa tag pembuka) — buang supaya tidak jadi artefak.
  if (!RegExp(r'<think', caseSensitive: false).hasMatch(out)) {
    out = out.replaceAll(
      RegExp(r'</\s*think\s*>', caseSensitive: false),
      '',
    );
  }

  // Artefak contoh format "Bold:" yang dikutip model dari instruksi.
  out = out.replaceAllMapped(
    RegExp(r'\*\*\s*Bold:\s*', caseSensitive: false), (_) => '**');
  out = out.replaceAllMapped(
    RegExp(r'(^|[\s(])Bold:\s*', caseSensitive: false),
    (m) => m.group(1) ?? '');

  return out.trimRight();
}

/// Ubah kutipan `[1]`, `[2]` menjadi tautan markdown ke URL sumber.
///
/// Dipakai supaya tiap kalimat yang merujuk sumber bisa diklik (gaya Gemini).
/// Kutipan yang sudah berbentuk `[1](url)` tidak diubah ulang.
String attachCitationLinks(String text, List<String> urls) {
  if (urls.isEmpty) return text;
  return text.replaceAllMapped(RegExp(r'\[(\d+)\]'), (match) {
    final raw = match.group(1) ?? '';
    final index = int.tryParse(raw);
    if (index == null || index < 1 || index > urls.length) {
      return match.group(0) ?? '';
    }
    final end = match.end;
    if (end < text.length && text[end] == '(') return match.group(0) ?? '';
    final url = urls[index - 1].trim();
    if (url.isEmpty) return match.group(0) ?? '';
    // Tampilkan nama domain + tautan, bukan angka [1] yang membingungkan.
    final domain = sourceDomain(url);
    return '[${domain.isEmpty ? url : domain}]($url)';
  });
}

/// Domain singkat untuk chip sumber (tanpa `www.`).
String sourceDomain(String url) {
  final uri = Uri.tryParse(url);
  var host = uri?.host ?? '';
  if (host.startsWith('www.')) host = host.substring(4);
  return host.isEmpty ? url : host;
}
