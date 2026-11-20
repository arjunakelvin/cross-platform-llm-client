/// Facade eksekusi 11 tool coding agent (Agent Tools).
///
/// Tanggung jawab:
/// 1. Validasi argumen & path (delegasi ke implementasi native yang memakai
///    `_resolveSafePath` — lihat `agent_tools_io.dart`).
/// 2. Mencatat setiap perubahan file ke [DiffTrackerService] supaya UI bisa
///    menampilkan diff dan tombol Accept / Reject.
/// 3. Menjalankan perintah shell dengan streaming output + persetujuan user
///    untuk perintah berisiko.
/// 4. Menjalankan static analyzer (self-healing) lewat `get_diagnostics`.
library;

import 'diff_tracker_service.dart';
import 'agent_tools_stub.dart'
    if (dart.library.io) 'agent_tools_io.dart' as impl;
import 'agent_tools_types.dart';

export 'agent_tools_types.dart';

/// Callback persetujuan perintah berisiko. Mengembalikan `true` = izinkan.
typedef AgentCommandApproval = Future<bool> Function(String command);

/// Callback saat file berubah di disk (dipakai UI untuk membuka tab +
/// menyorot baris yang berubah).
typedef AgentFileChanged = void Function(String relativePath);

/// Service eksekutor tool agent untuk satu workspace.
class AgentToolsService {
  AgentToolsService({
    required this.root,
    required this.tracker,
    this.autoRunCommands = false,
    this.approveCommand,
    this.onOutput,
    this.onFileChanged,
    this.onActivity,
  });

  /// Root workspace (path absolut).
  final String root;

  /// Pelacak perubahan untuk fitur Accept / Reject.
  final DiffTrackerService tracker;

  /// Kalau `false`, semua perintah shell minta persetujuan user dulu.
  final bool autoRunCommands;

  /// Callback persetujuan (dialog di UI). `null` = perintah hanya diantrikan.
  final AgentCommandApproval? approveCommand;

  /// Streaming output terminal ke UI.
  final void Function(String chunk)? onOutput;

  /// Notifikasi file berubah (buka tab editor).
  final AgentFileChanged? onFileChanged;

  /// Log aktivitas agent (tool apa yang sedang dijalankan).
  final void Function(String label)? onActivity;

  /// Nama tool yang mengubah file di disk.
  static const Set<String> writeToolNames = <String>{
    'create_file',
    'edit_file',
    'multi_edit_file',
    'delete_file',
  };

  /// Pola perintah berisiko tinggi yang wajib disetujui user.
  static final RegExp riskyCommandPattern = RegExp(
    r'(^|[\s&|;(])(rm|rmdir|del|erase|rd|deltree|format|mkfs|dd|sudo|'
    r'shutdown|reg\s+delete|git\s+reset\s+--hard|git\s+clean\s+-[a-z]*f)'
    r'(\s|$)',
    caseSensitive: false,
  );

  static bool isRiskyCommand(String command) =>
      riskyCommandPattern.hasMatch(command.trim());

  /// Jalankan satu tool berdasarkan nama + argumen JSON.
  Future<String> execute(String name, Map<String, dynamic> args) async {
    final tool = name.trim().toLowerCase();
    final label = activityLabel(tool, args);
    if (label.isNotEmpty) onActivity?.call(label);
    try {
      switch (tool) {
        case 'list_dir':
          return await impl.toolListDir(root, _str(args, 'path'));
        case 'find_by_name':
          return await impl.toolFindByName(
            root,
            _str(args, 'pattern'),
            directory: _str(args, 'directory'),
          );
        case 'grep_search':
          return await impl.toolGrepSearch(
            root,
            _str(args, 'query'),
            isRegex: _bool(args, 'is_regex'),
            includePattern: _str(args, 'include_pattern'),
          );
        case 'read_file':
          return await impl.toolReadFile(
            root,
            _str(args, 'path'),
            startLine: _intOrNull(args, 'start_line'),
            endLine: _intOrNull(args, 'end_line'),
          );
        case 'view_file_outline':
          return await impl.toolViewFileOutline(root, _str(args, 'path'));
        case 'create_file':
          return _record(
            await impl.toolCreateFile(
              root,
              _str(args, 'path'),
              _str(args, 'content'),
            ),
          );
        case 'edit_file':
          return _record(
            await impl.toolEditFile(
              root,
              _str(args, 'path'),
              _str(args, 'target_content'),
              _str(args, 'replacement_content'),
            ),
          );
        case 'multi_edit_file':
          return _record(
            await impl.toolMultiEditFile(
              root,
              _str(args, 'path'),
              _edits(args),
            ),
          );
        case 'delete_file':
          return _record(
            await impl.toolDeleteFile(root, _str(args, 'path')),
          );
        case 'run_shell':
          return await _runShell(args);
        case 'get_diagnostics':
          return await _runDiagnostics();
        case 'fetch_url':
          return await impl.toolFetchUrl(
            root,
            _str(args, 'url'),
            maxChars: _intOrNull(args, 'max_chars') ?? 40000,
          );
        default:
          return 'Error: tool "$name" tidak dikenal. Tool yang tersedia: '
              'list_dir, find_by_name, grep_search, read_file, '
              'view_file_outline, create_file, edit_file, multi_edit_file, '
              'delete_file, run_shell, get_diagnostics, update_plan, '
              'fetch_url.';
      }
    } catch (error) {
      return 'Error menjalankan $name: $error';
    }
  }

