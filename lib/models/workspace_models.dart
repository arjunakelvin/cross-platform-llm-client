/// Model untuk fitur **Workspace / Code** (desktop).
///
/// Workspace = folder project yang dipilih user. Aplikasi bisa membaca isi
/// file, mengirim konteks ke model AI, lalu menerapkan perubahan kode yang
/// diusulkan model (mirip agent coding di opencode) setelah user menyetujui.
library;

/// Satu file di dalam workspace (path relatif terhadap root).
class WorkspaceFile {
  const WorkspaceFile({
    required this.relativePath,
    required this.size,
    required this.modified,
  });

  final String relativePath;
  final int size;
  final DateTime modified;

  String get name {
    final index = relativePath.lastIndexOf('/');
    return index < 0 ? relativePath : relativePath.substring(index + 1);
  }

  /// Folder relatif (tanpa nama file), kosong kalau file di root.
  String get directory {
    final index = relativePath.lastIndexOf('/');
    return index < 0 ? '' : relativePath.substring(0, index);
  }

  String get extension {
    final name = this.name;
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return '';
    return name.substring(dot + 1).toLowerCase();
  }
}

/// Hasil pencarian teks di seluruh file workspace.
class WorkspaceSearchHit {
  const WorkspaceSearchHit({
    required this.path,
    required this.line,
    required this.preview,
  });

  final String path;
  final int line;
  final String preview;
}

/// Hasil eksekusi perintah (build/test/analyze) di folder workspace.
class CommandResult {
  const CommandResult({
    required this.command,
    required this.output,
    required this.exitCode,
    required this.durationMs,
    this.timedOut = false,
  });

  final String command;
  final String output;
  final int exitCode;
  final int durationMs;
  final bool timedOut;

  bool get ok => exitCode == 0 && !timedOut;

  String get summary {
    if (timedOut) return 'Timeout setelah ${(durationMs / 1000).round()} detik.';
    return exitCode == 0
        ? 'Selesai dalam ${(durationMs / 1000).toStringAsFixed(1)} detik.'
        : 'Gagal (exit $exitCode) setelah '
            '${(durationMs / 1000).toStringAsFixed(1)} detik.';
  }
}

/// Perubahan file yang diusulkan AI dan menunggu persetujuan user.
class WorkspaceEdit {
  const WorkspaceEdit({
    required this.path,
    required this.content,
    this.original,
    this.language = '',
    this.added = 0,
    this.removed = 0,
  });

  /// Path relatif terhadap root workspace.
  final String path;

  /// Isi file baru (utuh, bukan patch sebagian).
  final String content;

  /// Isi file sebelum perubahan; `null` berarti file baru.
  final String? original;

  final String language;

  /// Jumlah baris yang bertambah / hilang (dihitung parser diff).
  final int added;
  final int removed;

  bool get isNew => original == null;
}

/// Pesan di panel agent Code.
class WorkspaceMessage {
  WorkspaceMessage({
    required this.role,
    required this.text,
    DateTime? time,
    this.isError = false,
    this.actionLabel = '',
  }) : time = time ?? DateTime.now();

  /// `user` | `assistant` | `system`.
  final String role;
  final String text;
  final DateTime time;
  final bool isError;
  final String actionLabel;
}

/// Satu perintah yang disarankan untuk project (deteksi dari file penanda).
class WorkspaceCommandSuggestion {
  const WorkspaceCommandSuggestion({
    required this.label,
    required this.command,
    this.description = '',
  });

  final String label;
  final String command;
  final String description;
}
