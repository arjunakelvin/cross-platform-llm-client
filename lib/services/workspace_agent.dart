/// Logika "coding agent" untuk fitur Workspace (tanpa `dart:io`, supaya bisa
/// dipakai di semua platform dan gampang diuji).
///
/// Tugasnya:
/// 1. Menyusun system prompt + konteks workspace yang dikirim ke model.
/// 2. Membaca usulan perubahan file dari jawaban model (blok kode ber-header
///    `path=...`).
/// 3. Menghitung statistik diff (baris ditambah/dihapus).
/// 4. Mendeteksi perintah build/test yang relevan untuk project.
library;

import 'dart:convert';

import '../models/workspace_models.dart';

/// Blok file yang diusulkan model.
class ParsedFileBlock {
  const ParsedFileBlock({
    required this.path,
    required this.content,
    required this.language,
  });

  final String path;
  final String content;
  final String language;
}

/// Satu panggilan tool dari model.
///
/// Protokolnya sengaja berbasis teks (bukan function calling native) supaya
/// jalan di semua provider yang dipakai aplikasi (OpenAI, Anthropic, Google,
/// gateway). Model menulis:
///
/// ```
/// <tool_call>{"name":"read","path":"lib/main.dart","limit":120}</tool_call>
/// ```
class AgentToolCall {
  const AgentToolCall({required this.name, this.args = const {}});

  final String name;
  final Map<String, dynamic> args;

  String str(String key, [String fallback = '']) {
    final value = args[key];
    if (value == null) return fallback;
    return value.toString();
  }

