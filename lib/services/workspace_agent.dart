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

/// System prompt agent coding.
///
/// Model diminta menulis file **utuh** (bukan patch potongan) dengan header
/// `path=` supaya aplikasi bisa menulisnya dengan aman setelah user setuju.
String buildCodeAgentSystemPrompt({
  required String rootName,
  required String treeText,
  required Map<String, String> contextFiles,
  List<WorkspaceCommandSuggestion> commands = const [],
}) {
  final buffer = StringBuffer()
    ..writeln('You are PiercingBlow Code, an expert coding agent running '
        'inside a Windows desktop app.')
    ..writeln('Workspace project: $rootName')
    ..writeln()
    ..writeln('Your job: analyze the user\'s code, find the real cause of a '
        'bug, and produce concrete file changes.')
    ..writeln()
    ..writeln('RULES')
    ..writeln('1. Answer in Indonesian (the user writes Indonesian), short and '
        'direct. No filler.')
    ..writeln('2. When you create or modify a file, output the COMPLETE new '
        'file content in one fenced block whose info string is '
        'path=<relative path>. Example:')
    ..writeln('```dart path=lib/example.dart')
    ..writeln('// full file content here')
    ..writeln('```')
    ..writeln('3. Never output a partial patch, never use "..." as a shortcut, '
        'and never repeat a file you did not change.')
    ..writeln('4. Paths must be relative to the workspace root and use forward '
        'slashes. Only touch files that are necessary.')
    ..writeln('5. If information is missing, say which file(s) you need '
        'instead of guessing.')
    ..writeln('6. When a terminal command would help (build, test, install), '
        'write it on its own line starting with "\$ ", e.g. "\$ flutter test". '
        'The user runs it; never claim you already ran it.');
  if (commands.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('Commands detected in this project:')
      ..writeln(commands.map((c) => '- ${c.command} (${c.label})').join('\n'));
  }
  buffer
    ..writeln()
    ..writeln('WORKSPACE FILES')
    ..writeln(treeText.isEmpty ? '(kosong)' : treeText);
  if (contextFiles.isNotEmpty) {
    buffer
      ..writeln()
      ..writeln('FILE CONTENTS (current, on disk)');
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
