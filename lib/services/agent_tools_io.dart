// Implementasi native (desktop) untuk 11 tool coding agent.
//
// File ini hanya diimpor lewat conditional import `dart.library.io`, jadi build
// web tidak pernah menyentuh `dart:io`. Versi web memakai
// `agent_tools_stub.dart` yang mengembalikan pesan "khusus desktop".
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../models/workspace_models.dart';
import 'agent_tools_types.dart';
import 'workspace_agent.dart' show lineDiffStats;
import 'workspace_files_io.dart';

/// Batas ukuran file teks yang boleh dibaca tool agent.
const int agentMaxReadBytes = 600000;

/// Batas jumlah hasil pencarian.
const int agentMaxSearchHits = 200;

/// Resolusi path relatif menjadi path absolut yang DIJAMIN berada di dalam
/// root workspace. Mengembalikan `null` kalau path keluar dari root
/// (path traversal, absolute path, drive letter, dsb).
String? resolveAgentPath(String root, String relative) {
  var rel = relative.replaceAll('\\', '/').trim();
  if (rel.isEmpty) rel = '.';
  if (rel.startsWith('/')) return null;
  if (RegExp(r'^[a-zA-Z]:').hasMatch(rel)) return null;
  final segments = <String>[];
  for (final part in rel.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (segments.isEmpty) return null;
      segments.removeLast();
      continue;
    }
    segments.add(part);
  }
  final rootAbs = Directory(root).absolute.path.replaceAll('\\', '/');
  final joined = joinWorkspacePath(root, segments.join('/'));
  final absolute = File(joined).absolute.path.replaceAll('\\', '/');
  final isWindows = Platform.isWindows;
  final rootCmp = isWindows ? rootAbs.toLowerCase() : rootAbs;
  final absCmp = isWindows ? absolute.toLowerCase() : absolute;
  if (absCmp == rootCmp || absCmp == rootCmp.replaceAll(RegExp(r'/$'), '')) {
    return joined;
  }
  if (!absCmp.startsWith('$rootCmp/')) return null;
  return joined;
}

String _relativeOf(String root, String absolute) {
  final rootAbs = Directory(root).absolute.path;
  var rel = absolute.substring(rootAbs.length);
  rel = rel.replaceAll('\\', '/');
  while (rel.startsWith('/')) {
    rel = rel.substring(1);
  }
  return rel;
}

String _globToRegExp(String glob) {
  final normalized = glob.replaceAll('\\', '/');
  final buffer = StringBuffer('^');
  for (var i = 0; i < normalized.length; i++) {
    final ch = normalized[i];
    if (ch == '*') {
      if (i + 1 < normalized.length && normalized[i + 1] == '*') {
        i++;
        if (i + 1 < normalized.length && normalized[i + 1] == '/') {
          i++;
          buffer.write('(?:.*/)?');
        } else {
          buffer.write('.*');
        }
      } else {
        buffer.write('[^/]*');
      }
    } else if (ch == '?') {
      buffer.write('[^/]');
    } else {
      buffer.write(RegExp.escape(ch));
    }
  }
  buffer.write(r'$');
  return buffer.toString();
}

bool _isIgnoredDir(String name) => workspaceIgnoredDirs.contains(name);

bool _isTextPath(String path) {
  final name = path.split(RegExp(r'[/\\]')).last;
  if (name == 'Dockerfile' ||
      name == 'Makefile' ||
      name == 'LICENSE' ||
      name == 'VERSION' ||
      name == 'Procfile') {
    return true;
  }
  final dot = name.lastIndexOf('.');
  if (dot < 0) return false;
  return workspaceTextExtensions.contains(name.substring(dot + 1).toLowerCase());
}

// ── list_dir ──────────────────────────────────────────────────────────────

Future<String> toolListDir(String root, String path) async {
  final abs = resolveAgentPath(root, path.isEmpty ? '.' : path);
  if (abs == null) return 'Error: path "$path" keluar dari workspace.';
  final dir = Directory(abs);
  if (!await dir.exists()) {
    return 'Error: folder "${path.isEmpty ? '.' : path}" tidak ditemukan.';
  }
  final entries = await dir.list(followLinks: false).toList();
  entries.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
  final out = <String>[];
  for (final entry in entries) {
    final name = entry.path.split(RegExp(r'[/\\]')).last;
    if (entry is Directory) {
      if (name.startsWith('.') && name != '.github') continue;
      if (_isIgnoredDir(name)) continue;
      out.add('$name/');
    } else {
      out.add(name);
    }
    if (out.length >= 400) {
      out.add('… (daftar dipotong)');
      break;
    }
  }
  if (out.isEmpty) return 'Folder "${path.isEmpty ? '.' : path}" kosong.';
  return 'Folder: ${path.isEmpty ? '.' : path}\n${out.join('\n')}';
}

