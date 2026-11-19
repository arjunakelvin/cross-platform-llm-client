// Ekspor jawaban AI menjadi berkas PDF sederhana tapi rapi.
//
// Penulis PDF native (font core Helvetica), tanpa library pihak ketiga
// sehingga jalan sama di web & native — syncfusion tidak mendukung web
// dengan baik. Dokumen memakai gaya minimalis: judul beraksen, heading
// hierarkis, tabel bergrid dengan header berisi warna, dan footer halaman.

import 'dart:typed_data';

import 'pdf_save.dart';

/// Ukuran halaman PDF (A4) dalam poin.
const double _pdfPageWidth = 595.28;
const double _pdfPageHeight = 841.89;
const double _pdfMargin = 42;
const double _pdfTop = 26;

/// Batas bawah area konten (sisakan ruang untuk footer).
const double _pdfContentBottom = 46;

/// Palet gaya dokumen.
const _accent = [0.122, 0.306, 0.475]; // #1F4E79
const _text = [0.122, 0.161, 0.216]; // #1F2937
const _muted = [0.392, 0.455, 0.545]; // #64748B
const _lightRow = [0.957, 0.973, 0.992]; // #F4F8FD
const _grid = [0.835, 0.871, 0.918]; // #D5DEEA

/// Dokumen: kumpulan halaman yang berisi operasi PDF.
class _PdfDoc {
  /// Renderer per halaman (dibuat on-demand via [newPage]).
  final List<_PdfPage> pages = <_PdfPage>[];
  _PdfPage get current => pages.last;

  void newPage() => pages.add(_PdfPage());
}

class _PdfPage {
  final List<String> ops = <String>[];
  double y = _pdfPageHeight - _pdfMargin - _pdfTop;

  void _color(List<double> rgb) => ops.add(
      '${rgb[0].toStringAsFixed(3)} ${rgb[1].toStringAsFixed(3)} ${rgb[2].toStringAsFixed(3)} rg');

  /// Teks pada posisi x tetap, baseline = y kursor.
  void text(String text,
      {double? x,
      double? yOverride,
      double size = 10,
      int font = 1,
      List<double> color = _text}) {
    _color(color);
    ops.add('BT /F$font ${size.toStringAsFixed(1)} Tf '
        '${(x ?? _pdfMargin).toStringAsFixed(2)} '
        '${(yOverride ?? y).toStringAsFixed(2)} Td '
        '${_hexLiteral(text)} Tj ET');
  }

  /// Kotak terisi dari yTop ke bawah setinggi h.
  void fillRect(double x, double yBottom, double w, double h,
      List<double> color) {
    _color(color);
    ops.add('$x $yBottom $w $h re f');
  }

  /// Garis pembagi tipis.
  void hRule(double thickness, List<double> color,
      {double inset = 0}) {
    final x = _pdfMargin + inset;
    final w = _pdfPageWidth - _pdfMargin * 2 - inset * 2;
    fillRect(x, y, w, thickness, color);
  }
}

/// Elemen dokumen yang dirender berurutan.
sealed class _Block {}

class _TextBlock extends _Block {
  _TextBlock(this.text,
      {this.size = 10,
      this.font = 1,
      this.color = _text,
      this.topGap = 0,
      this.afterGap = 2.5});
  final String text;
  final double size;
  final int font;
  final List<double> color;
  final double topGap;
  final double afterGap;
}

class _RuleBlock extends _Block {
  _RuleBlock({this.thickness = 1, this.color = _grid});
  final double thickness;
  final List<double> color;
}

class _SpacerBlock extends _Block {
  _SpacerBlock(this.height);
  final double height;
}

class _TableBlock extends _Block {
  _TableBlock(this.headers, this.rows);
  final List<String> headers;
  final List<List<String>> rows;
}

/// Banner judul dokumen (latar aksen + teks putih bold) — H1.
class _TitleBannerBlock extends _Block {
  _TitleBannerBlock(this.text);
  final String text;
}

