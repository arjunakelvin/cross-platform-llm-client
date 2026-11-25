import 'dart:convert';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../core/api_origin.dart';

/// Hasil pencarian web untuk dipakai AI sebagai sumber saat menjawab.
class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
  });

  final String title;
  final String url;
  final String snippet;
}

/// Pencarian web lewat worker (Bing di-scrape server-side). Dipakai saat
/// model membutuhkan data terkini — tanpa API key, hasil di-cache di KV.
class WebSearchService extends GetxService {
  String get _apiBase => '${resolveApiOrigin()}/api';

  Future<List<WebSearchResult>> search(String query, {int maxResults = 6}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final res = await http
          .get(
            Uri.parse('$_apiBase/search?q=${Uri.encodeQueryComponent(q)}'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return const [];
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final results = <WebSearchResult>[];
      for (final item in (body['results'] as List? ?? const [])) {
        if (item is! Map) continue;
        final title = (item['title'] ?? '').toString().trim();
        final url = (item['url'] ?? '').toString().trim();
        if (title.isEmpty || url.isEmpty) continue;
        results.add(WebSearchResult(
          title: title,
          url: url,
          snippet: (item['snippet'] ?? '').toString().trim(),
        ));
        if (results.length >= maxResults) break;
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  /// Bangun konteks untuk model: format sumber supaya bisa dikutip [1], [2], dst.
  String formatContext(String query, List<WebSearchResult> results) {
    final sb = StringBuffer()
      ..writeln('PENTING — kamu membutuhkan data dari web. Gunakan HANYA '
          'sumber berikut (sumber yang paling baru diutamakan):')
      ..writeln('Pertanyaan: $query')
      ..writeln();
    for (var i = 0; i < results.length; i++) {
      final r = results[i];
      sb.writeln('[${i + 1}] ${r.title}');
      sb.writeln('    URL: ${r.url}');
      if (r.snippet.isNotEmpty) {
        sb.writeln('    Ringkasan: ${r.snippet}');
      }
      sb.writeln();
    }
    sb.writeln('TUGAS: Jawab pertanyaan user dengan penjelasan yang nyata '
        '(minimal 2 paragraf ringkas, bukan sekadar daftar tautan). Gunakan '
        'informasi dari sumber di atas, lalu sisipkan kutipan [1], [2], '
        'dan seterusnya di akhir kalimat yang bersangkutan.');
    sb.writeln('DILARANG: hanya menuliskan daftar link, hanya menulis angka '
        '[1]/[2], atau mengulang daftar sumber tanpa menjawab pertanyaan.');
    return sb.toString();
  }
}