  int intOr(String key, int fallback) {
    final value = args[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  bool boolOr(String key, bool fallback) {
    final value = args[key];
    if (value is bool) return value;
    if (value is String) {
      final lower = value.toLowerCase();
      if (lower == 'true' || lower == '1' || lower == 'yes') return true;
      if (lower == 'false' || lower == '0' || lower == 'no') return false;
    }
    return fallback;
  }
}

/// Nama tool yang dikenali agent.
const Set<String> agentToolNames = {
  'read',
  'list',
  'grep',
  'glob',
  'bash',
  'write',
  // Agent Tools (file system lengkap, lihat `tool_definitions.dart`).
  'list_dir',
  'find_by_name',
  'grep_search',
  'read_file',
  'view_file_outline',
  'create_file',
  'edit_file',
  'multi_edit_file',
  'delete_file',
  'run_shell',
  'get_diagnostics',
};

/// Satu patch search/replace untuk file yang sudah ada.
class AgentPatch {
  const AgentPatch({
    required this.path,
    required this.search,
    required this.replace,
  });

  final String path;
  final String search;
  final String replace;
}

/// Cari blok `<edit path="...">` berisi pasangan SEARCH/REPLACE.
///
/// Format (sama seperti yang dipakai agent coding populer, hemat token):
///
/// ```
/// <edit path="lib/a.dart">
/// <<<<<<< SEARCH
/// baris lama
/// =======
/// baris baru
/// >>>>>>> REPLACE
/// </edit>
/// ```
List<AgentPatch> parseAgentPatches(String response) {
  final out = <AgentPatch>[];
  final tag = RegExp(
    r'<edit\s+path\s*=\s*["\u0027]([^"\u0027]+)["\u0027]\s*>([\s\S]*?)</edit>',
    caseSensitive: false,
  );
  final block = RegExp(
    r'<{5,}\s*SEARCH[^\n]*\n([\s\S]*?)\n?={5,}[^\n]*\n([\s\S]*?)\n?>{5,}\s*REPLACE',
    caseSensitive: false,
  );
  for (final match in tag.allMatches(response)) {
    final path = normalizeWorkspacePath(match.group(1) ?? '');
    if (path.isEmpty) continue;
    final body = match.group(2) ?? '';
    for (final part in block.allMatches(body)) {
      final search = part.group(1) ?? '';
      if (search.isEmpty) continue;
      out.add(AgentPatch(
        path: path,
        search: search,
        replace: part.group(2) ?? '',
      ));
    }
  }
  return out;
}

/// Buang blok `<edit>` dari teks yang ditampilkan ke user.
String stripAgentPatches(String response) => response.replaceAll(
      RegExp(
        r'<edit\s+path\s*=\s*["\u0027][^"\u0027]+["\u0027]\s*>[\s\S]*?</edit>',
        caseSensitive: false,
      ),
      '',
    );

/// Cari semua `<tool_call>{json}</tool_call>` di jawaban model.
///
/// Sebagai fallback, blok ```json yang berisi `{"name": <tool>}` juga
/// dikenali — sebagian model membungkus tool call dengan cara itu.
/// JSON rusak dilewati (lebih baik agent jalan tanpa tool daripada crash).
List<AgentToolCall> parseAgentToolCalls(String response) {
  final out = <AgentToolCall>[];
  final pattern = RegExp(
    r'<tool_call>\s*([\s\S]*?)\s*</tool_call>',
    caseSensitive: false,
  );
  for (final match in pattern.allMatches(response)) {
    final call = _callFromJson(match.group(1) ?? '');
    if (call != null) out.add(call);
  }
  if (out.isNotEmpty) return out;

  final fence = RegExp(r'```(?:json|jsonc)?\s*\n([\s\S]*?)```',
      caseSensitive: false);
  for (final match in fence.allMatches(response)) {
    final call = _callFromJson(match.group(1) ?? '');
    if (call != null) out.add(call);
  }
  return out;
}

AgentToolCall? _callFromJson(String raw) {
  final text = raw.trim();
  if (!text.startsWith('{')) return null;
  final decoded = _tryDecodeToolJson(text);
  if (decoded == null) return null;
  final name = (decoded['name'] ?? decoded['tool'] ?? '').toString().trim();
  if (name.isEmpty || !agentToolNames.contains(name.toLowerCase())) return null;
  final args = <String, dynamic>{};
  final rawArgs = decoded['arguments'] ?? decoded['args'];
  if (rawArgs is Map) {
    rawArgs.forEach((key, value) => args[key.toString()] = value);
  }
  // Argumen juga boleh ditulis sejajar dengan "name".
  decoded.forEach((key, value) {
    final k = key.toString();
    if (k == 'name' || k == 'tool' || k == 'arguments' || k == 'args') return;
    args[k] = value;
  });
  return AgentToolCall(name: name.toLowerCase(), args: args);
}

Map<String, dynamic>? _tryDecodeToolJson(String raw) {
  var text = raw.trim();
  // Model kadang membungkus JSON dengan ```json ... ```
  text = text.replaceAll(RegExp(r'^```[a-zA-Z]*\s*'), '');
  text = text.replaceAll(RegExp(r'\s*```$'), '');
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return null;
}

/// Buang blok tool dari teks yang ditampilkan ke user (tetap disimpan untuk
/// history model).
String stripAgentToolCalls(String response) {
  var text = response
      .replaceAll(
          RegExp(r'<tool_call>[\s\S]*?</tool_call>', caseSensitive: false), '')
      .replaceAll(
          RegExp(r'<tool_result>[\s\S]*?</tool_result>', caseSensitive: false),
          '');
  final fence = RegExp(r'```(?:json|jsonc)?\s*\n([\s\S]*?)```',
      caseSensitive: false);
  text = text.replaceAllMapped(
    fence,
    (match) => _callFromJson(match.group(1) ?? '') == null
        ? (match.group(0) ?? '')
        : '',
  );
  // Saat streaming, tag bisa belum tertutup. Jangan tampilkan sisa mentahnya.
  final dangling = text.indexOf('<tool_call>');
  if (dangling >= 0) text = text.substring(0, dangling);
  final danglingEdit = text.indexOf('<edit ');
  if (danglingEdit >= 0) text = text.substring(0, danglingEdit);
  return text.trim();
}

/// Buang blok kode yang punya header `path=` (isi file utuh) dari teks chat.
///
/// Di opencode, isi file tidak di-dump ke percakapan — yang muncul hanya
/// ringkasan + diff. Kartu "Usulan perubahan" sudah menampilkan diff, jadi
/// chat tidak perlu ikut menampilkan ratusan baris kode.
String stripAgentFileBlocks(String response) {
  final fence = RegExp(r'```([^\n`]*)\n([\s\S]*?)```');
  return response.replaceAllMapped(fence, (match) {
    final info = (match.group(1) ?? '').trim();
    final hasPath = RegExp(
      r'(?:path|file)\s*=\s*["\u0027]?[^"\u0027\s]+',
      caseSensitive: false,
    ).hasMatch(info);
    if (!hasPath) return match.group(0) ?? '';
    final header = RegExp(
      r'(?:path|file)\s*=\s*["\u0027]?([^"\u0027\s]+)',
      caseSensitive: false,
    ).firstMatch(info);
    final path = header?.group(1) ?? '';
    return path.isEmpty ? '' : '`$path` (isi file di kartu perubahan)';
  });
}

/// Batas ukuran konteks yang dikirim ke model (karakter, bukan token).
class WorkspaceContextBudget {
  static const int maxTreeChars = 6000;
  static const int maxFileChars = 24000;
  static const int maxTotalFileChars = 64000;
  static const int maxFiles = 6;
}

/// Berkas penanda project → perintah yang biasa dipakai.
const Map<String, List<WorkspaceCommandSuggestion>> _projectCommands = {
  'pubspec.yaml': [
    WorkspaceCommandSuggestion(
        label: 'pub get', command: 'flutter pub get'),
    WorkspaceCommandSuggestion(
        label: 'Analyze', command: 'flutter analyze'),
    WorkspaceCommandSuggestion(
        label: 'Test', command: 'flutter test'),
    WorkspaceCommandSuggestion(
        label: 'Build Windows',
        command: 'flutter build windows --release'),
  ],
  'package.json': [
    WorkspaceCommandSuggestion(label: 'Install', command: 'npm install'),
    WorkspaceCommandSuggestion(label: 'Build', command: 'npm run build'),
    WorkspaceCommandSuggestion(label: 'Test', command: 'npm test'),
  ],
  'CMakeLists.txt': [
    WorkspaceCommandSuggestion(
        label: 'Configure', command: 'cmake -S . -B build'),
    WorkspaceCommandSuggestion(
        label: 'Build', command: 'cmake --build build --config Release'),
  ],
  'Cargo.toml': [
    WorkspaceCommandSuggestion(label: 'Build', command: 'cargo build'),
    WorkspaceCommandSuggestion(label: 'Test', command: 'cargo test'),
  ],
  'go.mod': [
    WorkspaceCommandSuggestion(label: 'Build', command: 'go build ./...'),
    WorkspaceCommandSuggestion(label: 'Test', command: 'go test ./...'),
  ],
  'requirements.txt': [
    WorkspaceCommandSuggestion(
        label: 'Install', command: 'python -m pip install -r requirements.txt'),
    WorkspaceCommandSuggestion(label: 'Test', command: 'python -m pytest'),
  ],
  'pyproject.toml': [
    WorkspaceCommandSuggestion(label: 'Test', command: 'python -m pytest'),
  ],
  'Makefile': [
    WorkspaceCommandSuggestion(label: 'Build', command: 'make'),
  ],
  'composer.json': [
    WorkspaceCommandSuggestion(label: 'Install', command: 'composer install'),
  ],
  'build.gradle': [
    WorkspaceCommandSuggestion(label: 'Build', command: 'gradlew.bat build'),
  ],
};

/// Deteksi perintah build/test dari nama file di root workspace.
List<WorkspaceCommandSuggestion> detectProjectCommands(
    List<WorkspaceFile> files) {  final roots = <String>{
    for (final file in files)
      if (!file.relativePath.contains('/')) file.name.toLowerCase(),
  };
  final out = <WorkspaceCommandSuggestion>[];
  final seen = <String>{};
  for (final entry in _projectCommands.entries) {
    if (!roots.contains(entry.key.toLowerCase())) continue;
    for (final command in entry.value) {
      if (seen.add(command.command)) out.add(command);
    }
  }
  return out.take(8).toList();
}

/// Teks daftar file untuk konteks model. Dipotong supaya prompt tidak
/// membengkak; file yang dipilih user selalu disebut walau terpotong.
String buildWorkspaceTreeText(
  List<WorkspaceFile> files, {
  Set<String> pinned = const {},
  int maxChars = WorkspaceContextBudget.maxTreeChars,
}) {
  final buffer = StringBuffer();
  final pinnedList = pinned.toList()..sort();
  for (final path in pinnedList) {
    buffer.writeln('* $path (dipilih user)');
  }
  for (final file in files) {
    final line = '  ${file.relativePath}';
    if (buffer.length + line.length > maxChars) {
      buffer.writeln('… (${files.length} file total, daftar dipotong)');
      break;
    }
    buffer.writeln(line);
  }
  return buffer.toString().trimRight();
}

/// System prompt agent coding (gaya opencode: tool-first, jawaban terse,
/// perubahan sekecil mungkin).
///
/// Model diminta:
/// 1. Membaca repo lewat tool (`read`/`list`/`grep`/`glob`/`bash`) — bukan
///    menebak isi file.
/// 2. Menulis file **utuh** dengan header `path=` hanya untuk file yang
///    benar-benar berubah.
/// 3. Berhenti memanggil tool kalau informasi sudah cukup.
String buildCodeAgentSystemPrompt({
  required String rootName,
  required String treeText,
  required Map<String, String> contextFiles,
  List<WorkspaceCommandSuggestion> commands = const [],
  String projectLabel = '',
  bool autoRunCommands = false,
}) {
  final buffer = StringBuffer()
    ..writeln('You are PiercingBlow Code — a coding agent that works inside a '
        'Windows desktop app, in the style of opencode.')
    ..writeln('Project: $rootName${projectLabel.isEmpty ? '' : ' ($projectLabel)'}')
    ..writeln()
    ..writeln('## HOW YOU WORK')
    ..writeln('- Inspect first, then edit. Read the real file before you change '
        'it; never guess code that might already exist.')
    ..writeln('- Make the smallest change that fixes the actual root cause. '
        'Do not refactor unrelated code, do not rename things nobody asked '
        'about, do not add comments explaining the diff.')
    ..writeln('- Keep going until the task is done. Do not stop halfway to ask '
        '"should I continue?" — continue.')
    ..writeln('- If something is genuinely ambiguous, do the most reasonable '
        'thing and state the assumption in one line.')
    ..writeln()
    ..writeln('## AUTONOMY')
    ..writeln('- Finish the WHOLE task in this session. Do not stop after the '
        'first edit: verify, fix what is still broken, then report.')
    ..writeln('- For work with 3+ steps, call `update_plan` first, then update '
        'it after each finished step so the user can follow along.')
    ..writeln('- Verify your own work: after editing Dart run `get_diagnostics` '
        '(flutter analyze); for other stacks use their linter/test/build.')
    ..writeln('- When a tool fails, read the error, adapt (different path, '
        'pattern or command) and retry. Do not give up after one failure.')
    ..writeln('- Never claim something is done or passing unless the tool '
        'output proves it.')
    ..writeln()
    ..writeln('## THINKING')
    ..writeln('- Before answering, reason inside a think block — the same '
        'think tags the app renders as the live reasoning panel. Write that '
        'reasoning in English, even when the answer is Indonesian.')
    ..writeln('- Keep it short: what you know, what you need to check, and '
        'what you will change. Do not repeat the plan in the final answer.')
    ..writeln()
    ..writeln('## TOOLS')
    ..writeln('Call a tool by emitting one JSON object inside <tool_call> tags. '
        'You may emit several calls in one reply; results come back and you '
        'continue. Example:')
    ..writeln('<tool_call>{"name":"read_file","path":"lib/main.dart",'
        '"start_line":1,"end_line":120}</tool_call>')
    ..writeln()
    ..writeln('Inspect:')
    ..writeln('- `list_dir` {"path"?: string} — files and folders. Skips .git, '
        'node_modules, build, .dart_tool, .venv.')
    ..writeln('- `find_by_name` {"pattern": string, "directory"?: string} — '
        'find files by name/glob, e.g. "*.dart" / "lib/**/*.dart".')
    ..writeln('- `grep_search` {"query": string, "is_regex"?: bool, '
        '"include_pattern"?: string} — text/regex search; returns path, line '
        'number and the matching line.')
    ..writeln('- `read_file` {"path": string, "start_line"?: int, '
        '"end_line"?: int} — content with `[line] | text` prefixes.')
    ..writeln('- `view_file_outline` {"path": string} — classes, functions and '
        'methods with their line numbers.')
    ..writeln()
    ..writeln('Change files (write straight to disk, tracked by the diff '
        'panel — the user can Accept or Reject):')
    ..writeln('- `create_file` {"path": string, "content": string} — new file '
        'with its parent folders.')
    ..writeln('- `edit_file` {"path": string, "target_content": string, '
        '"replacement_content": string} — replace one exact block. Empty '
        'replacement deletes that block; target must match byte-for-byte.')
    ..writeln('- `multi_edit_file` {"path": string, "edits": '
        '[{"target_content": string, "replacement_content": string}]} — '
        'sequential edits, all-or-nothing.')
    ..writeln('- `delete_file` {"path": string} — delete a file; the old '
        'content is kept in the diff panel for undo.')
    ..writeln()
    ..writeln('Execute and verify:')
    ..writeln('- `run_shell` {"command": string, "working_dir"?: string, '
        '"timeout_seconds"?: int} — streaming stdout/stderr, returns exit '
        'code. Risky commands (rm, del, sudo, format, mkfs) need user '
        'approval.')
    ..writeln('- `get_diagnostics` {} — run the project analyzer '
        '(flutter analyze / npm run lint / cargo check / …) and return '
        'errors so you can fix your own code.')
    ..writeln('- `update_plan` {"steps": [{"title": string, "status": '
        '"pending"|"in_progress"|"done"|"skipped"}]} — publish a step-by-step '
        'plan and refresh it as you complete each step.')
    ..writeln('- `fetch_url` {"url": string, "max_chars"?: int} — fetch a '
        'public http(s) page (docs, changelog, API reference) as readable '
        'text when you need information that is not in the repo.');
  buffer.writeln(autoRunCommands
      ? '  Commands you request are executed immediately; you get the real '
          'output and exit code. Use this for build/test/analyze.'
      : '  Commands are queued / approved by the user first; if you do NOT '
          'receive output, never claim you ran something.');
  buffer
    ..writeln()
    ..writeln('## EDITS')
    ..writeln('Prefer `create_file` / `edit_file` / `multi_edit_file` / '
        '`delete_file`: they write to disk and appear in the diff panel where '
        'the user accepts or rejects them.')
    ..writeln('Fallbacks if your provider mangles JSON: a fenced block with '
        '`path=<relative path>` replaces the whole file, and an `<edit>` tag '
        'applies a SEARCH/REPLACE patch. Example:')
    ..writeln('```dart path=lib/example.dart')
    ..writeln('// full file content')
    ..writeln('```')
    ..writeln('To change part of an existing file, prefer a patch — it is '
        'cheaper and safer:')
    ..writeln('<edit path="lib/a.dart">')
    ..writeln('<<<<<<< SEARCH')
    ..writeln('exact lines that are in the file right now')
    ..writeln('=======')
    ..writeln('replacement lines')
    ..writeln('>>>>>>> REPLACE')
    ..writeln('</edit>')
    ..writeln('SEARCH must match the file byte-for-byte (copy from '
        '`read_file` output, without the `[line] | ` prefix). One <edit> tag '
        'may contain several SEARCH/REPLACE pairs.')
    ..writeln('Rules:')
    ..writeln('- Always the full file when you use a `path=` block, never a '
        'partial patch, never "...".')
    ..writeln('- Never rewrite a file you did not change.')
    ..writeln('- Paths are relative to the project root, forward slashes only.')
    ..writeln('- Do not ask for permission in text: write the change with a '
        'tool, the user reviews it in the diff panel.')
    ..writeln()
    ..writeln('## ANSWER STYLE')
    ..writeln('- Indonesian, terse, no filler and no "Baik, saya akan..." '
        'preamble.')
    ..writeln('- Explain the cause and the fix in a few short lines. The diff '
        'card already shows the code, so do not repeat file contents in the '
        'chat.');
  if (commands.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('## PROJECT COMMANDS')
      ..writeln(commands.map((c) => '- `${c.command}` (${c.label})').join('\n'));
  }
  buffer
    ..writeln()
    ..writeln('## WORKSPACE FILES')
    ..writeln(treeText.isEmpty ? '(empty)' : treeText);
  if (contextFiles.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('## FILES THE USER PUT IN CONTEXT (current, on disk)');
    for (final entry in contextFiles.entries) {
      buffer
        ..writeln()
        ..writeln('--- ${entry.key} ---')
        ..writeln(entry.value);
    }
  }
  return buffer.toString();
}

/// Ambil usulan file dari jawaban model.
///
/// Mendukung info string `path=lib/a.dart`, `file=lib/a.dart`, serta fallback
/// baris pertama di dalam blok: `// path: lib/a.dart` (atau `#`).
List<ParsedFileBlock> parseAgentEdits(String response) {
  final blocks = <ParsedFileBlock>[];
  final seen = <String>{};
  final fence = RegExp(r'```([^\n`]*)\n([\s\S]*?)```');
  for (final match in fence.allMatches(response)) {
    final info = (match.group(1) ?? '').trim();
    var body = match.group(2) ?? '';
    if (body.trim().isEmpty) continue;

    var language = info.split(RegExp(r'\s+')).first.trim();
    var path = '';

    final header = RegExp(
      r'(?:path|file)\s*=\s*["\u0027]?([^"\u0027\s]+)',
      caseSensitive: false,
    ).firstMatch(info);
    if (header != null) path = header.group(1) ?? '';

    if (path.isEmpty) {
      // Fallback: komentar path di baris pertama isi blok.
      final firstLine = body.split('\n').first.trim();
      final comment = RegExp(
        r'^(?://|#|<!--|--|;)\s*(?:path|file)\s*[:=]\s*([^\s>]+)',
        caseSensitive: false,
      ).firstMatch(firstLine);
      if (comment != null) {
        path = comment.group(1) ?? '';
        body = body.split('\n').skip(1).join('\n');
      }
    }
    if (path.isEmpty) continue;

    final normalized = normalizeWorkspacePath(path);
    if (normalized.isEmpty) continue;
    if (normalized.split('/').last.contains('.')) {
      final ext = normalized.split('.').last.toLowerCase();
      if (language.isEmpty ||
          language == 'plaintext' ||
          language == normalized.split('.').last) {
        language = ext;
      }
    }
    if (!seen.add(normalized)) {
      blocks.removeWhere((b) => b.path == normalized);
    }
    blocks.add(ParsedFileBlock(
      path: normalized,
      content: body.replaceFirst(RegExp(r'\n$'), ''),
      language: language,
    ));
  }
  return blocks;
}

/// Baris perintah yang disarankan model (`$ flutter test`).
List<String> parseSuggestedCommands(String response) {
  final out = <String>[];
  final lines = response.split('\n');
  var inFence = false;
  for (final raw in lines) {
    final line = raw.trim();
    if (line.startsWith('```')) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    if (line.startsWith('\$ ') && line.length > 3) {
      final command = line.substring(2).trim();
      if (command.isNotEmpty && !out.contains(command)) out.add(command);
    }
  }
  return out.take(6).toList();
}

/// Normalisasi path relatif: buang `./`, backslash, dan tolak path keluar
/// workspace (`..`, absolute, drive letter).
String normalizeWorkspacePath(String raw) {
  var path = raw.trim().replaceAll('\\', '/');
  if (path.startsWith('```')) path = path.substring(3);
  path = path.replaceAll(RegExp(r'^[`"\u0027]+'), '');
  path = path.replaceAll(RegExp(r'[`"\u0027]+$'), '');
  path = path.replaceAll(RegExp(r'^\./+'), '');
  path = path.replaceAll(RegExp(r'/+$'), '');
  if (path.isEmpty) return '';
  if (path.startsWith('/')) return '';
  if (RegExp(r'^[A-Za-z]:').hasMatch(path)) return '';
  final parts = path.split('/');
  final clean = <String>[];
  for (final part in parts) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') return '';
    clean.add(part);
  }
  return clean.join('/');
}

/// Statistik diff sederhana (baris ditambah / dihapus) memakai LCS.
///
/// Kalau file terlalu besar, hitung kasar dari jumlah baris supaya UI tetap
/// responsif.
({int added, int removed}) lineDiffStats(String? before, String after) {
  final oldLines = (before ?? '').split('\n');
  final newLines = after.split('\n');
  if (before == null) return (added: newLines.length, removed: 0);
  const cap = 1200;
  if (oldLines.length > cap || newLines.length > cap) {
    final delta = newLines.length - oldLines.length;
    return (
      added: delta > 0 ? delta : 0,
      removed: delta < 0 ? -delta : 0,
    );
  }
  final oldT = [for (final l in oldLines) l.trimRight()];
  final newT = [for (final l in newLines) l.trimRight()];
  var prev = List<int>.filled(newT.length + 1, 0);
  for (var i = 1; i <= oldT.length; i++) {
    final current = List<int>.filled(newT.length + 1, 0);
    for (var j = 1; j <= newT.length; j++) {
      current[j] = oldT[i - 1] == newT[j - 1]
          ? prev[j - 1] + 1
          : (prev[j] > current[j - 1] ? prev[j] : current[j - 1]);
    }
    prev = current;
  }
  final same = prev[newT.length];
  return (
    added: newT.length - same,
    removed: oldT.length - same,
  );
}

/// Bahasa untuk syntax highlight dari nama file.
String languageForPath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return 'plaintext';
  return path.substring(dot + 1).toLowerCase();
}