// ── find_by_name ──────────────────────────────────────────────────────────

Future<String> toolFindByName(
  String root,
  String pattern, {
  String directory = '',
}) async {
  final needle = pattern.trim();
  if (needle.isEmpty) return 'Error: `find_by_name` butuh "pattern".';
  final base = resolveAgentPath(root, directory.isEmpty ? '.' : directory);
  if (base == null) return 'Error: directory "$directory" keluar dari workspace.';
  if (!await Directory(base).exists()) {
    return 'Error: directory "$directory" tidak ditemukan.';
  }
  final regex = RegExp(_globToRegExp(needle), caseSensitive: false);
  final nameOnly = !needle.contains('/') && !needle.contains('\\');
  final matches = <String>[];
  Future<void> walk(Directory current) async {
    if (matches.length >= agentMaxSearchHits) return;
    List<FileSystemEntity> entries;
    try {
      entries = await current.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    entries.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    for (final entry in entries) {
      if (matches.length >= agentMaxSearchHits) return;
      final name = entry.path.split(RegExp(r'[/\\]')).last;
      if (entry is Directory) {
        if (name.startsWith('.') && name != '.github') continue;
        if (_isIgnoredDir(name)) continue;
        await walk(entry);
      } else if (entry is File) {
        final rel = _relativeOf(root, entry.path);
        final target = nameOnly ? name : rel;
        if (regex.hasMatch(target)) matches.add(rel);
      }
    }
  }

  await walk(Directory(base));
  if (matches.isEmpty) return 'Tidak ada file cocok "$pattern".';
  final more = matches.length >= agentMaxSearchHits ? '\n… (dipotong)' : '';
  return 'Cocok "$pattern" (${matches.length}):\n${matches.join('\n')}$more';
}

// ── grep_search ───────────────────────────────────────────────────────────

List<String> _grepSync((String, String, bool, String) request) {
  final (root, query, isRegex, includePattern) = request;
  final dir = Directory(root);
  if (!dir.existsSync()) return const [];
  RegExp regex;
  try {
    regex = isRegex
        ? RegExp(query, caseSensitive: false)
        : RegExp(RegExp.escape(query), caseSensitive: false);
  } catch (_) {
    regex = RegExp(RegExp.escape(query), caseSensitive: false);
  }
  final include = includePattern.trim().isEmpty
      ? null
      : RegExp(_globToRegExp(includePattern.trim()), caseSensitive: false);
  final hits = <String>[];

  void walk(Directory current) {
    if (hits.length >= agentMaxSearchHits) return;
    List<FileSystemEntity> entries;
    try {
      entries = current.listSync(followLinks: false);
    } catch (_) {
      return;
    }
    for (final entry in entries) {
      if (hits.length >= agentMaxSearchHits) return;
      final name = entry.path.split(RegExp(r'[/\\]')).last;
      if (entry is Directory) {
        if (name.startsWith('.') && name != '.github') continue;
        if (_isIgnoredDir(name)) continue;
        walk(entry);
      } else if (entry is File) {
        final rel = _relativeOf(root, entry.path);
        if (!_isTextPath(rel)) continue;
        if (include != null) {
          final name = rel.split('/').last;
          if (!include.hasMatch(rel) && !include.hasMatch(name)) continue;
        }
        int size;
        try {
          size = entry.statSync().size;
        } catch (_) {
          continue;
        }
        if (size <= 0 || size > agentMaxReadBytes) continue;
        String text;
        try {
          text = utf8.decode(entry.readAsBytesSync(), allowMalformed: true);
        } catch (_) {
          continue;
        }
        final lines = text.split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (!regex.hasMatch(lines[i])) continue;
          final preview = lines[i].trim();
          hits.add('$rel:${i + 1}: '
              '${preview.length > 160 ? '${preview.substring(0, 160)}…' : preview}');
          if (hits.length >= agentMaxSearchHits) return;
        }
      }
    }
  }

  walk(dir);
  return hits;
}

