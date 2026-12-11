import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/models/web_project_model.dart';

void main() {
  group('WebProjectModel', () {
    test('mergePartial tidak menghapus bahasa yang tidak dikirim', () {
      final project = WebProjectModel(
        id: 'p1',
        title: 'Awal',
        html: '<div>lama</div>',
        css: '.lama{}',
        js: 'let lama = 1;',
        updatedAt: DateTime(2026),
        isEditorTabOpen: true,
      );

      final merged = project.mergePartial(css: '.baru{}');

      expect(merged.html, '<div>lama</div>');
      expect(merged.css, '.baru{}');
      expect(merged.js, 'let lama = 1;');
      expect(merged.title, 'Awal');
      expect(merged.isEditorTabOpen, isTrue);
    });

    test('mergePartial mengabaikan blok kosong', () {
      final project = WebProjectModel(
        id: 'p1',
        html: '<p>x</p>',
        css: 'a{}',
        js: '1;',
        updatedAt: DateTime(2026),
      );
      final merged = project.mergePartial(html: '   ', js: '');
      expect(merged.html, '<p>x</p>');
      expect(merged.css, 'a{}');
      expect(merged.js, '1;');
    });

    test('mergePartial hanya mengganti bagian yang berubah', () {
      const oldHtml = '<body>\n  <h1>Lama</h1>\n  <p>Tetap</p>\n</body>';
      final project = WebProjectModel(
        id: 'p1',
        html: oldHtml,
        updatedAt: DateTime(2026),
      );
      // Model mengirim potongan yang mengganti satu baris dan menambah baris.
      final merged = project.mergePartial(
        html: '<body>\n  <h1>Baru</h1>\n  <p>Tetap</p>\n  <p>Tambahan</p>\n</body>',
      );
      expect(merged.html, contains('<h1>Baru</h1>'));
      expect(merged.html, contains('<p>Tetap</p>'));
      expect(merged.html, contains('<p>Tambahan</p>'));
      expect(merged.html, isNot(contains('Lama')));
    });

    test('potongan dari tengah file tidak menghapus kode di luar potongan',
        () {
      const fullHtml = '<!DOCTYPE html>\n'
          '<html>\n'
          '<head>\n'
          '  <title>Lama</title>\n'
          '</head>\n'
          '<body>\n'
          '  <h1>Lama</h1>\n'
          '  <p>Tetap</p>\n'
          '</body>\n'
          '</html>';
      final project = WebProjectModel(
        id: 'p1',
        html: fullHtml,
        updatedAt: DateTime(2026),
      );
      // Model hanya mengirim 2 baris yang diperbaiki, bukan file lengkap.
      final merged = project.mergePartial(
        html: '  <h1>Baru</h1>\n  <p>Tetap</p>',
      );
      expect(merged.html, contains('<!DOCTYPE html>'));
      expect(merged.html, contains('<title>Lama</title>'));
      expect(merged.html, contains('<h1>Baru</h1>'));
      expect(merged.html, contains('<p>Tetap</p>'));
      expect(merged.html, contains('</html>'));
      expect(merged.html, isNot(contains('<h1>Lama</h1>')));
    });

    test('perbaikan 24 baris dari file 600 baris tetap mempertahankan sisanya',
        () {
      final original = StringBuffer();
      original.writeln('<!DOCTYPE html>');
      original.writeln('<html>');
      original.writeln('<head>');
      original.writeln('  <title>Demo</title>');
      original.writeln('</head>');
      original.writeln('<body>');
      for (var i = 0; i < 590; i++) {
        original.writeln('  <div class="row$i">baris $i</div>');
      }
      original.writeln('</body>');
      original.writeln('</html>');
      final project = WebProjectModel(
        id: 'p1',
        html: original.toString(),
        updatedAt: DateTime(2026),
      );
      // Model memperbaiki 24 baris di tengah, tanpa menulis seluruh file.
      final patch = StringBuffer();
      for (var i = 0; i < 24; i++) {
        patch.writeln('  <div class="row$i">DIPERBAIKI $i</div>');
      }
      final merged = project.mergePartial(html: patch.toString());
      expect(
        RegExp('DIPERBAIKI').allMatches(merged.html).length,
        24,
      );
      expect(merged.html, contains('<!DOCTYPE html>'));
      expect(merged.html, contains('  <title>Demo</title>'));
      expect(merged.html, contains('DIPERBAIKI 0'));
      expect(merged.html, contains('DIPERBAIKI 23'));
      expect(merged.html, contains('  <div class="row589">baris 589</div>'));
      expect(merged.html, contains('</html>'));
    });

    test('potongan tanpa konteks ditambahkan di akhir file', () {
      final project = WebProjectModel(
        id: 'p1',
        html: '<p>awal</p>',
        updatedAt: DateTime(2026),
      );
      final merged = project.mergePartial(
        html: '<div>tambahan</div>',
      );
      expect(merged.html, contains('<p>awal</p>'));
      expect(merged.html, contains('<div>tambahan</div>'));
    });

    test('toMap/fromMap round-trip', () {
      final project = WebProjectModel(
        id: 'p2',
        title: 'Demo',
        html: '<h1>Demo</h1>',
        css: 'h1{}',
        js: 'x();',
        updatedAt: DateTime.parse('2026-12-09T10:00:00.000Z'),
        isEditorTabOpen: true,
      );
      final restored = WebProjectModel.fromMap(project.toMap());
      expect(restored, isNotNull);
      expect(restored!.id, 'p2');
      expect(restored.title, 'Demo');
      expect(restored.html, '<h1>Demo</h1>');
      expect(restored.css, 'h1{}');
      expect(restored.js, 'x();');
      expect(restored.updatedAt, project.updatedAt);
      expect(restored.isEditorTabOpen, isTrue);
    });

    test('fromMap menolak data tanpa id', () {
      expect(WebProjectModel.fromMap(null), isNull);
      expect(WebProjectModel.fromMap({'html': '<b>x</b>'}), isNull);
    });

    test('hasCode hanya true kalau ada isi', () {
      final empty = WebProjectModel.empty();
      expect(empty.hasCode, isFalse);
      expect(empty.copyWith(css: 'a{}').hasCode, isTrue);
    });

    test('file tambahan disimpan dan diimpor', () {
      final project = WebProjectModel(
        id: 'p3',
        html: '<p>x</p>',
        updatedAt: DateTime(2026),
      );
      final withFile = project.copyWith(
        files: const [
          WebProjectFile(name: 'about.html', code: '<p>about</p>'),
        ],
      );
      expect(withFile.hasCode, isTrue);
      final restored = WebProjectModel.fromMap(withFile.toMap());
      expect(restored, isNotNull);
      expect(restored!.files.length, 1);
      expect(restored.files.first.name, 'about.html');
      expect(restored.files.first.code, '<p>about</p>');
      // fileNames mencakup nama file tambahan.
      expect(withFile.fileNames, contains('about.html'));
    });
  });
}