/// Kelompok baris `STAT: Label | Nilai` — dirender sebagai kartu statistik.
class _StatGroupBlock extends _Block {
  _StatGroupBlock(this.stats);

  /// Pasangan (label, nilai).
  final List<(String, String)> stats;
}

/// Blockquote (`> ...`) — kotak catatan/callout dengan bar kiri aksen.
class _CalloutBlock extends _Block {
  _CalloutBlock(this.text);
  final String text;
}

/// Judul dokumen akan dipakai sebagai nama berkas (disanitasi).
String documentTitle(String text) {
  final cleaned = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw
        .replaceAll(RegExp(r'^#{1,6}\s*'), '')
        .replaceAll(RegExp(r'[*_`|]'), '')
        .trim();
    if (line.isNotEmpty) {
      cleaned.add(line);
      break;
    }
  }
  if (cleaned.isEmpty) return 'Dokumen AI';
  final words = cleaned.single
      .split(' ')
      .where((w) => w.trim().isNotEmpty)
      .take(6)
      .join(' ');
  return words.isEmpty ? 'Dokumen AI' : words;
}

/// Bersihkan artefak model dari markdown sebelum dijadikan PDF:
/// blok reasoning (`<think>…</think>`, `<thinking>…</thinking>`,
/// `<reasoning>…</reasoning>` — termasuk yang tidak tertutup), blok tool
/// agent, marker web search, dan baris kosong berlebih.
String cleanPdfMarkdown(String markdown) {
  var out = markdown;
  // Blok reasoning tertutup (boleh multi-baris, case-insensitive).
  out = out.replaceAll(
      RegExp(r'<think(ing)?>.*?</think(ing)?>',
          caseSensitive: false, dotAll: true),
      '');
  out = out.replaceAll(
      RegExp(r'<reasoning>.*?</reasoning>',
          caseSensitive: false, dotAll: true),
      '');
  // Reasoning tanpa tag penutup (mis. terpotong max tokens): buang sisanya.
  out = out.replaceAll(
      RegExp(r'<think(ing)?>.*$', caseSensitive: false, dotAll: true),
      '');
  // Blokir jebakan agent/tool yang kadang bocor ke balasan.
  out = out.replaceAll(
      RegExp(r'<tool_call>.*?</tool_call>',
          caseSensitive: false, dotAll: true),
      '');
  out = out.replaceAll(
      RegExp(r'\[\[websearch:[^\]]*\]\]', caseSensitive: false),
      '');
  // Rapikan spasi di ujung baris dan baris kosong berlebih.
  out = out.replaceAll(RegExp(r'[ \t]+\n'), '\n');
  out = out.replaceAll(RegExp(r'\n{3,}'), '\n\n');
  // Emoji & simbol dekoratif di luar Latin-1 (akan jadi '?' di PDF) — buang.
  out = String.fromCharCodes(out.runes.where((r) =>
      !(r >= 0x1F000 && r <= 0x1FAFF) && // emoji & pictographs
      !(r >= 0x2600 && r <= 0x27BF) &&   // misc symbols & dingbats
      !(r >= 0x2300 && r <= 0x23FF) &&   // misc technical
      !(r >= 0x2B00 && r <= 0x2BFF) &&   // misc symbols & arrows
      !(r >= 0x1F1E6 && r <= 0x1F1FF) && // regional indicators
      r != 0xFE0F && // variation selector
      r != 0x200D)); // zero-width joiner
  return out.trim();
}