/// Label jenis project untuk header tab Code.
String detectProjectLabel(List<WorkspaceFile> files) {
  final roots = <String>{
    for (final file in files)
      if (!file.relativePath.contains('/')) file.name.toLowerCase(),
  };
  if (roots.contains('pubspec.yaml')) return 'Flutter / Dart';
  if (roots.contains('package.json')) return 'Node.js';
  if (roots.contains('cargo.toml')) return 'Rust';
  if (roots.contains('go.mod')) return 'Go';
  if (roots.contains('pyproject.toml') || roots.contains('requirements.txt')) {
    return 'Python';
  }
  if (roots.contains('cmakelists.txt')) return 'CMake / C++';
  if (roots.contains('build.gradle') || roots.contains('settings.gradle')) {
    return 'Android / Gradle';
  }
  if (roots.contains('composer.json')) return 'PHP';
  if (roots.contains('makefile')) return 'Make';
  return 'Project';
}

// ── Rencana kerja agent (mirip todo list opencode) ───────────────────────

/// Status satu langkah rencana agent.
enum AgentPlanStatus { pending, inProgress, done, skipped }

/// Satu langkah rencana kerja agent.
class AgentPlanStep {
  const AgentPlanStep({
    required this.title,
    this.status = AgentPlanStatus.pending,
  });

