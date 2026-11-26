import 'dart:convert';

import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import '../core/api_origin.dart';
import '../core/constants.dart';
import 'discord_service.dart';
import 'secure_key_store.dart';

/// Hasil pencarian web untuk dipakai AI sebagai sumber saat menjawab.
class WebSearchResult {
  const WebSearchResult({
    required this.title,
    required this.url,
    required this.snippet,
    this.credibility = 'menengah',
  });

  final String title;
  final String url;
  final String snippet;

  /// 'tinggi' / 'menengah' dari worker — dipakai model untuk memilih info
  /// yang paling akurat saat menyusun jawaban.
  final String credibility;
}

/// Hasil endpoint universal `/api/v1/search` (query bersih + fallback).
class UniversalWebSearchResult {
  const UniversalWebSearchResult({
    required this.results,
    required this.executedQuery,
    this.isFallback = false,
    this.empty = false,
  });

  final List<WebSearchResult> results;
  final String executedQuery;
  final bool isFallback;
  final bool empty;
}

/// Pencarian web lewat worker. Endpoint utama `POST /api/v1/search`
/// (sanitizer + NVD + fallback + konten ≤600 char). Endpoint lama
/// `GET /api/search` tetap dipakai sebagai fallback bila token/absen atau
/// endpoint baru gagal — alur chat tidak boleh terputus.
class WebSearchService extends GetxService {
  String get _apiBase => '${resolveApiOrigin()}/api';

  /// Cache lokal 10 menit: permintaan lanjutan dengan query sama tidak
  /// mengulang request (lebih stabil & hemat kuota).
  final _cache = <String, _CachedSearch>{};

  void _remember(String key, UniversalWebSearchResult value) {
    _cache[key] = _CachedSearch(value, DateTime.now());
    if (_cache.length > 30) _cache.remove(_cache.keys.first);
  }

  UniversalWebSearchResult? _recall(String key) {
    final hit = _cache[key];
    if (hit == null) return null;
    if (DateTime.now().difference(hit.at) > const Duration(minutes: 10)) {
      _cache.remove(key);
      return null;
    }
    return hit.result;
  }

  String _bearer() {
    try {
      if (Get.isRegistered<DiscordService>()) {
        final token = Get.find<DiscordService>().sessionToken.trim();
        if (token.isNotEmpty) return token;
      }
    } catch (_) {}
    try {
      return SecureKeyStore().read(AppConstants.keyUserApiKey).trim();
    } catch (_) {
      return '';
    }
  }

  Future<UniversalWebSearchResult> searchUniversal(
    String query, {
    int maxResults = 4,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      return const UniversalWebSearchResult(
        results: [], executedQuery: '', empty: true,
      );
    }
    final cacheKey = '${q.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}|$maxResults';
    final cached = _recall(cacheKey);
    if (cached != null) return cached;
    final token = _bearer();
    if (token.isEmpty) {
      final legacy = await search(q, maxResults: maxResults);
      final result = UniversalWebSearchResult(
        results: legacy,
        executedQuery: q,
        empty: legacy.isEmpty,
      );
      if (legacy.isNotEmpty) _remember(cacheKey, result);
      return result;
    }
    try {
      final res = await http
          .post(
            Uri.parse('$_apiBase/grounding'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'query': q,
              'max_results': maxResults,
              'search_depth': 'basic',
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final sources = (data['sources'] as List? ?? const []);
        final results = <WebSearchResult>[];
        for (final item in sources) {
          if (item is! Map) continue;
          final title = (item['title'] ?? '').toString().trim();
          final url = (item['url'] ?? '').toString().trim();
          if (title.isEmpty || url.isEmpty) continue;
          results.add(WebSearchResult(
            title: title,
            url: url,
            snippet: (item['content'] ?? item['snippet'] ?? '')
                .toString()
                .trim(),
            credibility: (item['credibility'] ?? 'menengah').toString(),
          ));
        }
        final result = UniversalWebSearchResult(
          results: results,
          executedQuery: (data['executed_query'] ?? q).toString(),
          isFallback: data['is_fallback'] == true,
          empty: results.isEmpty,
        );
        if (results.isNotEmpty) _remember(cacheKey, result);
        return result;
      }
    } catch (_) {
      // Timeout/gagal → pakai jalur lama supaya jawaban tetap tersusun.
    }
    final legacy = await search(q, maxResults: maxResults);
    return UniversalWebSearchResult(
      results: legacy,
      executedQuery: q,
      empty: legacy.isEmpty,
    );
  }

  /// Endpoint lama (cache DDG + Wikipedia) — fallback.
  Future<List<WebSearchResult>> search(String query,
      {int maxResults = 6}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    try {
      final res = await http
          .get(
            Uri.parse(
                '$_apiBase/search?q=${Uri.encodeQueryComponent(q)}'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 8));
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

  /// Konteks untuk model: sumber diberi nomor supaya bisa dikutip [1], [2].
  String formatContext(String query, List<WebSearchResult> results) {
    final sb = StringBuffer()
      ..writeln('PENTING — kamu membutuhkan data dari web. Gunakan HANYA '
          'sumber berikut (sumber yang paling baru diutamakan):')
      ..writeln('Pertanyaan: $query')
      ..writeln();
    for (var i = 0; i < results.length; i++) {
      final r = results[i];
      sb.writeln('[${i + 1}] ${r.title} (kredibilitas: ${r.credibility})');
      sb.writeln('    URL: ${r.url}');
      if (r.snippet.isNotEmpty) {
        sb.writeln('    Ringkasan: ${r.snippet}');
      }
      sb.writeln();
    }
    sb.writeln('TUGAS: Gunakan SEMUA sumber yang relevan (jangan hanya 2-3) '
        'dan sajikan jawaban yang LENGKAP, Terstruktur, dan mudah dipahami:');
    sb.writeln('1) Ringkasan / jawaban langsung di awal.');
    sb.writeln('2) Detail penting dalam poin-poin: fakta, angka, tanggal, '
        'versi, status, dan hal yang benar-benar dijelaskan tiap sumber.');
    sb.writeln('3) Analisis: bandingkan sumber, sebutkan informasi yang '
        'paling akurat & konsisten (utamakan kredibilitas tinggi dan '
        'terbaru) serta alasan singkat kenapa kamu memilihnya.');
    sb.writeln('4) Langkah/rekomendasi bila relevan, dan batasan informasi '
        'bila ada yang belum dipastikan.');
    sb.writeln('Sertakan kutipan [1], [2], dst. di akhir kalimat yang '
        'didukung sumber. DILARANG hanya memberi daftar link/angka atau '
        'jawaban super singkat. Kalau fakta tidak ada di sumber, katakan '
        'terus terang — jangan mengarang.');
    return sb.toString();
  }
}

class _CachedSearch {
  const _CachedSearch(this.result, this.at);
  final UniversalWebSearchResult result;
  final DateTime at;
}