/// Stop-word dokumen (Bahasa Indonesia/Inggris + kata perintah) yang tidak
/// ikut jadi bagian judul berkas/dokumen.
const Set<String> _pdfTitleFillers = {
  'buat', 'buatkan', 'bikinin', 'bikin', 'tolong', 'mohon', 'minta',
  'generate', 'create', 'kirim', 'kirimkan', 'unduh', 'download', 'simpan',
  'export', 'ekspor', 'jadikan', 'ubah', 'convert',
  'pdf', 'file', 'berkas', 'dokumen', 'document',
  'the', 'a', 'an', 'for', 'of', 'please',
  'saya', 'aku', 'ingin', 'mau', 'perlu', 'dengan', 'yang', 'dan', 'dalam',
  'untuk', 'tentang', 'di', 'ke', 'dari', 'ini', 'itu', 'apa', 'sebuah',
  'satu', 'kepada', 'mereka', 'kami', 'kita',
};

/// Judul dokumen dari permintaan user — dipakai sebagai nama berkas dan
/// judul (H1) dokumen. Mengambil beberapa kata pertama yang bermakna,
/// mis. "buatkan rangkuman tentang penjualan q3 dalam pdf"
///   -> "rangkuman penjualan q3"
String pdfTitleFromRequest(String request) {
  final words = request
      .replaceAll(RegExp(r'[#*_`>|]'), ' ')
      .split(RegExp(r'[\s,.!?;:()\[\]{}]+'))
      .map((w) => w.replaceAll(RegExp(r'^[^A-Za-z0-9]+|[^A-Za-z0-9]+$'), ''))
      .where((w) => w.isNotEmpty)
      .where((w) => !_pdfTitleFillers.contains(w.toLowerCase()))
      .take(6)
      .toList();
  if (words.isEmpty) return 'Dokumen';
  final title = words.join(' ');
  return title.length > 48 ? title.substring(0, 48).trimRight() : title;
}

/// Nama berkas PDF: judul singkat dari permintaan user (mis.
/// `rangkuman_penjualan_q3.pdf`).
String pdfFilenameForRequest(String request) =>
    '${_filenameSafe(pdfTitleFromRequest(request))}.pdf';

/// Siapkan teks dokumen: bersih + H1 pertama diganti judul permintaan user
/// (kalau belum ada H1, judul disisipkan di atas dokumen).
String preparePdfSource(String raw, String request) {
  final cleaned = cleanPdfMarkdown(raw);
  final title = pdfTitleFromRequest(request);
  final h1 = RegExp(r'^#\s+.*$', multiLine: true).firstMatch(cleaned);
  if (h1 != null) {
    return cleaned.replaceRange(h1.start, h1.end, '# $title');
  }
  return '# $title\n\n$cleaned';
}

/// Nama berkas PDF dari isi jawaban AI (disanitasi).
String pdfFilenameFor(String answer) =>
    '${_filenameSafe(documentTitle(answer))}.pdf';

/// Buat PDF dari teks (biasanya jawaban AI), lalu unduh/bagikan.
///
/// Di web berkas langsung terunduh; di perangkat lain muncul lembar
/// berbagi/simpan. Dipakai tombol "Unduh PDF" dan kiriman otomatis.
Future<void> downloadAssistantAsPdf(String answer, {String? filename}) async {
  final cleaned = cleanPdfMarkdown(answer);
  if (cleaned.isEmpty) return;
  final bytes = await _toPdfBytes(cleaned);
  await saveAndOpenPdf(filename ?? pdfFilenameFor(cleaned), bytes);
}

/// Buat PDF dari teks (biasanya jawaban AI), lalu tawarkan unduh.
Future<bool> shareAssistantAsPdf(String answer) async {
  final cleaned = cleanPdfMarkdown(answer);
  if (cleaned.isEmpty) return false;
  await downloadAssistantAsPdf(cleaned, filename: pdfFilenameFor(cleaned));
  return true;
}

String _filenameSafe(String value) {
  final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9 _-]+'), '_').trim();
  return (cleaned.isEmpty ? 'dokumen' : cleaned).replaceAll(' ', '_');
}

/// Buat bytes PDF dari teks — diekspor untuk pengujian.
Future<Uint8List> buildPdfBytesForTest(String markdown) =>
    _toPdfBytes(cleanPdfMarkdown(markdown));

