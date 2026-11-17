// Ekstrak SVG dari jawaban AI — supaya model teks yang menulis SVG
// (penolakan "tidak ada modul rendering") tetap menghasilkan gambar di chat.
library;

import 'package:xml/xml.dart' as xml;

/// Ekstrak blok SVG dari teks jawaban model.
///
/// Urutan pencarian:
/// 1. Blok kode berbahasa svg/xml/html yang berisi `<svg … </svg>`.
/// 2. Tag `<svg>…</svg>` mentah langsung di teks.
///
/// Mengembalikan `null` kalau tidak ada (atau SVG tidak valid XML).
String? extractSvg(String content) {
  if (!content.contains('<svg')) return null;

  // 1) Fenced code block: ```svg / ```xml / ```html (opsional body apa pun).
  final fenced = RegExp(r'```([a-zA-Z]*)\s*\n([\s\S]*?)```');
  for (final match in fenced.allMatches(content)) {
    final body = match.group(2) ?? '';
    final svg = _firstSvg(body);
    if (svg != null) return svg;
  }

  // 2) Tag mentah di teks.
  return _firstSvg(content);
}

/// Ambil `<svg>…</svg>` pertama dari [text]; validasi XML.
String? _firstSvg(String text) {
  final start = text.indexOf('<svg');
  if (start < 0) return null;
  final end = text.indexOf('</svg>', start);
  if (end < 0) return null;
  final candidate = text.substring(start, end + '</svg>'.length).trim();
  try {
    final doc = xml.XmlDocument.parse(candidate);
    if (doc.rootElement.name.local != 'svg') return null;
    return candidate;
  } catch (_) {
    return null;
  }
}
