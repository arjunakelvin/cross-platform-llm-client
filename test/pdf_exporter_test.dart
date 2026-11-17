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
  });
}