Future<Uint8List> _toPdfBytes(String markdown) async {
  final cleaned = cleanPdfMarkdown(markdown);
  final blocks = _blocks(cleaned);
  final doc = _PdfDoc()..newPage();

  for (final block in blocks) {
    _renderBlock(doc, block);
  }

  _addFooters(doc, documentTitle(cleaned));

  final out = StringBuffer('%PDF-1.4\n');
  final offsets = <int, int>{};

  void addObject(int num, String body) {
    offsets[num] = out.length;
    out.write('$num 0 obj\n$body\nendobj\n');
  }

  addObject(1, '<< /Type /Catalog /Pages 2 0 R >>');
  final kids =
      doc.pages.asMap().entries.map((e) => '${6 + 2 * e.key} 0 R').join(' ');
  addObject(2, '<< /Type /Pages /Kids [ $kids ] /Count ${doc.pages.length} >>');
  addObject(3,
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
  addObject(4,
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
  addObject(5,
      '<< /Type /Font /Subtype /Type1 /BaseFont /Courier /Encoding /WinAnsiEncoding >>');

  for (var i = 0; i < doc.pages.length; i++) {
    final pageNum = 6 + 2 * i;
    final contentNum = 7 + 2 * i;
    final content = doc.pages[i].ops.join('\n');
    addObject(contentNum,
        '<< /Length ${content.length} >>\nstream\n$content\nendstream');
    addObject(
      pageNum,
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_pdfPageWidth.toStringAsFixed(2)} ${_pdfPageHeight.toStringAsFixed(2)}] '
      '/Resources << /Font << /F1 3 0 R /F2 4 0 R /F3 5 0 R >> >> /Contents $contentNum 0 R >>',
    );
  }

  final xrefOffset = out.length;
  // Object 1..5 (catalog/pages/fonts) + 2 object per halaman (konten + halaman).
  final objectCount = 6 + doc.pages.length * 2;
  out.write('xref\n0 $objectCount\n');
  out.write('0000000000 65535 f\r\n');
  for (var n = 1; n < objectCount; n++) {
    final off = offsets[n] ?? 0;
    out.write('${off.toString().padLeft(10, '0')} 00000 n\r\n');
  }
  out.write(
      'trailer\n<< /Size $objectCount /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n');

  return Uint8List.fromList(out.toString().codeUnits);
}

/// Tambah footer ke semua halaman (dipanggil setelah konten selesai).
void _addFooters(_PdfDoc doc, String title) {
  final total = doc.pages.length;
  final leftLabel = title.length > 46 ? '${title.substring(0, 46)}…' : title;
  for (var i = 0; i < total; i++) {
    final page = doc.pages[i];
    // Garis tipis di atas footer.
    page.fillRect(_pdfMargin, 30, _pdfPageWidth - _pdfMargin * 2, 0.5,
        _grid);
    page.text(leftLabel,
        x: _pdfMargin, yOverride: 19, size: 7.5, font: 2, color: _muted);
    final label = 'PiercingBlow AI · Halaman ${i + 1} / $total';
    // Perkiraan lebar teks dengan rata-rata 0.5 em.
    final w = label.length * 7.5 * 0.5;
    page.text(label,
        x: _pdfPageWidth - _pdfMargin - w,
        yOverride: 19,
        size: 7.5,
        font: 1,
        color: _muted);
  }
}

/// Perkiraan lebar karakter per font (cukup akurat untuk wrap).
double _charWidth(double size, {bool courier = false}) =>
    size * (courier ? 0.60 : 0.50);

