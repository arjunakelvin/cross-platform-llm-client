// Ekspor jawaban AI menjadi berkas PDF sederhana.
//
// Tidak memakai HTML→PDF supaya aplikasi tetap bekerja di web tanpa
// dependensi tambahan; markdown dipecah ke baris teks & tabel kecil saja.

import 'dart:typed_data';
import 'dart:ui';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'pdf_save.dart';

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
  final cleaned =
      value.replaceAll(RegExp(r'[^A-Za-z0-9 _-]+'), '_').trim();
  return (cleaned.isEmpty ? 'dokumen' : cleaned).replaceAll(' ', '_');
}

Future<Uint8List> _toPdfBytes(String markdown) async {
  final document = PdfDocument();
  final bodyFont = PdfStandardFont(PdfFontFamily.helvetica, 10.5);
  final margin = 38.0;
  final size = document.pageSettings.size;
  final pageWidth = size.width - margin * 2;

  PdfPage page = document.pages[0];
  double y = margin;
  final entries = _entries(markdown);
  for (final entry in entries) {
    final element = PdfTextElement(
      text: entry.text,
      font: entry.font ?? bodyFont,
    );
    const double leading = 1.18;
    final font = entry.font ?? bodyFont;
    final double estHeight = (entry.text.length / 88).ceil() * font.size * leading * 1.15 +
        font.size * leading +
        4;
    if (y + estHeight > size.height - margin) {
      page = document.pages.add();
      y = margin;
    }
    final result = element.draw(page: page, bounds: Rect.fromLTWH(margin, y, pageWidth, estHeight));
    final used = result?.bounds.height ?? estHeight;
    y += used + 2;
  }
  final data = await document.save();
  document.dispose();
  return Uint8List.fromList(data);
}

class _PdfEntry {
  _PdfEntry(this.text, this.font);
  final String text;
  final PdfStandardFont? font;
}

List<_PdfEntry> _entries(String markdown) {
  final out = <_PdfEntry>[];
  final lines = markdown.split('\n');
  var inCode = false;
  final codeBuffer = <String>[];
  final headingFont =
      PdfStandardFont(PdfFontFamily.helvetica, 13, style: PdfFontStyle.bold);
  final titleFont =
      PdfStandardFont(PdfFontFamily.helvetica, 18, style: PdfFontStyle.bold);
  for (final raw in lines) {
    final fence = RegExp(r'^\s*```').firstMatch(raw);
    if (fence != null) {
      if (inCode && codeBuffer.isNotEmpty) {
        for (final c in codeBuffer) {
          out.add(_PdfEntry(_normalize(c), PdfStandardFont(PdfFontFamily.courier, 9)));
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
      out.add(_PdfEntry(_normalize(headingMatch.group(2)!),
          level <= 2 ? titleFont : headingFont));
      continue;
    }
    final bullet = RegExp(r'^\s*[-*+]\s+').firstMatch(line);
    if (bullet != null) {
      out.add(_PdfEntry('•  ${_normalize(line.substring(bullet.end))}', null));
      continue;
    }
    final numbered = RegExp(r'^\s*(\d+)[.)]\s+').firstMatch(line);
    if (numbered != null) {
      out.add(_PdfEntry(
          '${numbered.group(1)}. ${_normalize(line.substring(numbered.end))}',
          null));
      continue;
    }
    final quote = line.startsWith('>') ? line.substring(1).trim() : null;
    if (quote != null && quote.isNotEmpty) {
      out.add(_PdfEntry(_normalize(quote), null));
      continue;
    }
    out.add(_PdfEntry(_normalize(line), null));
  }
  if (codeBuffer.isNotEmpty) {
    for (final c in codeBuffer) {
      out.add(_PdfEntry(_normalize(c),
          PdfStandardFont(PdfFontFamily.courier, 9)));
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