  final String title;
  final AgentPlanStatus status;

  bool get isDone => status == AgentPlanStatus.done;
}

/// Terjemahkan status bebas dari model ke [AgentPlanStatus].
AgentPlanStatus parseAgentPlanStatus(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'done':
    case 'complete':
    case 'completed':
    case 'finished':
    case 'selesai':
    case 'x':
      return AgentPlanStatus.done;
    case 'in_progress':
    case 'in-progress':
    case 'inprogress':
    case 'active':
    case 'current':
    case 'doing':
    case 'sedang':
    case 'proses':
      return AgentPlanStatus.inProgress;
    case 'skipped':
    case 'skip':
    case 'cancelled':
    case 'canceled':
    case 'batal':
      return AgentPlanStatus.skipped;
    default:
      return AgentPlanStatus.pending;
  }
}

/// Parse argumen `update_plan` dari model.
List<AgentPlanStep> parseAgentPlanSteps(dynamic raw) {
  dynamic source = raw;
  if (source is Map) {
    source = source['steps'] ?? source['plan'] ?? source['items'] ?? source;
  }
  final out = <AgentPlanStep>[];
  if (source is String) {
    for (final line in source.split('\n')) {
      var text = line.trim();
      if (text.isEmpty) continue;
      var status = AgentPlanStatus.pending;
      final checkbox = RegExp(r'^[-*]\s*\[( |x|X)\]\s*(.+)$').firstMatch(text);
      if (checkbox != null) {
        status = (checkbox.group(1) ?? '').toLowerCase() == 'x'
            ? AgentPlanStatus.done
            : AgentPlanStatus.pending;
        text = checkbox.group(2) ?? '';
      } else {
        text = text.replaceFirst(RegExp(r'^[-*]\s*'), '');
      }
      if (text.trim().isEmpty) continue;
      out.add(AgentPlanStep(title: text.trim(), status: status));
    }
  } else if (source is List) {
    for (final item in source) {
      if (item is String) {
        final title = item.trim();
        if (title.isEmpty) continue;
        out.add(AgentPlanStep(title: title));
      } else if (item is Map) {
        final title = (item['title'] ??
                item['content'] ??
                item['step'] ??
                item['task'] ??
                item['text'] ??
                '')
            .toString()
            .trim();
        if (title.isEmpty) continue;
        out.add(AgentPlanStep(
          title: title,
          status: parseAgentPlanStatus((item['status'] ?? '').toString()),
        ));
      }
    }
  }
  return out.take(20).toList(growable: false);
}

const List<String> _planStatusMarks = <String>['[ ]', '[~]', '[x]', '[-]'];

/// Format rencana sebagai teks untuk hasil tool / prompt.
String formatAgentPlan(List<AgentPlanStep> steps) {
  final buffer = StringBuffer();
  for (var i = 0; i < steps.length; i++) {
    final step = steps[i];
    final mark = _planStatusMarks[step.status.index];
    buffer.writeln('$mark ${i + 1}. ${step.title}');
  }
  return buffer.toString().trimRight();
}



