// Implementasi file-system untuk Workspace (desktop / native).
//
// Hanya diimpor lewat conditional import `dart.library.io`, jadi build web
// tetap aman (lihat `workspace_files_stub.dart`).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/workspace_models.dart';

/// Folder yang tidak perlu dipindai (build cache, dependency, VCS).
const Set<String> workspaceIgnoredDirs = {
  '.git',
  '.hg',
  '.svn',
  '.dart_tool',
  '.gradle',
  '.idea',
  '.vscode',
  '.next',
  '.nuxt',
  '.venv',
  'venv',
  '__pycache__',
  'node_modules',
  'build',
  'dist',
  'out',
  'target',
  'obj',
  'coverage',
  'Pods',
  'ephemeral',
  '.piercingblow',
};

/// Ekstensi teks yang boleh dibaca / dicari isinya.
const Set<String> workspaceTextExtensions = {
  'dart', 'js', 'mjs', 'cjs', 'ts', 'tsx', 'jsx', 'json', 'json5',
  'html', 'htm', 'css', 'scss', 'sass', 'less',
  'md', 'markdown', 'txt', 'rst', 'adoc',
  'yaml', 'yml', 'toml', 'ini', 'cfg', 'conf', 'env', 'properties',
  'xml', 'svg', 'plist', 'gradle', 'kts',
  'sh', 'bash', 'zsh', 'bat', 'cmd', 'ps1',
  'py', 'rb', 'php', 'go', 'rs', 'java', 'kt', 'swift', 'c', 'h', 'cc',
  'cpp', 'hpp', 'cs', 'm', 'mm', 'lua', 'pl', 'r', 'sql', 'vue', 'svelte',
  'cmake', 'mk', 'dockerfile', 'gitignore', 'editorconfig', 'lock',
};

bool get workspaceIOAvailable => true;

String get workspacePathSeparator => Platform.pathSeparator;

String joinWorkspacePath(String root, String relative) {
  final sep = Platform.pathSeparator;
  final cleaned = relative.replaceAll('/', sep);
  return root.endsWith(sep) ? '$root$cleaned' : '$root$sep$cleaned';
}

bool _isTextFile(String path) {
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

bool _isIgnoredDirectory(String name) {
  if (workspaceIgnoredDirs.contains(name)) return true;
  return false;
}

/// Daftar file workspace (rekursif, tanpa folder cache/dependency).
Future<List<WorkspaceFile>> listWorkspaceFiles(
  String root, {
  int maxFiles = 6000,
}) async {
  final dir = Directory(root);
  if (!await dir.exists()) return const [];
  final out = <WorkspaceFile>[];

  Future<void> walk(Directory current) async {
    if (out.length >= maxFiles) return;
    List<FileSystemEntity> entries;
    try {
      entries = await current.list(followLinks: false).toList();
    } catch (_) {
      return;
    }
    entries.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    for (final entry in entries) {
      if (out.length >= maxFiles) return;
      final name = entry.path.split(RegExp(r'[/\\]')).last;
      if (entry is Directory) {
        if (name.startsWith('.') && name != '.github') continue;
        if (_isIgnoredDirectory(name)) continue;
        await walk(entry);
      } else if (entry is File) {
        if (name.startsWith('.')) {
          if (!{
            '.gitignore',
            '.gitattributes',
            '.env.example',
            '.editorconfig',
          }.contains(name)) {
            continue;
          }
        }
        try {
          final stat = await entry.stat();
          var relative = entry.path.substring(root.length);
          relative = relative
              .replaceAll('\\', '/')
              .replaceAll(RegExp(r'^/+'), '');
          out.add(WorkspaceFile(
            relativePath: relative,
            size: stat.size,
            modified: stat.modified,
          ));
        } catch (_) {
          // File terkunci / hilang saat dipindai: lewati.
        }
      }
    }
  }

  await walk(dir);
  out.sort((a, b) => a.relativePath.toLowerCase().compareTo(
      b.relativePath.toLowerCase()));
  return out;
}

/// Baca isi file teks. `null` kalau tidak bisa dibaca / file biner.
Future<String?> readWorkspaceText(String path, {int maxBytes = 400000}) async {
  try {
    final file = File(path);
    final stat = await file.stat();
    if (stat.type == FileSystemEntityType.notFound || stat.size == 0) {
      return '';
    }
    final handle = await file.open();
    try {
      final length = stat.size > maxBytes ? maxBytes : stat.size;
      final bytes = await handle.read(length);
      final text = utf8.decode(bytes, allowMalformed: true);
      return stat.size > maxBytes
          ? '$text\n\n… (file dipotong, ${stat.size} byte total)'
          : text;
    } finally {
      await handle.close();
    }
  } catch (_) {
    return null;
  }
}

/// Statistik file (dipakai untuk deteksi perubahan).
Future<int> workspaceFileSize(String path) async {
  try {
    return (await File(path).stat()).size;
  } catch (_) {
    return -1;
  }
}

/// Tulis file (membuat folder induk bila perlu).
Future<void> writeWorkspaceText(String path, String content) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsString(content, flush: true);
}

