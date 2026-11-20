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

    test('buildCodeAgentSystemPrompt memuat aturan path=, tool, dan isi file',
        () {
      final prompt = buildCodeAgentSystemPrompt(
        rootName: 'demo',
        treeText: '  lib/main.dart',
        contextFiles: const {'lib/main.dart': 'void main() {}'},
        commands: const [
          WorkspaceCommandSuggestion(
              label: 'Analyze', command: 'flutter analyze'),
        ],
        projectLabel: 'Flutter / Dart',
      );
      expect(prompt.contains('path=<relative path>'), isTrue);
      expect(prompt.contains('lib/main.dart'), isTrue);
      expect(prompt.contains('flutter analyze'), isTrue);
      expect(prompt.contains('replaces the whole file'), isTrue);
      // Protokol tool harus dijelaskan supaya model tahu cara memakainya.
      expect(prompt.contains('<tool_call>'), isTrue);
      expect(prompt.contains('`read_file`'), isTrue);
      expect(prompt.contains('<edit path='), isTrue);
      // Auto-run mati → prompt melarang mengklaim sudah menjalankan perintah.
      expect(prompt.contains('approved by the user'), isTrue);
    });

    test('parseAgentToolCalls membaca JSON di dalam <tool_call>', () {
      const response = '''
Saya baca dulu filenya.
<tool_call>{"name":"read","path":"lib/main.dart","limit":80}</tool_call>
<tool_call>{"name": "grep", "arguments": {"pattern": "class .*Controller"}}
</tool_call>
''';
      final calls = parseAgentToolCalls(response);
      expect(calls, hasLength(2));
      expect(calls.first.name, 'read');
      expect(calls.first.str('path'), 'lib/main.dart');
      expect(calls.first.intOr('limit', 0), 80);
      expect(calls.last.name, 'grep');
      expect(calls.last.str('pattern'), 'class .*Controller');
    });

    test('parseAgentToolCalls mengenali blok ```json dan mengabaikan JSON lain',
        () {
      const response = '''
```json
{"name":"list","path":"lib/views"}
```

```json
{"hello":"world"}
```
''';
      final calls = parseAgentToolCalls(response);
      expect(calls, hasLength(1));
      expect(calls.single.name, 'list');
      expect(calls.single.str('path'), 'lib/views');
    });

    test('parseAgentToolCalls mengabaikan JSON rusak', () {
      const response = '<tool_call>{not json</tool_call>';
      expect(parseAgentToolCalls(response), isEmpty);
    });

    test('stripAgentToolCalls + stripAgentFileBlocks membersihkan tampilan', () {
      const response = '''
Saya perbaiki dua hal.

<tool_call>{"name":"read","path":"lib/a.dart"}</tool_call>

```dart path=lib/a.dart
void main() {}
```

```dart
final x = 1; // snippet biasa tetap tampil
```
''';
      final cleaned =
          stripAgentFileBlocks(stripAgentToolCalls(response));
      expect(cleaned.contains('tool_call'), isFalse);
      expect(cleaned.contains('void main()'), isFalse);
      expect(cleaned.contains('snippet biasa tetap tampil'), isTrue);
      expect(cleaned.contains('`lib/a.dart`'), isTrue);
    });

    test('parseAgentPatches membaca pasangan SEARCH/REPLACE', () {
      const response = '''
<edit path="lib/a.dart">
<<<<<<< SEARCH
final x = 1;
=======
final x = 2;
>>>>>>> REPLACE
</edit>
''';
      final patches = parseAgentPatches(response);
      expect(patches, hasLength(1));
      expect(patches.single.path, 'lib/a.dart');
      expect(patches.single.search.trim(), 'final x = 1;');
      expect(patches.single.replace.trim(), 'final x = 2;');
      expect(stripAgentPatches(response).trim(), isEmpty);
    });

    test('parseAgentPatches menolak path keluar workspace', () {
      const response = '''
<edit path="../evil.dart">
<<<<<<< SEARCH
a
=======
b
>>>>>>> REPLACE
</edit>
''';
      expect(parseAgentPatches(response), isEmpty);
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

  group('Rencana agent (update_plan)', () {
    test('parseAgentPlanSteps menerima daftar string', () {
      final steps = parseAgentPlanSteps(<String>['baca file', 'ubah kode']);
      expect(steps, hasLength(2));
      expect(steps.first.title, 'baca file');
      expect(steps.first.status, AgentPlanStatus.pending);
    });

    test('parseAgentPlanSteps menerima map berisi steps + status', () {
      final steps = parseAgentPlanSteps(<String, dynamic>{
        'steps': <dynamic>[
          <String, dynamic>{
            'title': 'baca',
            'status': 'done',
          },
          <String, dynamic>{
            'title': 'edit',
            'status': 'in_progress',
          },
          <String, dynamic>{
            'title': 'test',
            'status': 'pending',
          },
        ],
      });
      expect(steps, hasLength(3));
      expect(steps[0].status, AgentPlanStatus.done);
      expect(steps[1].status, AgentPlanStatus.inProgress);
      expect(steps[2].status, AgentPlanStatus.pending);
      expect(steps[0].isDone, isTrue);
    });

    test('parseAgentPlanSteps menerima teks checklist markdown', () {
      final steps = parseAgentPlanSteps(
        '- [x] selesai\n- [ ] belum\n- plain',
      );
      expect(steps, hasLength(3));
      expect(steps[0].status, AgentPlanStatus.done);
      expect(steps[1].status, AgentPlanStatus.pending);
      expect(steps[2].title, 'plain');
    });

    test('formatAgentPlan menampilkan status & nomor urut', () {
      final steps = parseAgentPlanSteps(<dynamic>[
        <String, dynamic>{'title': 'baca', 'status': 'done'},
        <String, dynamic>{'title': 'edit', 'status': 'in_progress'},
      ]);
      final text = formatAgentPlan(steps);
      expect(text, contains('[x] 1. baca'));
      expect(text, contains('[~] 2. edit'));
    });

    test('status asing jatuh ke pending', () {
      expect(parseAgentPlanStatus('membosankan'), AgentPlanStatus.pending);
      expect(parseAgentPlanStatus('SELESAI'), AgentPlanStatus.done);
    });
  });
}
