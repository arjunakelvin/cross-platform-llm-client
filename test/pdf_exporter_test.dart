import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/pdf_exporter.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

void main() {
  group('buildPdfBytesForTest', () {
    test('menghasilkan PDF valid yang bisa dibuka mesin PDF', () async {
      final bytes = await buildPdfBytesForTest('# Laporan\n\nIsi laporan bulanan.');
      expect(bytes.length, greaterThan(100));
      expect(bytes.sublist(0, 8), equals('%PDF-1.4'.codeUnits));

      final document = PdfDocument(inputBytes: bytes);
      try {
        final text = PdfTextExtractor(document).extractText();
        expect(text, contains('Laporan'));
        expect(text, contains('Isi laporan bulanan'));
      } finally {
        document.dispose();
      }
    });

    test('multi-baris & kode ikut masuk PDF', () async {
      final answer = '# Ringkasan\n\n- poin satu\n- poin dua\n\n```\ncode block\n```\n\n'
          '${'Isi panjang. ' * 120}';
      final bytes = await buildPdfBytesForTest(answer);
      final document = PdfDocument(inputBytes: bytes);
      try {
        final text = PdfTextExtractor(document).extractText();
        expect(text, contains('Ringkasan'));
        expect(text, contains('poin satu'));
        expect(text, contains('code block'));
      } finally {
        document.dispose();
      }
    });

    test('tabel markdown muncul di PDF dan teks sel terbaca', () async {
      const answer = '# Laporan Penjualan\n\n'
          'Berikut rekap bulan ini.\n\n'
          '| Bulan | Penjualan | Pertumbuhan |\n'
          '| --- | --- | --- |\n'
          '| Januari | 120 jt | +12% |\n'
          '| Februari | 160 jt | +33% |\n'
          '| Maret | 210 jt | +31% |\n\n'
          'Kesimpulan: tren positif.';
      final bytes = await buildPdfBytesForTest(answer);
      final document = PdfDocument(inputBytes: bytes);
      try {
        final text = PdfTextExtractor(document).extractText();
        expect(text, contains('Laporan'));
        expect(text, contains('Bulan'));
        expect(text, contains('Januari'));
        expect(text, contains('Februari'));
        expect(text, contains('Penjualan'));
        expect(text, contains('tren positif'));
        expect(text, contains('PiercingBlow')); // footer
      } finally {
        document.dispose();
      }
    });

    test('STAT lines dirender sebagai kartu statistik', () async {
      const answer = '# Laporan Kinerja\n\n'
          'Ringkasan kondisi semester ini.\n\n'
          'STAT: Pendapatan | Rp 2,4 miliar\n'
          'STAT: Pertumbuhan | +33%\n'
          'STAT: Pelanggan | 1.250\n\n'
          'Penjelasan lengkap bagian ini.';
      final bytes = await buildPdfBytesForTest(answer);
      final document = PdfDocument(inputBytes: bytes);
      try {
        final text = PdfTextExtractor(document).extractText();
        expect(text, contains('Pendapatan'));
        expect(text, contains('Rp 2,4 miliar'));
        expect(text, contains('+33%'));
        expect(text, contains('Pelanggan'));
        expect(text, contains('Ringkasan kondisi'));
      } finally {
        document.dispose();
      }
    });

    test('blockquote dirender sebagai kartu catatan', () async {
      const answer = '# Catatan\n\n'
          'Paragraf biasa.\n\n'
          '> Catatan penting: angka di atas diverifikasi per Desember 2026.\n\n'
          'Penutup.';
      final bytes = await buildPdfBytesForTest(answer);
      final document = PdfDocument(inputBytes: bytes);
      try {
        final text = PdfTextExtractor(document).extractText();
        expect(text, contains('Catatan penting'));
        expect(text, contains('diverifikasi'));
      } finally {
        document.dispose();
      }
    });

    test('judul H1 muncul (banner) dan metadata footer berisi judul', () async {
      final bytes = await buildPdfBytesForTest('# Rencana Strategis 2027\n\nIsi.');
      final document = PdfDocument(inputBytes: bytes);
      try {
        final text = PdfTextExtractor(document).extractText();
        expect(text, contains('Rencana Strategis 2027'));
        expect(text, contains('PiercingBlow AI'));
      } finally {
        document.dispose();
      }
    });

    test('ukuran PDF masuk akal untuk dokumen besar', () async {
      final answer = '# Dokumen Panjang\n\n${'Paragraf isi dokumen yang cukup panjang untuk diuji. ' * 400}'
          '\n\n| Kolom A | Kolom B |\n| --- | --- |\n| 1 | 2 |';
      final bytes = await buildPdfBytesForTest(answer);
      expect(bytes.length, greaterThan(1000));
      final document = PdfDocument(inputBytes: bytes);
      try {
        expect(document.pages.count, greaterThanOrEqualTo(1));
      } finally {
        document.dispose();
      }
    });

    test('teks kosong tetap menghasilkan PDF satu halaman', () async {
      final bytes = await buildPdfBytesForTest('');
      final document = PdfDocument(inputBytes: bytes);
      document.dispose();
    });

    test('filename dari jawaban AI', () {
      expect(pdfFilenameFor('# Laporan Bulanan Januari'),
          endsWith('.pdf'));
      expect(documentTitle('Halo dunia'), 'Halo dunia');
    });

    test('cleanPdfMarkdown membuang blok think/reasoning/tool', () {
      const raw = '<think>\nSaya menganalisis permintaan user dulu.\n</think>\n\n'
          '# Laporan\n\nIsi laporan.\n\n'
          '<tool_call>{"x":1}</tool_call>\n'
          'Ringkasan akhir.\n\n'
          '[[websearch: harga minuman]]\n';
      final cleaned = cleanPdfMarkdown(raw);
      expect(cleaned, contains('# Laporan'));
      expect(cleaned, contains('Isi laporan.'));
      expect(cleaned, contains('Ringkasan akhir.'));
      expect(cleaned, isNot(contains('<think>')));
      expect(cleaned, isNot(contains('menganalisis')));
      expect(cleaned, isNot(contains('tool_call')));
      expect(cleaned, isNot(contains('websearch')));
    });

    test('cleanPdfMarkdown membuang think tanpa tag penutup', () {
      const raw = '# Judul\n\nIsi.\n\n<think>\nreasoning yang terpotong';
      expect(cleanPdfMarkdown(raw), contains('Isi.'));
      expect(cleanPdfMarkdown(raw), isNot(contains('terpotong')));
    });

    test('pdfTitleFromRequest mengambil beberapa kata bermakna', () {
      expect(pdfTitleFromRequest('buatkan rangkuman tentang penjualan q3 dalam pdf'),
          'rangkuman penjualan q3');
      expect(pdfTitleFromRequest('tolong bikin laporan keuangan tahunan 2026 file pdf'),
          'laporan keuangan tahunan 2026');
      expect(pdfTitleFromRequest('pdf'), 'Dokumen');
    });

    test('preparePdfSource bersih + H1 diganti judul permintaan', () {
      const raw = '<think>analisis</think>\n\n# Thinking Process\n\n'
          '# Laporan Asli\n\nIsi dokumen.\n';
      final prepared = preparePdfSource(raw, 'buatkan rangkuman penjualan q3 dalam pdf');
      expect(prepared, startsWith('# rangkuman penjualan q3'));
      expect(prepared, contains('# Laporan Asli'));
      expect(prepared, isNot(contains('<think>')));
    });

    test('preparePdfSource menyisipkan H1 bila dokumen tidak punya judul', () {
      const raw = '<think>x</think>\n\nIsi dokumen tanpa heading.\n';
      final prepared = preparePdfSource(raw, 'rangkuman penjualan');
      expect(prepared, startsWith('# rangkuman penjualan\n\n'));
      expect(prepared, contains('Isi dokumen tanpa heading.'));
    });
  });
}