  /// Hentikan perintah shell yang sedang berjalan.
  void cancelShell() => impl.cancelRunningShell();

  /// Label aktivitas singkat untuk panel chat.
  String activityLabel(String tool, Map<String, dynamic> args) {
    switch (tool) {
      case 'list_dir':
        return 'Lihat folder ${_defaultRoot(_str(args, 'path'))}';
      case 'find_by_name':
        return 'Cari file "${_str(args, 'pattern')}"';
      case 'grep_search':
        return 'Cari teks "${_str(args, 'query')}"';
      case 'read_file':
        return 'Baca ${_str(args, 'path')}';
      case 'view_file_outline':
        return 'Outline ${_str(args, 'path')}';
      case 'create_file':
        return 'Buat ${_str(args, 'path')}';
      case 'edit_file':
      case 'multi_edit_file':
        return 'Edit ${_str(args, 'path')}';
      case 'delete_file':
        return 'Hapus ${_str(args, 'path')}';
      case 'run_shell':
        return 'Jalankan: ${_str(args, 'command')}';
      case 'get_diagnostics':
        return 'Jalankan static analyzer';
      case 'fetch_url':
        return 'Buka ${_str(args, 'url')}';
      default:
        return '';
    }
  }

  String _defaultRoot(String path) => path.trim().isEmpty ? '.' : path;

  // ── File change recording ───────────────────────────────────────────────

  String _record(AgentFileOpResult result) {
    if (result.hasChange) {
      final doubleCheck = impl.resolveAgentPath(root, result.relativePath!);
      if (doubleCheck != null) {
        tracker.recordChange(
          filePath: result.relativePath!,
          changeType: _mapChangeType(result.changeType!),
          originalContent: result.originalContent ?? '',
          updatedContent: result.updatedContent ?? '',
        );
        onFileChanged?.call(result.relativePath!);
      }
    }
    return result.output;
  }

  DiffChangeType _mapChangeType(AgentFileChangeType type) {
    switch (type) {
      case AgentFileChangeType.created:
        return DiffChangeType.created;
      case AgentFileChangeType.modified:
        return DiffChangeType.modified;
      case AgentFileChangeType.deleted:
        return DiffChangeType.deleted;
    }
  }

  // ── Shell ───────────────────────────────────────────────────────────────

  Future<String> _runShell(Map<String, dynamic> args) async {
    final command = _str(args, 'command').trim();
    if (command.isEmpty) return 'Error: `run_shell` butuh "command".';
    final workingDir = _str(args, 'working_dir');
    var timeout = _intOrNull(args, 'timeout_seconds') ?? 30;
    if (timeout < 5) timeout = 5;
    if (timeout > 600) timeout = 600;

    final risky = isRiskyCommand(command);
    if (!autoRunCommands || risky) {
      final approve = approveCommand;
      if (approve == null) {
        return 'Perintah "$command" diantrikan untuk disetujui user. '
            'Kamu TIDAK menerima output-nya di sesi ini.';
      }
      final allowed = await approve(command);
      if (!allowed) {
        return 'Perintah "$command" DITOLAK user. Jangan mengulanginya; '
            'cari pendekatan lain atau jelaskan kenapa perintah itu perlu.';
      }
    }

    onOutput?.call('> $command\n');
    final result = await impl.toolRunShell(
      root,
      command,
      workingDir: workingDir,
      timeoutSeconds: timeout,
      onOutput: onOutput,
    );
    onOutput?.call('\n${result.summary}\n');
    final output = result.output.length > 8000
        ? '${result.output.substring(0, 8000)}\n… (dipotong)'
        : result.output;
    return 'Perintah: $command\nexit ${result.exitCode}\n$output';
  }

  Future<String> _runDiagnostics() async {
    final command = impl.detectDiagnosticsCommand(root);
    onOutput?.call('> $command\n');
    final result = await impl.toolGetDiagnostics(root, onOutput: onOutput);
    final output = result.output.length > 12000
        ? '${result.output.substring(0, 12000)}\n… (dipotong)'
        : result.output;
    if (result.exitCode == 0 && output.trim().isEmpty) {
      return 'Analyzer $command bersih: tidak ada error/warning.';
    }
    return 'Analyzer: $command (exit ${result.exitCode})\n$output';
  }

  // ── Argumen helper ──────────────────────────────────────────────────────

  String _str(Map<String, dynamic> args, String key, [String fallback = '']) {
    final value = args[key];
    if (value == null) return fallback;
    return value.toString();
  }

  bool _bool(Map<String, dynamic> args, String key, [bool fallback = false]) {
    final value = args[key];
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.toLowerCase();
      if (lower == 'true' || lower == '1' || lower == 'yes') return true;
      if (lower == 'false' || lower == '0' || lower == 'no') return false;
    }
    return fallback;
  }

  int? _intOrNull(Map<String, dynamic> args, String key) {
    final value = args[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  List<Map<String, String>> _edits(Map<String, dynamic> args) {
    final raw = args['edits'];
    final out = <Map<String, String>>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          out.add(<String, String>{
            'target_content': (item['target_content'] ?? '').toString(),
            'replacement_content': (item['replacement_content'] ?? '').toString(),
          });
        }
      }
    }
    return out;
  }
}