Future<String> toolGrepSearch(
  String root,
  String query, {
  bool isRegex = false,
  String includePattern = '',
}) async {
  if (query.trim().isEmpty) return 'Error: `grep_search` butuh "query".';
  List<String> hits;
  try {
    hits = await Isolate.run(
      () => _grepSync((root, query, isRegex, includePattern)),
    );
  } catch (_) {
    hits = _grepSync((root, query, isRegex, includePattern));
  }
  if (hits.isEmpty) {
    return 'Tidak ada hasil untuk "${query.trim()}".';
  }
  final more = hits.length >= agentMaxSearchHits ? '\n… (dipotong)' : '';
  return 'Hasil "${query.trim()}" (${hits.length}):\n${hits.join('\n')}$more';
}

// ── read_file ─────────────────────────────────────────────────────────────

Future<String> toolReadFile(
  String root,
  String path, {
  int? startLine,
  int? endLine,
}) async {
  final abs = resolveAgentPath(root, path);
  if (abs == null) return 'Error: path "$path" keluar dari workspace.';
  final file = File(abs);
  if (!await file.exists()) return 'Error: file "$path" tidak ditemukan.';
  final text = await readWorkspaceText(abs, maxBytes: agentMaxReadBytes);
  if (text == null) return 'Error: "$path" tidak bisa dibaca (biner/terkunci).';
  final lines = text.split('\n');
  var start = (startLine ?? 1);
  if (start < 1) start = 1;
  var end = endLine ?? lines.length;
  if (end > lines.length) end = lines.length;
  if (start > lines.length) {
    return 'Error: start_line $start di luar file '
        '("$path" punya ${lines.length} baris).';
  }
  if (end < start) end = start;
  final buffer = StringBuffer()
    ..writeln('File: $path (${lines.length} baris)');
  for (var i = start - 1; i < end; i++) {
    buffer.writeln('[${i + 1}] | ${lines[i]}');
  }
  if (end < lines.length) {
    buffer.writeln('… ${lines.length - end} baris lagi. '
        'Lanjut dengan start_line=${end + 1}.');
  }
  return buffer.toString();
}

// ── view_file_outline ─────────────────────────────────────────────────────

final List<RegExp> _outlinePatterns = [
  RegExp(r'^\s*(?:abstract\s+|sealed\s+|base\s+|final\s+|interface\s+)?'
      r'(class|mixin|enum|extension|struct|interface|trait)\s+([A-Za-z_]\w*)'),
  RegExp(r'^\s*(?:export\s+)?(?:async\s+)?function\s+([A-Za-z_$][\w$]*)\s*\('),
  RegExp(r'^\s*(?:export\s+)?(?:abstract\s+)?class\s+([A-Za-z_$][\w$]*)'),
  RegExp(r'^\s*(?:async\s+)?def\s+([A-Za-z_]\w*)\s*\('),
  RegExp(r'^\s*(?:public|private|protected|static|final|override|'
      r'Future<[^>]*>|void|[A-Z][\w<>?, ]*)\s+([a-zA-Z_]\w*)\s*\('),
  RegExp(r'^\s*(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*'
      r'(?:async\s*)?\('),
];

Future<String> toolViewFileOutline(String root, String path) async {
  final abs = resolveAgentPath(root, path);
  if (abs == null) return 'Error: path "$path" keluar dari workspace.';
  final text = await readWorkspaceText(abs, maxBytes: agentMaxReadBytes);
  if (text == null) return 'Error: "$path" tidak bisa dibaca.';
  final lines = text.split('\n');
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim().isEmpty) continue;
    if (line.length - line.trimLeft().length > 8) continue;
    for (final pattern in _outlinePatterns) {
      final match = pattern.firstMatch(line);
      if (match == null) continue;
      out.add('[${i + 1}] ${line.trim()}');
      break;
    }
    if (out.length >= 400) {
      out.add('… (dipotong)');
      break;
    }
  }
  if (out.isEmpty) return 'Tidak ada deklarasi yang terdeteksi di "$path".';
  return 'Outline $path (${lines.length} baris):\n${out.join('\n')}';
}

// ── create_file / edit_file / multi_edit_file / delete_file ───────────────

