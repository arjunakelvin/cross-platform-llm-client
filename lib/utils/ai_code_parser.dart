/// Parser blok kode pada jawaban AI.
///
/// Aturan yang dijanjikan ke model di system prompt: tiga blok terpisah
/// (```html, ```css, ```js). Parser harus aman saat streaming — saat tag
/// penutup belum datang, blok dianggap belum valid dan diabaikan, bukan
/// melempar error atau menampilkan kode setengah jadi sebagai hasil final.
class AiCodeBlock {
  const AiCodeBlock({required this.language, required this.code});

  /// `html`, `css`, atau `js`.
  final String language;
  final String code;
}

class AiCodeResult {
  const AiCodeResult({
    this.html = '',
    this.css = '',
    this.js = '',
    this.languages = const <String>[],
    this.incomplete = false,
  });

  final String html;
  final String css;
  final String js;

  /// Urutan bahasa yang punya blok valid (badge di kartu AI).
  final List<String> languages;

  /// Ada fence yang dibuka tapi belum ditutup (streaming masih berjalan).
  final bool incomplete;

  bool get hasAny =>
      html.trim().isNotEmpty || css.trim().isNotEmpty || js.trim().isNotEmpty;

  AiCodeResult mergeWith(AiCodeResult other) {
    String pick(String a, String b) => b.trim().isNotEmpty ? b : a;
    final langs = <String>[...languages];
    for (final l in other.languages) {
      if (!langs.contains(l)) langs.add(l);
    }
    return AiCodeResult(
      html: pick(html, other.html),
      css: pick(css, other.css),
      js: pick(js, other.js),
      languages: langs,
      incomplete: other.incomplete,
    );
  }
}

class AiCodeParser {
  AiCodeParser._();

  static final RegExp _fence = RegExp(r'^\s*```+\s*([A-Za-z0-9#+_.\-]*)\s*$');

  /// "Kepala" struktural sebuah baris: bagian sebelum `{`, `<`, `(`, `=`, `:`.
  /// Dipakai untuk mengenali bahwa dua baris adalah versi lama/baru dari
  /// deklarasi yang sama (mis. `. kartu { color:red }` vs `.kartu { color:blue }`).
  static String _lineHead(String line) {
    final trimmed = line.trimLeft();
    final tag = RegExp(r'^<\s*/?\s*([A-Za-z][\w:-]*)').firstMatch(trimmed);
    if (tag != null) return '<${tag.group(1)}';
    final match = RegExp(r'[{<(=:]').firstMatch(trimmed);
    final head = match == null ? trimmed : trimmed.substring(0, match.start);
    return head.trim();
  }

  static bool _similarLine(String a, String b) {
    final ta = a.trim();
    final tb = b.trim();
    if (ta == tb) return true;
    if (ta.isEmpty || tb.isEmpty) return false;
    final ha = _lineHead(ta);
    return ha.isNotEmpty && ha == _lineHead(tb);
  }

  /// Gabung dua blok kode yang mewakili file yang sama.
  ///
  /// Blok yang benar-benar berbeda (mis. `let a` vs `let b`) tetap ditambahkan.
  /// Bila ada baris yang saling cocok, ini revisi/kelanjutan → patch inkremental.
  static String mergeBlocks(String base, String incoming) {
    if (base.trim().isEmpty) return incoming;
    if (incoming.trim().isEmpty) return base;
    if (base.contains(incoming.trim()) || incoming.contains(base.trim())) {
      return base.length >= incoming.length ? base : incoming;
    }
    final oldLines = base.split('\n');
    final newLines = incoming.trimRight().split('\n');
    for (final b in oldLines) {
      for (final n in newLines) {
        if (_similarLine(b, n)) return mergeFragments(base, incoming);
      }
    }
    return '$base\n\n$incoming';
  }

