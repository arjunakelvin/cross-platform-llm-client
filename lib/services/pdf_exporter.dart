// Ekspor jawaban AI menjadi berkas PDF sederhana.
//
// Pembuatan PDF dilakukan oleh penulis PDF native (format teks bergantung
// font core Helvetica) tanpa library pihak ketiga — syncfusion tidak
// mendukung web dengan baik, sehingga pembuatan PDF sempat gagal di browser.
// Penulis native ini jalan di web maupun perangkat.

import 'dart:typed_data';

import 'pdf_save.dart';

/// Ukuran halaman PDF (A4) dalam poin.
const double _pdfPageWidth = 595.28;
const double _pdfPageHeight = 841.89;
const double _pdfMargin = 38;

/// Baris teks dengan font/spesifikasi sendiri.
class _PdfLine {
  _PdfLine(this.text,
      {this.size = 10.5, this.bold = false, this.courier = false});
  final String text;
  final double size;
  final bool bold;
  final bool courier;

  double get lineHeight => size * 1.42 + 3;
}

/// Judul dokumen akan dipakai sebagai nama berkas (disanitasi).
String documentTitle(String text) {
  final firstLine = text.replaceAll('\n', ' ').split(' ')
      .where((w) => w.trim().isNotEmpty)
      .take(6)
      .join(' ')
      .trim();
  return firstLine.isEmpty ? 'Dokumen AI' : firstLine;
}

/// Nama berkas PDF dari isi jawaban AI (sudah disanitasi).
String pdfFilenameFor(String answer) =>
    '${_filenameSafe(documentTitle(answer))}.pdf';

/// Buat PDF dari teks (biasanya jawaban AI), lalu unduh/bagikan.
///
/// Di web berkas langsung terunduh; di perangkat lain muncul lembar
/// berbagi/simpan. Dipakai tombol "Unduh PDF" dan kiriman otomatis.
Future<void> downloadAssistantAsPdf(String answer, {String? filename}) async {
  if (answer.trim().isEmpty) return;
  final bytes = await _toPdfBytes(answer);
  await saveAndOpenPdf(filename ?? pdfFilenameFor(answer), bytes);
}

/// Buat PDF dari teks (biasanya jawaban AI), lalu tawarkan unduh.
Future<bool> shareAssistantAsPdf(String answer) async {
  if (answer.trim().isEmpty) return false;
  await downloadAssistantAsPdf(answer);
  return true;
}

String _filenameSafe(String value) {
  final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9 _-]+'), '_').trim();
  return (cleaned.isEmpty ? 'dokumen' : cleaned).replaceAll(' ', '_');
}

/// Buat bytes PDF dari teks — diekspor untuk pengujian.
Future<Uint8List> buildPdfBytesForTest(String markdown) => _toPdfBytes(markdown);

Future<Uint8List> _toPdfBytes(String markdown) async {
  final lines = _entries(markdown);
  final pages = _paginate(lines);
  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int, int>{};

  void addObject(int num, String body) {
    offsets[num] = out.length;
    out.write('$num 0 obj\n$body\nendobj\n');
  }

  addObject(1, '<< /Type /Catalog /Pages 2 0 R >>');
  final kids = pages.asMap().entries.map((e) => '${6 + 2 * e.key} 0 R').join(' ');
  addObject(2, '<< /Type /Pages /Kids [ $kids ] /Count ${pages.length} >>');
  addObject(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
  addObject(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
  addObject(5, '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>');

  for (var i = 0; i < pages.length; i++) {
    final pageNum = 6 + 2 * i;
    final contentNum = 7 + 2 * i;
    final content = _contentStream(pages[i], _pdfPageHeight);
    addObject(contentNum, '<< /Length ${content.length} >>\nstream\n$content\nendstream');
    addObject(
      pageNum,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_pdfPageWidth.toStringAsFixed(2)} ${_pdfPageHeight.toStringAsFixed(2)}] '
      '/Resources << /Font << /F1 3 0 R /F2 4 0 R /F3 5 0 R >> >> /Contents $contentNum 0 R >>',
    );
  }

  final xrefOffset = out.length;
  // Object 1..5 (catalog/pages/fonts) + 2 object per halaman (konten + halaman).
  final objectCount = 6 + pages.length * 2;
  out.write('xref\n0 $objectCount\n');
  out.write('0000000000 65535 f\r\n');
  for (var n = 1; n < objectCount; n++) {
    final off = offsets[n] ?? 0;
    out.write('${off.toString().padLeft(10, '0')} 00000 n\r\n');
  }
  out.write('trailer\n<< /Size $objectCount /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');

  return Uint8List.fromList(out.toString().codeUnits);
}

/// Susun baris PDF ke halaman (A4) dengan wrap teks.
List<List<_PdfLine>> _paginate(List<_PdfLine> lines) {
  final pages = <List<_PdfLine>>[];
  var current = <_PdfLine>[];
  double y = _pdfPageHeight - _pdfMargin - 14;
  for (final line in lines) {
    for (final wrapped in _wrapLine(line)) {
      final needed = wrapped.lineHeight;
      if (current.isNotEmpty && y - needed < _pdfMargin) {
        pages.add(current);
        current = <_PdfLine>[];
        y = _pdfPageHeight - _pdfMargin - 14;
      }
      current.add(wrapped);
      y -= needed;
    }
  }
  if (current.isNotEmpty) pages.add(current);
  return pages.isEmpty ? [current] : pages;
}