Future<AgentFileOpResult> toolCreateFile(
  String root,
  String path,
  String content,
) async {
  final abs = resolveAgentPath(root, path);
  if (abs == null) {
    return AgentFileOpResult.failed('Error: path "$path" keluar dari workspace.');
  }
  final file = File(abs);
  if (await file.exists()) {
    return AgentFileOpResult.failed(
        'Error: "$path" sudah ada. Pakai `edit_file` untuk mengubahnya.');
  }
  try {
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
  } catch (error) {
    return AgentFileOpResult.failed('Error menulis "$path": $error');
  }
  final rel = _relativeOf(root, abs);
  final stats = lineDiffStats(null, content);
  return AgentFileOpResult(
    ok: true,
    output: 'Dibuat $rel (${content.split('\n').length} baris) — '
        'tersimpan di disk, bisa di-reject lewat Diff Tracker.',
    relativePath: rel,
    originalContent: '',
    updatedContent: content,
    changeType: AgentFileChangeType.created,
    added: stats.added,
    removed: stats.removed,
  );
}

/// Cari `target` di [source] dan ganti dengan [replacement].
///
/// Pencocokan pertama persis (byte-for-byte). Kalau gagal, dicoba pencocokan
/// per baris dengan `trimRight` supaya toleran terhadap spasi akhir baris.
({String text, bool ok}) _replaceBlock(
  String source,
  String target,
  String replacement,
) {
  if (target.isEmpty) return (text: source, ok: false);
  final index = source.indexOf(target);
  if (index >= 0) {
    return (
      text: source.replaceRange(index, index + target.length, replacement),
      ok: true,
    );
  }
  final sourceLines = source.split('\n');
  final needle = target.split('\n').map((line) => line.trimRight()).toList();
  while (needle.isNotEmpty && needle.last.trim().isEmpty) {
    needle.removeLast();
  }
  if (needle.isEmpty) return (text: source, ok: false);
  final haystack = sourceLines.map((line) => line.trimRight()).toList();
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var matches = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matches = false;
        break;
      }
    }
    if (!matches) continue;
    final replacementLines = replacement.split('\n');
    if (replacementLines.isNotEmpty && replacementLines.last.trim().isEmpty) {
      replacementLines.removeLast();
    }
    final merged = <String>[
      ...sourceLines.sublist(0, i),
      ...replacementLines,
      ...sourceLines.sublist(i + needle.length),
    ];
    return (text: merged.join('\n'), ok: true);
  }
  return (text: source, ok: false);
}

Future<AgentFileOpResult> toolEditFile(
  String root,
  String path,
  String target,
  String replacement,
) async {
  final abs = resolveAgentPath(root, path);
  if (abs == null) {
    return AgentFileOpResult.failed('Error: path "$path" keluar dari workspace.');
  }
  final file = File(abs);
  if (!await file.exists()) {
    return AgentFileOpResult.failed(
        'Error: "$path" tidak ditemukan. Pakai `create_file` untuk file baru.');
  }
  final original = await readWorkspaceText(abs, maxBytes: agentMaxReadBytes);
  if (original == null) {
    return AgentFileOpResult.failed('Error: "$path" tidak bisa dibaca.');
  }
  final result = _replaceBlock(original, target, replacement);
  if (!result.ok) {
    return AgentFileOpResult.failed(
        'Error: target_content tidak cocok persis di "$path". '
        'Baca ulang file dengan `read_file`, lalu salin blok yang ingin '
        'diganti tanpa prefix nomor baris.');
  }
  try {
    await file.writeAsString(result.text, flush: true);
  } catch (error) {
    return AgentFileOpResult.failed('Error menulis "$path": $error');
  }
  final rel = _relativeOf(root, abs);
  final stats = lineDiffStats(original, result.text);
  return AgentFileOpResult(
    ok: true,
    output: 'Diubah $rel (+${stats.added}/-${stats.removed}) — '
        'tersimpan di disk, bisa di-reject lewat Diff Tracker.',
    relativePath: rel,
    originalContent: original,
    updatedContent: result.text,
    changeType: AgentFileChangeType.modified,
    added: stats.added,
    removed: stats.removed,
  );
}