/// Bungkus teks ke baris-baris yang muat di [maxWidth] poin.
List<String> _wrapText(String text, double maxWidth, double size,
    {bool courier = false}) {
  final perChar = _charWidth(size, courier: courier);
  final maxChars = (maxWidth / perChar).floor();
  if (maxChars < 4) return [text];
  if (text.length <= maxChars) return [text];
  final out = <String>[];
  var rest = text;
  while (rest.isNotEmpty) {
    if (rest.length <= maxChars) {
      out.add(rest);
      break;
    }
    // Coba putus di spasi terakhir; kalau tidak ada, potong keras.
    var cut = rest.lastIndexOf(' ', maxChars);
    if (cut < maxChars ~/ 2) cut = maxChars;
    out.add(rest.substring(0, cut).trim());
    rest = rest.substring(cut).trim();
  }
  return out;
}

void _renderBlock(_PdfDoc doc, _Block block) {
  switch (block) {
    case _TextBlock b:
      _renderText(doc, b);
    case _RuleBlock b:
      _renderRule(doc, b);
    case _SpacerBlock b:
      doc.current.y -= b.height;
    case _TableBlock b:
      _renderTable(doc, b);
    case _TitleBannerBlock b:
      _renderTitleBanner(doc, b);
    case _StatGroupBlock b:
      _renderStatGroup(doc, b);
    case _CalloutBlock b:
      _renderCallout(doc, b);
  }
}

void _ensureSpace(_PdfDoc doc, double needed) {
  if (doc.current.y - needed < _pdfContentBottom) {
    doc.newPage();
  }
}

void _renderText(_PdfDoc doc, _TextBlock b) {
  final page = doc.current;
  final usableWidth = _pdfPageWidth - _pdfMargin * 2;
  final lines = _wrapText(b.text, usableWidth, b.size,
      courier: b.font == 3);
  final lineH = b.size * 1.38;
  page.y -= b.topGap;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    _ensureSpace(doc, lineH);
    final p = doc.current;
    p.text(line,
        size: b.size, font: b.font, color: b.color);
    p.y -= lineH;
    if (i == lines.length - 1) p.y -= b.afterGap;
  }
}

/// Banner judul dokumen: latar aksen penuh, teks putih bold.
void _renderTitleBanner(_PdfDoc doc, _TitleBannerBlock b) {
  final usable = _pdfPageWidth - _pdfMargin * 2;
  const size = 17.0;
  final lines = _wrapText(b.text, usable - 28, size);
  final h = lines.length * 21.0 + 16;
  _ensureSpace(doc, h + 10);
  final page = doc.current;
  final top = page.y;
  page.fillRect(_pdfMargin, top - h, usable, h, _accent);
  var ty = top - 12 - size * 0.72;
  for (final line in lines) {
    page.text(line,
        x: _pdfMargin + 14, yOverride: ty, size: size, font: 2, color: [1, 1, 1]);
    ty -= 21.0;
  }
  page.y = top - h - 10;
}

/// Kartu statistik: nilai besar aksen + label kecil muted, dalam kotak
/// dengan strip atas aksen. Maks 4 kartu per baris.
void _renderStatGroup(_PdfDoc doc, _StatGroupBlock b) {
  final usable = _pdfPageWidth - _pdfMargin * 2;
  const gap = 8.0;
  const cardH = 54.0;
  const maxCols = 4;
  final stats = b.stats;
  for (var start = 0; start < stats.length; start += maxCols) {
    final chunk = stats.skip(start).take(maxCols).toList();
    _ensureSpace(doc, cardH + 10);
    final page = doc.current;
    final cardW = (usable - gap * (chunk.length - 1)) / chunk.length;
    final top = page.y - 2;
    for (var i = 0; i < chunk.length; i++) {
      final x = _pdfMargin + i * (cardW + gap);
      page.fillRect(x, top - cardH, cardW, cardH, _lightRow);
      page.fillRect(x, top - 2.2, cardW, 2.2, _accent);
      final label = chunk[i].$1;
      final value = chunk[i].$2;
      final valueLines = _wrapText(value, cardW - 16, 15);
      page.text(valueLines.isEmpty ? '' : valueLines.first,
          x: x + 8, yOverride: top - 22, size: 15, font: 2, color: _accent);
      final labelLines = _wrapText(label, cardW - 16, 7.5);
      page.text(labelLines.isEmpty ? '' : labelLines.first,
          x: x + 8, yOverride: top - 39, size: 7.5, font: 1, color: _muted);
    }
    page.y = top - cardH - 8;
  }
}