  /// Patch file lama [base] dengan potongan [incoming].
  ///
  /// Model biasanya tidak menulis ulang seluruh file — ia hanya mengirim
  /// bagian yang diperbaiki (misal 24 baris dari tengah file). Karena itu
  /// posisi potongan dicari di file lama memakai kecocokan baris (persis atau
  /// struktural). Bagian di luar potongan dipertahankan apa adanya; hanya
  /// baris di dalam potongan yang diganti/ditambah.
  static String mergeFragments(String base, String incoming) {
    final next = incoming.trimRight();
    if (next.isEmpty) return base;
    if (base.trim().isEmpty) return next;

    final oldLines = base.split('\n');
    final newLines = next.split('\n');

    var bestStart = 0;
    var bestScore = -1;
    for (var start = 0; start < oldLines.length; start++) {
      var score = 0;
      final count = oldLines.length - start < newLines.length
          ? oldLines.length - start
          : newLines.length;
      for (var k = 0; k < count; k++) {
        if (_similarLine(oldLines[start + k], newLines[k])) score++;
      }
      if (score > bestScore) {
        bestScore = score;
        bestStart = start;
      }
    }

    // Tidak ada konteks yang cocok. File CSS/JS satu baris yang isinya
    // diganti seluruhnya dianggap rewrite, bukan penambahan.
    if (bestScore <= 0) {
      final singleRule = oldLines.length <= 2 &&
          newLines.length <= 2 &&
          base.contains('{') &&
          next.contains('{');
      return singleRule ? next : '$base\n$next';
    }

    final merged = <String>[...oldLines.take(bestStart)];
    for (var k = 0; k < newLines.length; k++) {
      final index = bestStart + k;
      if (index < oldLines.length && oldLines[index] == newLines[k]) {
        merged.add(oldLines[index]); // baris sama → biarkan yang lama
      } else {
        merged.add(newLines[k]); // baris diperbaiki atau ditambah
      }
    }
    merged.addAll(oldLines.skip(bestStart + newLines.length));
    return merged.join('\n');
  }

  /// Bahasa fence yang dipetakan ke slot editor. Selain ini diabaikan.
  static String? normalizeLanguage(String raw) {
    switch (raw.toLowerCase().trim()) {
      case 'html':
      case 'htm':
      case 'xhtml':
        return 'html';
      case 'css':
      case 'scss':
      case 'less':
        return 'css';
      case 'js':
      case 'javascript':
      case 'mjs':
      case 'cjs':
      case 'jsx':
      case 'node':
        return 'js';
      default:
        return null;
    }
  }

  /// Ambil blok valid dari [text]. Tidak pernah melempar error.
  static AiCodeResult parse(String text) {
    if (text.trim().isEmpty) return const AiCodeResult();
    final chunks = <String, List<String>>{
      'html': <String>[],
      'css': <String>[],
      'js': <String>[],
    };
    final buffer = StringBuffer();
    String? current;
    var inside = false;
    var incomplete = false;

    for (final line in text.split('\n')) {
      final match = _fence.firstMatch(line);
      if (match != null) {
        final lang = normalizeLanguage(match.group(1) ?? '');
        if (!inside) {
          inside = true;
          current = lang; // null = fence tanpa bahasa (mis. shell) → abaikan
          buffer.clear();
        } else {
          // Fence penutup. Hanya fence dengan bahasa yang dikenal yang
          // disimpan; fence lain tetap ditutup agar isi setelahnya terbaca.
          if (current != null) {
            chunks[current]!.add(_trimBlock(buffer.toString()));
          }
          inside = false;
          current = null;
          buffer.clear();
        }
        continue;
      }
      if (inside) buffer.writeln(line);
    }
    if (inside) incomplete = true;

    String join(String key) {
      var result = '';
      for (final block in chunks[key]!) {
        if (block.trim().isEmpty) continue;
        result = result.isEmpty
            ? block
            : mergeBlocks(result, block);
      }
      return result;
    }
    final html = join('html');
    final css = join('css');
    final js = join('js');
    final languages = <String>[
      if (html.isNotEmpty) 'html',
      if (css.isNotEmpty) 'css',
      if (js.isNotEmpty) 'js',
    ];
    return AiCodeResult(
      html: html,
      css: css,
      js: js,
      languages: languages,
      incomplete: incomplete,
    );
  }