Future<AgentFileOpResult> toolMultiEditFile(
  String root,
  String path,
  List<Map<String, String>> edits,
) async {
  final abs = resolveAgentPath(root, path);
  if (abs == null) {
    return AgentFileOpResult.failed('Error: path "$path" keluar dari workspace.');
  }
  final file = File(abs);
  if (!await file.exists()) {
    return AgentFileOpResult.failed('Error: "$path" tidak ditemukan.');
  }
  final original = await readWorkspaceText(abs, maxBytes: agentMaxReadBytes);
  if (original == null) {
    return AgentFileOpResult.failed('Error: "$path" tidak bisa dibaca.');
  }
  var text = original;
  var applied = 0;
  for (var i = 0; i < edits.length; i++) {
    final target = edits[i]['target_content'] ?? '';
    final replacement = edits[i]['replacement_content'] ?? '';
    final result = _replaceBlock(text, target, replacement);
    if (!result.ok) {
      return AgentFileOpResult.failed(
          'Error: edit #${i + 1} gagal — target_content tidak cocok di '
          '"$path". Tidak ada perubahan yang ditulis.');
    }
    text = result.text;
    applied++;
  }
  if (applied == 0) {
    return const AgentFileOpResult.failed('Error: "edits" kosong.');
  }
  try {
    await file.writeAsString(text, flush: true);
  } catch (error) {
    return AgentFileOpResult.failed('Error menulis "$path": $error');
  }
  final rel = _relativeOf(root, abs);
  final stats = lineDiffStats(original, text);
  return AgentFileOpResult(
    ok: true,
    output: 'Diubah $rel ($applied edit, +${stats.added}/-${stats.removed}) — '
        'tersimpan di disk, bisa di-reject lewat Diff Tracker.',
    relativePath: rel,
    originalContent: original,
    updatedContent: text,
    changeType: AgentFileChangeType.modified,
    added: stats.added,
    removed: stats.removed,
  );
}

Future<AgentFileOpResult> toolDeleteFile(String root, String path) async {
  final abs = resolveAgentPath(root, path);
  if (abs == null) {
    return AgentFileOpResult.failed('Error: path "$path" keluar dari workspace.');
  }
  final file = File(abs);
  if (!await file.exists()) {
    return AgentFileOpResult.failed('Error: "$path" tidak ditemukan.');
  }
  final original = await readWorkspaceText(abs, maxBytes: agentMaxReadBytes);
  try {
    await file.delete();
  } catch (error) {
    return AgentFileOpResult.failed('Error menghapus "$path": $error');
  }
  final rel = _relativeOf(root, abs);
  return AgentFileOpResult(
    ok: true,
    output: 'Dihapus $rel — isi asli disimpan di Diff Tracker untuk undo.',
    relativePath: rel,
    originalContent: original ?? '',
    updatedContent: '',
    changeType: AgentFileChangeType.deleted,
    added: 0,
    removed: original == null ? 0 : original.split('\n').length,
  );
}

// ── run_shell ─────────────────────────────────────────────────────────────

Process? _activeProcess;

/// Hentikan perintah shell yang sedang berjalan (tombol Stop di UI).
void cancelRunningShell() {
  try {
    _activeProcess?.kill(ProcessSignal.sigkill);
  } catch (_) {}
  _activeProcess = null;
}

Future<CommandResult> toolRunShell(
  String root,
  String command, {
  String workingDir = '',
  int timeoutSeconds = 30,
  void Function(String chunk)? onOutput,
}) async {
  final base = resolveAgentPath(root, workingDir.isEmpty ? '.' : workingDir);
  if (base == null) {
    return CommandResult(
      command: command,
      output: 'Error: working_dir "$workingDir" keluar dari workspace.',
      exitCode: -1,
      durationMs: 0,
    );
  }
  final started = DateTime.now();
  final buffer = StringBuffer();
  var timedOut = false;
  Timer? timer;
  try {
    final isWindows = Platform.isWindows;
    final process = await Process.start(
      isWindows ? 'cmd.exe' : '/bin/sh',
      isWindows ? ['/c', command] : ['-c', command],
      workingDirectory: base,
      runInShell: false,
    );
    _activeProcess = process;
    const decoder = Utf8Decoder(allowMalformed: true);
    void handle(List<int> data) {
      final text = decoder.convert(data);
      if (text.isEmpty) return;
      buffer.write(text);
      onOutput?.call(text);
    }

    final stdoutDone = process.stdout.listen(handle).asFuture<void>();
    final stderrDone = process.stderr.listen(handle).asFuture<void>();
    final timeout = timeoutSeconds <= 0 ? 30 : timeoutSeconds;
    timer = Timer(Duration(seconds: timeout), () {
      timedOut = true;
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {}
    });
    final exitCode = await process.exitCode;
    await Future.wait([stdoutDone, stderrDone]).timeout(
      const Duration(seconds: 5),
      onTimeout: () => const [],
    );
    return CommandResult(
      command: command,
      output: buffer.toString().trim(),
      exitCode: timedOut ? -1 : exitCode,
      durationMs: DateTime.now().difference(started).inMilliseconds,
      timedOut: timedOut,
    );
  } catch (error) {
    return CommandResult(
      command: command,
      output: 'Gagal menjalankan perintah: $error',
      exitCode: -1,
      durationMs: DateTime.now().difference(started).inMilliseconds,
    );
  } finally {
    timer?.cancel();
    _activeProcess = null;
  }
}

