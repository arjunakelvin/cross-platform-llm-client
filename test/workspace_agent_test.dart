import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/models/workspace_models.dart';
import 'package:privatelm/services/workspace_agent.dart';

WorkspaceFile _file(String path) => WorkspaceFile(
      relativePath: path,
      size: 100,
      modified: DateTime(2026, 1, 1),
    );

void main() {
  group('Workspace agent', () {
    test('parseAgentEdits membaca blok path= beserta bahasanya', () {
      const response = '''
Perbaikan kecil pada dua file:

```dart path=lib/a.dart
void main() {}
```

```js path=web/app.js
console.log(1);
```
''';
      final edits = parseAgentEdits(response);
      expect(edits, hasLength(2));
      expect(edits.first.path, 'lib/a.dart');
      expect(edits.first.language, 'dart');
      expect(edits.first.content.trim(), 'void main() {}');
      expect(edits.last.path, 'web/app.js');
    });

    test('parseAgentEdits mendukung fallback komentar // path:', () {
      const response = '''
```dart
// path: lib/b.dart
class B {}
```
''';
      final edits = parseAgentEdits(response);
      expect(edits, hasLength(1));
      expect(edits.single.path, 'lib/b.dart');
      expect(edits.single.content.contains('class B {}'), isTrue);
    });

    test('parseAgentEdits menolak path keluar workspace', () {
      const response = '''
```dart path=../outside.dart
void x() {}
```

```dart path=C:/Windows/evil.dart
void y() {}
```
''';
      expect(parseAgentEdits(response), isEmpty);
    });

    test('parseAgentEdits: blok tanpa path diabaikan', () {
      const response = '''
```dart
void main() {}
```
''';
      expect(parseAgentEdits(response), isEmpty);
    });

    test('normalizeWorkspacePath membuang ./ dan backslash', () {
      expect(normalizeWorkspacePath('./lib\\main.dart'), 'lib/main.dart');
      expect(normalizeWorkspacePath('lib/../x.dart'), '');
      expect(normalizeWorkspacePath(''), '');
    });

    test('lineDiffStats menghitung baris ditambah / dihapus', () {
      final same = lineDiffStats('a\nb\nc', 'a\nb\nc');
      expect(same.added, 0);
      expect(same.removed, 0);

      final changed = lineDiffStats('a\nb\nc', 'a\nB\nc\nd');
      expect(changed.added, 2);
      expect(changed.removed, 1);

      final created = lineDiffStats(null, 'x\ny');
      expect(created.added, 2);
      expect(created.removed, 0);
    });

    test('parseSuggestedCommands hanya membaca baris \$ di luar code block',
        () {
      const response = '''
Jalankan:
\$ flutter analyze
```bash
\$ echo ini-di-dalam-blok
```
\$ flutter test
''';
      final commands = parseSuggestedCommands(response);
      expect(commands, ['flutter analyze', 'flutter test']);
    });

    test('detectProjectCommands mengikuti file penanda', () {
      final flutter = detectProjectCommands([
        _file('pubspec.yaml'),
        _file('lib/main.dart'),
      ]);
      expect(flutter.map((e) => e.command), contains('flutter analyze'));
      expect(flutter.map((e) => e.command), contains('flutter test'));

      final node = detectProjectCommands([
        _file('package.json'),
        _file('src/index.js'),
      ]);
      expect(node.map((e) => e.command), contains('npm install'));
      expect(node.map((e) => e.command), isNot(contains('flutter test')));
    });

    test('detectProjectLabel mengenali jenis project', () {
      expect(detectProjectLabel([_file('pubspec.yaml')]), 'Flutter / Dart');
      expect(detectProjectLabel([_file('package.json')]), 'Node.js');
      expect(detectProjectLabel([_file('Cargo.toml')]), 'Rust');
      expect(detectProjectLabel([_file('README.md')]), 'Project');
    });

    test('buildCodeAgentSystemPrompt memuat aturan path= dan isi file', () {
      final prompt = buildCodeAgentSystemPrompt(
        rootName: 'demo',
        treeText: '  lib/main.dart',
        contextFiles: const {'lib/main.dart': 'void main() {}'},
        commands: const [
          WorkspaceCommandSuggestion(
              label: 'Analyze', command: 'flutter analyze'),
        ],
      );
      expect(prompt.contains('path=<relative path>'), isTrue);
      expect(prompt.contains('lib/main.dart'), isTrue);
      expect(prompt.contains('flutter analyze'), isTrue);
      expect(prompt.contains('COMPLETE new file content'), isTrue);
    });

    test('buildWorkspaceTreeText menyebut file yang dipilih user', () {
      final tree = buildWorkspaceTreeText(
        [_file('lib/a.dart'), _file('lib/b.dart')],
        pinned: {'lib/b.dart'},
        maxChars: 50,
      );
      expect(tree.contains('lib/b.dart (dipilih user)'), isTrue);
    });
  });
}