/// Kotak catatan (blockquote): latar biru sangat muda + bar kiri aksen.
void _renderCallout(_PdfDoc doc, _CalloutBlock b) {
  final usable = _pdfPageWidth - _pdfMargin * 2;
  const size = 9.5;
  final innerWidth = usable - 12 - 12 - 3.5;
  final lines = _wrapText(b.text, innerWidth, size);
  final h = lines.length * 12.6 + 14;
  _ensureSpace(doc, h + 8);
  final page = doc.current;
  final top = page.y;
  page.fillRect(_pdfMargin, top - h, usable, h, const [0.935, 0.957, 0.982]);
  page.fillRect(_pdfMargin, top - h, 3.5, h, _accent);
  var ty = top - 7 - size;
  for (final line in lines) {
    page.text(line, x: _pdfMargin + 12, yOverride: ty, size: size,
        font: 1, color: _text);
    ty -= 12.6;
  }
  page.y = top - h - 6;
}

void _renderRule(_PdfDoc doc, _RuleBlock b) {
  _ensureSpace(doc, b.thickness + 8);
  final page = doc.current;
  page.y -= 2;
  page.hRule(b.thickness, b.color);
  page.y -= b.thickness + 6;
}

void _renderTable(_PdfDoc doc, _TableBlock b) {
  final usable = _pdfPageWidth - _pdfMargin * 2;
  final cols = <int>[b.headers.length, ...b.rows.map((r) => r.length)]
      .reduce((a, c) => a > c ? a : c);

  // Lebar kolom proporsional terhadap isi terpanjang (dengan batas).
  final maxChars = List<int>.filled(cols, 8);
  void weigh(List<String> cells) {
    for (var i = 0; i < cols; i++) {
      final len = (i < cells.length ? cells[i] : '').length;
      if (len > maxChars[i]) maxChars[i] = len > 46 ? 46 : len;
    }
  }

  weigh(b.headers);
  for (final row in b.rows) {
    weigh(row);
  }
  final totalChars = maxChars.reduce((a, c) => a + c);
  final minCol = 52.0;
  var widths = maxChars
      .map((c) => usable * c / totalChars)
      .toList();
  // Terapkan lebar minimum dengan memangkas kolom terlebar.
  var guard = 0;
  while (widths.any((w) => w < minCol) && guard++ < 40) {
    final i = widths.indexWhere((w) => w < minCol);
    final j = widths.indexWhere((w) => w == widths.reduce((a, c) => a > c ? a : c));
    widths[j] -= minCol - widths[i];
    widths[i] = minCol;
  }
  final colX = <double>[_pdfMargin];
  for (final w in widths) {
    colX.add(colX.last + w);
  }

  const cellSize = 9.0;
  const padV = 5.0;
  const lineH = 12.8;

  void drawRow(List<String> cells,
      {required bool header, required bool evenRow}) {
    // Hitung tinggi baris dari sel terbungkus terbanyak.
    final wrapped = <List<String>>[];
    var maxLines = 1;
    for (var i = 0; i < cols; i++) {
      final cell = i < cells.length ? cells[i] : '';
      final cellW = widths[i] - 10;
      final lines = _wrapText(cell, cellW, cellSize);
      wrapped.add(lines);
      if (lines.length > maxLines) maxLines = lines.length;
    }
    final rowH = maxLines * lineH + padV * 2;

    // Pindah halaman bila baris tidak muat; header digambar ulang di atas
    // halaman baru supaya tabel tetap terbaca.
    final before = doc.pages.length;
    _ensureSpace(doc, rowH);
    if (!header && doc.pages.length != before) {
      drawRow(b.headers, header: true, evenRow: false);
    }
    final page = doc.current;

    if (header) {
      page.fillRect(_pdfMargin, page.y - rowH, usable, rowH, _accent);
    } else if (evenRow) {
      page.fillRect(_pdfMargin, page.y - rowH, usable, rowH, _lightRow);
    }

    for (var i = 0; i < cols; i++) {
      final lines = wrapped[i];
      final x = colX[i] + 5;
      var ty = page.y - padV - cellSize;
      for (final line in lines) {
        page.text(line,
            x: x,
            yOverride: ty,
            size: cellSize,
            font: header ? 2 : 1,
            color: header ? [1, 1, 1] : _text);
        ty -= lineH;
      }
      // Garis vertikal pemisah kolom.
      if (i > 0) {
        page.fillRect(colX[i] - 0.15, page.y - rowH, 0.4, rowH, _grid);
      }
    }
    // Garis bawah baris.
    page.fillRect(_pdfMargin, page.y - rowH, usable, 0.4, _grid);
    page.y -= rowH;
  }

  _ensureSpace(doc, 40);
  drawRow(b.headers, header: true, evenRow: false);
  for (var i = 0; i < b.rows.length; i++) {
    drawRow(b.rows[i], header: false, evenRow: i.isEven);
  }
  doc.current.y -= 6;
}