/// Hapus file / folder.
Future<void> deleteWorkspacePath(String path) async {
  final type = FileSystemEntity.typeSync(path);
  if (type == FileSystemEntityType.directory) {
    await Directory(path).delete(recursive: true);
  } else if (type == FileSystemEntityType.file) {
    await File(path).delete();
  }
}

/// Salin file asli ke `<root>/.piercingblow/backups/<waktu>/<relatif>`
/// sebelum ditimpa, sehingga perubahan AI bisa dibatalkan manual.
Future<String?> backupWorkspaceFile(String root, String relativePath) async {
  try {
    final source = File(joinWorkspacePath(root, relativePath));
    if (!await source.exists()) return null;
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final target = joinWorkspacePath(
      root,
      '.piercingblow/backups/$stamp/$relativePath',
    );
    final file = File(target);
    await file.parent.create(recursive: true);
    await source.copy(target);
    return target;
  } catch (_) {
    return null;
  }
}

/// Cari teks di semua file teks workspace.
Future<List<WorkspaceSearchHit>> searchWorkspaceFiles(
  String root,
  String query, {
  int maxResults = 120,
  int maxFileBytes = 600000,
}) async {
  final needle = query.trim();
  if (needle.isEmpty) return const [];
  final files = await listWorkspaceFiles(root, maxFiles: 4000);
  final out = <WorkspaceSearchHit>[];
  final lowerNeedle = needle.toLowerCase();
  for (final file in files) {
    if (out.length >= maxResults) break;
    if (file.size > maxFileBytes) continue;
    if (!_isTextFile(file.relativePath)) continue;
    final text = await readWorkspaceText(
      joinWorkspacePath(root, file.relativePath),
      maxBytes: maxFileBytes,
    );
    if (text == null || text.isEmpty) continue;
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (!line.toLowerCase().contains(lowerNeedle)) continue;
      out.add(WorkspaceSearchHit(
        path: file.relativePath,
        line: i + 1,
        preview: line.trim().length > 160
            ? '${line.trim().substring(0, 160)}…'
            : line.trim(),
      ));
      if (out.length >= maxResults) break;
    }
  }
  return out;
}

/// Jalankan perintah shell di folder workspace (cmd.exe di Windows).
Future<CommandResult> runWorkspaceCommand(
  String cwd,
  String command, {
  Duration timeout = const Duration(minutes: 6),
  void Function(String chunk)? onOutput,
}) async {
  final started = DateTime.now();
  final buffer = StringBuffer();
  Process? process;
  Timer? timer;
  var timedOut = false;
  try {
    final isWindows = Platform.isWindows;
    process = await Process.start(
      isWindows ? 'cmd.exe' : '/bin/sh',
      isWindows ? ['/c', command] : ['-c', command],
      workingDirectory: cwd,
      runInShell: false,
    );
    const decoder = Utf8Decoder(allowMalformed: true);
    void handle(List<int> data) {
      final text = decoder.convert(data);
      if (text.isEmpty) return;
      buffer.write(text);
      onOutput?.call(text);
    }

    final stdoutDone = process.stdout.listen(handle).asFuture<void>();
    final stderrDone = process.stderr.listen(handle).asFuture<void>();
    timer = Timer(timeout, () {
      timedOut = true;
      process?.kill(ProcessSignal.sigkill);
    });
    final exitCode = await process.exitCode;
    await Future.wait([stdoutDone, stderrDone]).timeout(
      const Duration(seconds: 5),
      onTimeout: () => const [],
    );
    return CommandResult(
      command: command,
      output: buffer.toString().trim(),
      exitCode: exitCode,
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
    try {
      await process?.stdin.close();
    } catch (_) {}
  }
}