  static String _trimBlock(String raw) {
    var out = raw;
    while (out.endsWith('\n') || out.endsWith('\r')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  /// Tandai apakah teks punya awalan fence (dipakai untuk tombol View yang
  /// baru aktif setelah ada blok valid).
  static bool looksLikeCodedAnswer(String text) {
    for (final line in text.split('\n')) {
      final m = _fence.firstMatch(line);
      if (m != null && normalizeLanguage(m.group(1) ?? '') != null) return true;
    }
    return false;
  }

  /// Susun dokumen preview dari tiga bagian.
  ///
  /// [headScript] dipakai untuk jembatan console (`console.log` →
  /// panel mini). Kalau [html] sudah berupa dokumen lengkap, CSS/JS
  /// disisipkan ke posisi yang benar agar tidak menimpa isi halaman.
  static String composeDocument({
    required String html,
    required String css,
    required String js,
    String headScript = '',
  }) {
    final styleTag =
        css.trim().isEmpty ? '' : '<style>\n${css.trim()}\n</style>';
    final scriptTag =
        js.trim().isEmpty ? '' : '<script>\n${js.trim()}\n</script>';
    final bridgeTag = headScript.trim().isEmpty
        ? ''
        : '<script>\n${headScript.trim()}\n</script>';
    final headParts = <String>[
      if (bridgeTag.isNotEmpty) bridgeTag,
      if (styleTag.isNotEmpty) styleTag,
    ];
    final head = headParts.join('\n');
    final source = html.trim();

    if (source.isEmpty) {
      return '<!DOCTYPE html>\n<html>\n<head>\n$head\n</head>\n'
          '<body>\n$scriptTag\n</body>\n</html>';
    }

    final lower = source.toLowerCase();
    if (!lower.contains('<html')) {
      return '<!DOCTYPE html>\n<html>\n<head>\n$head\n</head>\n'
          '<body>\n$source\n$scriptTag\n</body>\n</html>';
    }

    var doc = source;
    if (head.isNotEmpty) {
      doc = _insertBefore(doc, '</head>', head) ??
          _insertAfter(doc, '<head>', head) ??
          _insertBefore(doc, '<body', head) ??
          doc;
    }
    if (scriptTag.isNotEmpty) {
      doc = _insertBefore(doc, '</body>', scriptTag) ??
          _appendBeforeLastTag(doc, '</html>', scriptTag) ??
          '$doc\n$scriptTag';
    }
    return doc;
  }

  static String? _insertBefore(String doc, String marker, String value) {
    final index = doc.toLowerCase().indexOf(marker.toLowerCase());
    if (index < 0) return null;
    return '${doc.substring(0, index)}$value\n${doc.substring(index)}';
  }

  static String? _insertAfter(String doc, String marker, String value) {
    final index = doc.toLowerCase().indexOf(marker.toLowerCase());
    if (index < 0) return null;
    final end = doc.indexOf('>', index);
    if (end < 0) return null;
    return '${doc.substring(0, end + 1)}\n$value${doc.substring(end + 1)}';
  }

  static String? _appendBeforeLastTag(String doc, String marker, String value) {
    final index = doc.toLowerCase().lastIndexOf(marker.toLowerCase());
    if (index < 0) return null;
    return '${doc.substring(0, index)}$value\n${doc.substring(index)}';
  }
}

/// JS yang disuntikkan ke iframe preview: teruskan console & error ke panel
/// mini di Flutter lewat `postMessage`.
const String previewConsoleBridge = r'''
(function () {
  function stringify(value) {
    try {
      if (typeof value === 'string') return value;
      if (value instanceof Error) return value.message;
      return JSON.stringify(value);
    } catch (e) {
      return String(value);
    }
  }
  function send(level, args) {
    try {
      parent.postMessage({
        pbConsole: true,
        level: level,
        text: Array.prototype.map.call(args, stringify).join(' ')
      }, '*');
    } catch (e) {}
  }
  ['log', 'info', 'warn', 'error'].forEach(function (level) {
    var original = console[level];
    console[level] = function () {
      send(level, arguments);
      try { if (original) original.apply(console, arguments); } catch (e) {}
    };
  });
  window.addEventListener('error', function (event) {
    var where = event.lineno ? ' (baris ' + event.lineno + ')' : '';
    send('error', [(event.message || 'Error') + where]);
  });
  window.addEventListener('unhandledrejection', function (event) {
    var reason = event.reason;
    send('error', ['Promise ditolak: ' + stringify(reason)]);
  });
})();
''';