/// Pecah markdown menjadi blok terstruktur.
List<_Block> _blocks(String markdown) {
  final blocks = <_Block>[];
  final lines = markdown.split('\n');
  var inCode = false;
  final codeBuffer = <String>[];
  var tableBuffer = <String>[];
  var quoteBuffer = <String>[];
  final statBuffer = <(String, String)>[];

  void flushTable() {
    if (tableBuffer.isEmpty) return;
    final rows = <List<String>>[];
    for (final line in tableBuffer) {
      rows.add(_parseTableRow(line));
    }
    // Baris pemisah |---|---| dibuang; baris pertama jadi header.
    final meaningful =
        rows.where((r) => !r.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c))).toList();
    if (meaningful.isNotEmpty) {
      blocks.add(_TableBlock(meaningful.first, meaningful.skip(1).toList()));
    }
    tableBuffer = <String>[];
  }

  void flushQuote() {
    if (quoteBuffer.isEmpty) return;
    blocks.add(_CalloutBlock(_normalize(quoteBuffer.join(' '))));
    quoteBuffer = <String>[];
  }

  void flushStat() {
    if (statBuffer.isEmpty) return;
    blocks.add(_StatGroupBlock(List<(String, String)>.from(statBuffer)));
    statBuffer.clear();
  }

  void flushCode() {
    if (codeBuffer.isEmpty) return;
    for (final c in codeBuffer) {
      blocks.add(_TextBlock(_normalize(c),
          size: 8.5, font: 3, color: [0.059, 0.090, 0.145], afterGap: 0));
    }
    codeBuffer.clear();
  }

  /// Flush "inline" artifacts (tabel/quote/stat) — dipakai sebelum baris lain.
  void flushInline() {
    flushTable();
    flushQuote();
    flushStat();
  }

  for (final raw in lines) {
    final fence = RegExp(r'^\s*```').firstMatch(raw);
    if (fence != null) {
      flushInline();
      if (inCode) {
        flushCode();
      }
      inCode = !inCode;
      continue;
    }
    if (inCode) {
      codeBuffer.add(raw);
      continue;
    }
    final line = raw.trimRight();
    if (line.trim().isEmpty) {
      flushInline();
      blocks.add(_SpacerBlock(5));
      continue;
    }
    // Baris statistik: `STAT: Label | Nilai` (berturut-turut jadi 1 kartu).
    final statMatch = RegExp(r'^STAT:\s*', caseSensitive: false).firstMatch(line);
    if (statMatch != null) {
      final rest = line.substring(statMatch.end).trim();
      final sep = rest.indexOf('|');
      if (sep > 0) {
        statBuffer.add(
            (rest.substring(0, sep).trim(), rest.substring(sep + 1).trim()));
      } else {
        statBuffer.add((rest, ''));
      }
      continue;
    }
    // Tabel markdown: baris yang diawali '|' (atau mengandung '|'ganda).
    if (_isTableLine(line)) {
      flushQuote();
      flushStat();
      tableBuffer.add(line);
      continue;
    }
    flushInline();
    final headingMatch = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(line);
    if (headingMatch != null) {
      final level = headingMatch.group(1)!.length;
      final text = _normalize(headingMatch.group(2)!);
      if (level == 1) {
        blocks.add(_TitleBannerBlock(text));
      } else if (level == 2) {
        blocks.add(_TextBlock(text,
            size: 15, font: 2, color: _accent, topGap: 10, afterGap: 4));
        blocks.add(_RuleBlock(thickness: 0.8, color: _grid));
      } else {
        blocks.add(_TextBlock(text,
            size: level == 3 ? 12 : 11,
            font: 2,
            color: [0.141, 0.231, 0.325],
            topGap: 8,
            afterGap: 3));
      }
      continue;
    }
    final hr = RegExp(r'^\s*(-{3,}|\*{3,}|_{3,})\s*$').firstMatch(line);
    if (hr != null) {
      blocks.add(_RuleBlock(thickness: 0.8, color: _grid));
      continue;
    }
    final bullet = RegExp(r'^\s*[-*+]\s+').firstMatch(line);
    if (bullet != null) {
      blocks.add(_TextBlock('•  ${_normalize(line.substring(bullet.end))}',
          size: 10, afterGap: 1.5));
      continue;
    }
    final numbered = RegExp(r'^\s*(\d+)[.)]\s+').firstMatch(line);
    if (numbered != null) {
      blocks.add(_TextBlock(
          '${numbered.group(1)}. ${_normalize(line.substring(numbered.end))}',
          size: 10,
          afterGap: 1.5));
      continue;
    }
    final quote = line.startsWith('>') ? line.substring(1).trim() : null;
    if (quote != null && quote.isNotEmpty) {
      quoteBuffer.add(quote);
      continue;
    }
    blocks.add(_TextBlock(_normalize(line), size: 10, afterGap: 2.5));
  }
  flushInline();
  flushCode();
  return blocks;
}

