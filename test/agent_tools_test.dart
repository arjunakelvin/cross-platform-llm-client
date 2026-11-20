import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/agent_tools_types.dart';
import 'package:privatelm/services/agent_tools_io.dart' as tools;

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('agent_tools_test_');
    await Directory('${root.path}/lib').create();
    await File('${root.path}/lib/main.dart').writeAsString(
      'class App {\n  void run() {}\n}\n\nvoid main() {}\n',
    );
    await Directory('${root.path}/build').create();
    await File('${root.path}/build/cache.txt').writeAsString('jangan dibaca');
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  });

  group('Validasi path (keamanan)', () {
    test('menerima path relatif di dalam workspace', () {
      expect(tools.resolveAgentPath(root.path, 'lib/main.dart'), isNotNull);
      expect(tools.resolveAgentPath(root.path, './lib'), isNotNull);
      expect(tools.resolveAgentPath(root.path, 'lib/../lib/main.dart'),
          isNotNull);
    });

    test('menolak path yang keluar dari workspace', () {
      expect(tools.resolveAgentPath(root.path, '../rahasia.txt'), isNull);
      expect(tools.resolveAgentPath(root.path, 'lib/../../x'), isNull);
      expect(tools.resolveAgentPath(root.path, '/etc/passwd'), isNull);
      expect(tools.resolveAgentPath(root.path, r'C:\Windows\win.ini'), isNull);
    });
  });

  group('Tool inspeksi', () {
    test('list_dir menyembunyikan folder cache', () async {
      final out = await tools.toolListDir(root.path, '.');
      expect(out, contains('lib/'));
      expect(out, isNot(contains('build/')));
    });

    test('find_by_name menemukan file berdasarkan pola', () async {
      final out = await tools.toolFindByName(root.path, '*.dart');
      expect(out, contains('lib/main.dart'));
      expect(out, isNot(contains('build/cache.txt')));
    });

    test('read_file memberi prefix nomor baris', () async {
      final out =
          await tools.toolReadFile(root.path, 'lib/main.dart', endLine: 2);
      expect(out, contains('[1] | class App {'));
      expect(out, contains('[2] |   void run() {}'));
      expect(out, isNot(contains('[3]')));
    });

    test('view_file_outline menyebut class dan fungsi', () async {
      final out = await tools.toolViewFileOutline(root.path, 'lib/main.dart');
      expect(out, contains('class App'));
      expect(out, contains('void main()'));
    });

    test('grep_search menemukan teks beserta nomor baris', () async {
      final out = await tools.toolGrepSearch(root.path, 'void main');
      expect(out, contains('lib/main.dart:5'));
    });

    test('grep_search mendukung regex dan include_pattern', () async {
      final out = await tools.toolGrepSearch(
        root.path,
        r'class\s+App',
        isRegex: true,
        includePattern: '*.dart',
      );
      expect(out, contains('lib/main.dart:1'));
    });
  });

  group('Tool perubahan file', () {
    test('create_file menulis file baru dan mencatat konten asli kosong',
        () async {
      final result =
          await tools.toolCreateFile(root.path, 'lib/baru.dart', 'void x() {}');
      expect(result.ok, isTrue);
      expect(result.changeType, AgentFileChangeType.created);
      expect(result.originalContent, isEmpty);
      expect(result.updatedContent, 'void x() {}');
      expect(await File('${root.path}/lib/baru.dart').readAsString(),
          'void x() {}');
    });

    test('create_file menolak file yang sudah ada', () async {
      final result =
          await tools.toolCreateFile(root.path, 'lib/main.dart', 'x');
      expect(result.ok, isFalse);
      expect(result.hasChange, isFalse);
    });

    test('edit_file mengganti blok persis dan menyimpan diff', () async {
      final result = await tools.toolEditFile(
        root.path,
        'lib/main.dart',
        'void main() {}',
        'void main() => run();',
      );
      expect(result.ok, isTrue);
      expect(result.changeType, AgentFileChangeType.modified);
      expect(result.originalContent, contains('void main() {}'));
      expect(result.updatedContent, contains('void main() => run();'));
      expect(result.added, greaterThan(0));
      expect(await File('${root.path}/lib/main.dart').readAsString(),
          contains('void main() => run();'));
    });

    test('edit_file gagal kalau target tidak cocok, file tidak berubah',
        () async {
      final before = await File('${root.path}/lib/main.dart').readAsString();
      final result = await tools.toolEditFile(
        root.path,
        'lib/main.dart',
        'tidak ada di file',
        'x',
      );
      expect(result.ok, isFalse);
      expect(await File('${root.path}/lib/main.dart').readAsString(), before);
    });

    test('edit_file dengan replacement kosong menghapus blok', () async {
      final result = await tools.toolEditFile(
        root.path,
        'lib/main.dart',
        '\nvoid main() {}\n',
        '',
      );
      expect(result.ok, isTrue);
      expect(await File('${root.path}/lib/main.dart').readAsString(),
          isNot(contains('void main()')));
    });

    test('multi_edit_file menerapkan semua edit secara berurutan', () async {
      final result = await tools.toolMultiEditFile(
        root.path,
        'lib/main.dart',
        [
          {'target_content': 'class App', 'replacement_content': 'class Aplikasi'},
          {'target_content': 'void run()', 'replacement_content': 'void start()'},
        ],
      );
      expect(result.ok, isTrue);
      final text = await File('${root.path}/lib/main.dart').readAsString();
      expect(text, contains('class Aplikasi'));
      expect(text, contains('void start()'));
    });

    test('multi_edit_file all-or-nothing saat satu edit gagal', () async {
      final before = await File('${root.path}/lib/main.dart').readAsString();
      final result = await tools.toolMultiEditFile(
        root.path,
        'lib/main.dart',
        [
          {'target_content': 'class App', 'replacement_content': 'class X'},
          {'target_content': 'tidak ada', 'replacement_content': 'y'},
        ],
      );
      expect(result.ok, isFalse);
      expect(await File('${root.path}/lib/main.dart').readAsString(), before);
    });

    test('delete_file menghapus file dan menyimpan isi asli', () async {
      final result = await tools.toolDeleteFile(root.path, 'lib/main.dart');
      expect(result.ok, isTrue);
      expect(result.changeType, AgentFileChangeType.deleted);
      expect(result.originalContent, contains('class App'));
      expect(result.updatedContent, isEmpty);
      expect(await File('${root.path}/lib/main.dart').exists(), isFalse);
    });

    test('operasi file menolak path traversal', () async {
      final result = await tools.toolCreateFile(root.path, '../jahat.txt', 'x');
      expect(result.ok, isFalse);
      expect(await File('${root.parent.path}/jahat.txt').exists(), isFalse);
    });
  });

  group('Deteksi analyzer', () {
    test('project Flutter memakai flutter analyze', () async {
      await File('${root.path}/pubspec.yaml').writeAsString('name: app');
      expect(tools.detectDiagnosticsCommand(root.path), contains('flutter analyze'));
    });

    test('fetch_url hanya menerima http/https dengan host', () {
      expect(tools.isFetchableUrl('https://docs.flutter.dev'), isTrue);
      expect(tools.isFetchableUrl('http://example.com/a?b=c'), isTrue);
      expect(tools.isFetchableUrl('file:///etc/passwd'), isFalse);
      expect(tools.isFetchableUrl('javascript:alert(1)'), isFalse);
      expect(tools.isFetchableUrl('not a url'), isFalse);
    });

    test('fetch_url menolak URL tidak valid tanpa jaringan', () async {
      final result = await tools.toolFetchUrl(root.path, 'file:///etc/passwd');
      expect(result, contains('Error'));
    });

    test('project Node memakai lint/tsc', () async {
      await File('${root.path}/package.json').writeAsString('{}');
      expect(tools.detectDiagnosticsCommand(root.path), contains('npm run lint'));
    });
  });
}