// ── get_diagnostics ───────────────────────────────────────────────────────

/// Perintah analisis statis yang cocok untuk project di [root].
String detectDiagnosticsCommand(String root) {
  bool has(String name) => File(joinWorkspacePath(root, name)).existsSync();
  if (has('pubspec.yaml')) return 'flutter analyze --no-pub';
  if (has('package.json')) return 'npm run lint --if-present';
  if (has('tsconfig.json')) return 'npx tsc --noEmit';
  if (has('Cargo.toml')) return 'cargo check';
  if (has('go.mod')) return 'go vet ./...';
  if (has('pyproject.toml') || has('requirements.txt')) {
    return 'python -m compileall -q .';
  }
  if (has('CMakeLists.txt')) return 'cmake --build build --config Release';
  return 'echo "Tidak ada static analyzer yang terdeteksi untuk project ini."';
}

Future<CommandResult> toolGetDiagnostics(
  String root, {
  void Function(String chunk)? onOutput,
}) {
  final command = detectDiagnosticsCommand(root);
  return toolRunShell(
    root,
    command,
    timeoutSeconds: 240,
    onOutput: onOutput,
  );
}

// ── fetch_url ─────────────────────────────────────────────────────────────

/// Validasi URL yang boleh diambil agent (hanya http/https publik).
bool isFetchableUrl(String url) {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  if (uri.scheme != 'http' && uri.scheme != 'https') return false;
  return uri.host.trim().isNotEmpty;
}

String _htmlToText(String html) {
  var text = html
      .replaceAll(
          RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
      .replaceAll(
          RegExp(r'<(?:br|/p|/div|/li|/h[1-6]|/tr|/table)[^>]*>',
              caseSensitive: false),
          '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ');
  const pairs = <List<String>>[
    <String>['&nbsp;', ' '],
    <String>['&amp;', '&'],
    <String>['&lt;', '<'],
    <String>['&gt;', '>'],
    <String>['&quot;', '"'],
    <String>['&#39;', "'"],
    <String>['&mdash;', '—'],
    <String>['&ndash;', '–'],
    <String>['&hellip;', '…'],
  ];
  for (final pair in pairs) {
    text = text.replaceAll(pair[0], pair[1]);
  }
  return text
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n\s*\n+'), '\n\n')
      .trim();
}

/// Ambil halaman web publik sebagai teks (untuk dokumentasi / API reference).
Future<String> toolFetchUrl(
  String root,
  String url, {
  int maxChars = 40000,
}) async {
  final target = url.trim();
  if (!isFetchableUrl(target)) {
    return 'Error: URL "$target" tidak valid. Hanya http/https yang didukung.';
  }
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client
        .getUrl(Uri.parse(target))
        .timeout(const Duration(seconds: 20));
    request.followRedirects = true;
    request.headers.set(HttpHeaders.userAgentHeader, 'PiercingBlow-Agent/1.0');
    final response =
        await request.close().timeout(const Duration(seconds: 30));
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 30))) {
      bytes.addAll(chunk);
      if (bytes.length >= 400000) break;
    }
    var text = utf8.decode(bytes, allowMalformed: true);
    final contentType = response.headers.contentType?.mimeType ?? '';
    if (contentType.contains('html') || text.trimLeft().startsWith('<')) {
      text = _htmlToText(text);
    }
    var limit = maxChars <= 0 ? 40000 : maxChars;
    if (limit < 2000) limit = 2000;
    if (limit > 120000) limit = 120000;
    if (text.length > limit) {
      text = '${text.substring(0, limit)}\n… (dipotong)';
    }
    return 'URL: $target (HTTP ${response.statusCode})\n$text';
  } on TimeoutException {
    return 'Error: timeout mengambil "$target".';
  } catch (error) {
    return 'Error mengambil "$target": $error';
  } finally {
    client.close(force: true);
  }
}