bool _isTableLine(String line) {
  final t = line.trim();
  if (!t.startsWith('|')) return false;
  // Pemisah |---| tetap bagian tabel.
  return t.length > 2 && t.indexOf('|', 1) > 0;
}

List<String> _parseTableRow(String line) {
  var t = line.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|')) t = t.substring(0, t.length - 1);
  return t.split('|').map((cell) => _normalize(cell)).toList();
}

String _normalize(String value) {
  return value
      .replaceAllMapped(RegExp(r'!\[([^\]]*)\]\(([^)]*)\)'), (m) => '')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)]*)\)'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAllMapped(RegExp(r'\*\*([^*]+)\*\*'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'\*([^*]+)\*'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'[*_`]'), '')
      // Simbol umum -> setara ASCII (WinAnsi tidak punya simbol ini).
      .replaceAll('→', '->')
      .replaceAll('←', '<-')
      .replaceAll('↔', '<->')
      .replaceAll('⇒', '=>')
      .replaceAll('≥', '>=')
      .replaceAll('≤', '<=')
      .replaceAll('≠', '!=')
      .replaceAll('≈', '~')
      .replaceAll('×', 'x')
      .replaceAll('÷', '/')
      .replaceAll('·', '-')
      .replaceAll('•', '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Ubah teks jadi string hex byte (<...>) — WinAnsi/Latin-1 one byte per
/// glyph, sesuai font core PDF.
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