/// Bagi baris teks panjang ke beberapa baris yang muat di halaman.
List<_PdfLine> _wrapLine(_PdfLine line) {
  final perChar = line.courier ? line.size * 0.6 : line.size * 0.55;
  final maxChars = ((_pdfPageWidth - _pdfMargin * 2) / perChar).floor();
  if (maxChars < 5) return [line];
  if (line.text.length <= maxChars) return [line];
  final result = <_PdfLine>[];
  var rest = line.text;
  while (rest.isNotEmpty) {
    final chunk = rest.length <= maxChars ? rest : rest.substring(0, maxChars);
    result.add(_PdfLine(chunk,
        size: line.size, bold: line.bold, courier: line.courier));
    rest = rest.length > maxChars ? rest.substring(maxChars) : '';
  }
  return result;
}

/// Stream konten PDF untuk satu halaman.
String _contentStream(List<_PdfLine> lines, double pageHeight) {
  final sb = StringBuffer();
  double y = pageHeight - _pdfMargin - 14;
  for (final line in lines) {
    final fontNum = line.courier ? 3 : (line.bold ? 2 : 1);
    sb.write('BT /F$fontNum ${line.size.toStringAsFixed(1)} Tf\n');
    sb.write('38 ${y.toStringAsFixed(2)} Td\n');
    sb.write('${_hexLiteral(line.text)} Tj\n');
    sb.write('ET\n');
    y -= line.lineHeight;
  }
  return sb.toString();
}

/// Ubah teks jadi string hex byte (<...>), encoding WinAnsi (one byte per
/// glyph, sesuai font core PDF) supaya mesin ekstraksi teks membaca benar.
String _hexLiteral(String text) {
  final bytes = <int>[];
  for (final rune in text.runes) {
    bytes.add(_winAnsiByte(rune));
  }
  final hex = bytes
      .map((b) => b.toRadixString(16).toUpperCase().padLeft(2, '0'))
      .join();
  return '<$hex>';
}

/// Petakan rune ke byte WinAnsi (≈ Latin-1 di bawah 0xA0).
int _winAnsiByte(int rune) {
  switch (rune) {
    case 0x2013: // –
    case 0x2014: // —
    case 0x2022: // •
      return 45; // '-'
    case 0x2018: // '
    case 0x2019: // '
      return 39; // "'"
    case 0x201C: // "
    case 0x201D: // "
      return 34; // '"'
    case 0x2026: // …
      return 46; // '.'
    case 0x00A0:
      return 32; // spasi
  }
  if (rune >= 0x20 && rune < 0x7F) return rune;
  if (rune >= 0xA0 && rune <= 0xFF) return rune; // Latin-1 ≈ WinAnsi
  return 63; // '?'
}

List<_PdfLine> _entries(String markdown) {
  final out = <_PdfLine>[];
  final lines = markdown.split('\n');
  var inCode = false;
  final codeBuffer = <String>[];
  for (final raw in lines) {
    final fence = RegExp(r'^\s*```').firstMatch(raw);
    if (fence != null) {
      if (inCode && codeBuffer.isNotEmpty) {
        for (final c in codeBuffer) {
          out.add(_PdfLine(_normalize(c), size: 9, courier: true));
        }
        codeBuffer.clear();
      }
      inCode = !inCode;
      continue;
    }
    if (inCode) {
      codeBuffer.add(raw);
      continue;
    }
    final line = raw.trimRight();
    if (line.isEmpty) continue;
    final headingMatch = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
    if (headingMatch != null) {
      final level = headingMatch.group(1)!.length;
      out.add(_PdfLine(_normalize(headingMatch.group(2)!),
          size: level <= 2 ? 18 : 13, bold: true));
      continue;
    }
    final bullet = RegExp(r'^\s*[-*+]\s+').firstMatch(line);
    if (bullet != null) {
      out.add(_PdfLine('•  ${_normalize(line.substring(bullet.end))}', size: 10.5));
      continue;
    }
    final numbered = RegExp(r'^\s*(\d+)[.)]\s+').firstMatch(line);
    if (numbered != null) {
      out.add(_PdfLine(
          '${numbered.group(1)}. ${_normalize(line.substring(numbered.end))}',
          size: 10.5));
      continue;
    }
    final quote = line.startsWith('>') ? line.substring(1).trim() : null;
    if (quote != null && quote.isNotEmpty) {
      out.add(_PdfLine(_normalize(quote), size: 10.5));
      continue;
    }
    out.add(_PdfLine(_normalize(line), size: 10.5));
  }
  if (codeBuffer.isNotEmpty) {
    for (final c in codeBuffer) {
      out.add(_PdfLine(_normalize(c), size: 9, courier: true));
    }
  }
  return out;
}

String _normalize(String value) {
  return value
      .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\(([^)]*)\)'), (m) => '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]*)\)'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'[*_`]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
