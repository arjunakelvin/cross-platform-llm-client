/// Pelacak perubahan file (Live Code Diff Tracker) untuk coding agent.
///
/// Direka untuk mencatat setiap perubahan yang dilakukan agent lewat tool
/// create_file / edit_file / multi_edit_file / delete_file, lalu menyimpan:
///
/// - FileChangeRecord: id, filePath, changeType (created / modified / deleted),
///   originalContent, updatedContent, timestamp, dan daftar DiffHunk.
/// - DiffHunk: satu baris perubahan dengan kind (added / removed / unchanged),
///   isi baris, nomor baris lama & baru.
///
/// Penggunaan:
/// - acceptChange(id): hapus status pending, pertahankan file baru.
/// - rejectChange(id): kembalikan file ke kondisi semula.
library;

import 'package:flutter/foundation.dart';

/// Jenis perubahan file oleh agent.
enum DiffChangeType { created, modified, deleted }

/// Kind baris dalam diff.
enum DiffLineKind { added, removed, unchanged }

/// Satu hunk baris diff.
class DiffHunk {
  const DiffHunk({
    required this.kind,
    required this.content,
    this.oldLineNumber,
    this.newLineNumber,
  });

  final DiffLineKind kind;
  final String content;
  final int? oldLineNumber;
  final int? newLineNumber;
}

/// Satu catatan perubahan file yang dilakukan agent.
class FileChangeRecord {
  FileChangeRecord({
    required this.id,
    required this.filePath,
    required this.changeType,
    required this.originalContent,
    required this.updatedContent,
    required this.timestamp,
    this.hunks = const <DiffHunk>[],
    this.pending = true,
  });

  final String id;
  final String filePath;
  final DiffChangeType changeType;
  final String originalContent;

  /// Isi file setelah perubahan. Bisa berubah lagi saat perubahan di-reject.
  String updatedContent;

  final DateTime timestamp;

  /// Baris-baris diff. Dihitung ulang saat perubahan di-reject.
  List<DiffHunk> hunks;

  /// Apakah perubahan ini masih menunggu keputusan user (accept / reject).
  bool pending;

  bool get isAccepted => !pending;
}

/// Service pelacak perubahan file plus revert.
class DiffTrackerService extends ChangeNotifier {
  final List<FileChangeRecord> _changes = <FileChangeRecord>[];
  int _seq = 0;

  List<FileChangeRecord> get changes =>
      List<FileChangeRecord>.unmodifiable(_changes);

  List<FileChangeRecord> get pendingChanges => _changes
      .where((c) => c.pending)
      .toList(growable: false);

  int get pendingCount => pendingChanges.length;

  /// Catatan perubahan terbaru untuk [filePath] (null kalau tidak ada).
  FileChangeRecord? changeFor(String filePath) {
    for (var i = _changes.length - 1; i >= 0; i--) {
      if (_changes[i].filePath == filePath) return _changes[i];
    }
    return null;
  }

  /// Cari catatan berdasarkan id.
  FileChangeRecord? changeById(String id) {
    for (final change in _changes) {
      if (change.id == id) return change;
    }
    return null;
  }

  /// Mencatat perubahan file dari agent.
  void recordChange({
    required String filePath,
    required DiffChangeType changeType,
    required String originalContent,
    required String updatedContent,
  }) {
    final hunks = _buildHunks(
      originalContent: originalContent,
      updatedContent: updatedContent,
      changeType: changeType,
    );
    // Perubahan lama pada file yang sama dianggap sudah tergantikan.
    for (final existing in _changes) {
      if (existing.filePath == filePath && existing.pending) {
        existing.pending = false;
      }
    }
    _changes.add(
      FileChangeRecord(
        id: 'diff_${_seq++}',
        filePath: filePath,
        changeType: changeType,
        originalContent: originalContent,
        updatedContent: updatedContent,
        timestamp: DateTime.now(),
        hunks: hunks,
      ),
    );
    notifyListeners();
  }

  /// Accept: hapus status pending, pertahankan file baru.
  void acceptChange(String id) {
    for (final change in _changes) {
      if (change.id == id) {
        change.pending = false;
        notifyListeners();
        return;
      }
    }
  }

  /// Reject: kembalikan file ke kondisi semula.
  void rejectChange(String id) {
    for (final change in _changes) {
      if (change.id == id) {
        switch (change.changeType) {
          case DiffChangeType.created:
            change.updatedContent = '';
            break;
          case DiffChangeType.deleted:
            change.updatedContent = change.originalContent;
            break;
          case DiffChangeType.modified:
            change.updatedContent = change.originalContent;
            break;
        }
        change.hunks = _buildHunks(
          originalContent: change.originalContent,
          updatedContent: change.updatedContent,
          changeType: change.changeType,
        );
        change.pending = false;
        notifyListeners();
        return;
      }
    }
  }

  /// Membuang semua catatan.
  void clear() {
    _changes.clear();
    notifyListeners();
  }

  List<DiffHunk> _buildHunks({
    required String originalContent,
    required String updatedContent,
    required DiffChangeType changeType,
  }) {
    final before = _splitLines(originalContent);
    final after = _splitLines(updatedContent);
    final hunks = <DiffHunk>[];

    if (changeType == DiffChangeType.created) {
      for (var i = 0; i < after.length; i++) {
        hunks.add(DiffHunk(
          kind: DiffLineKind.added,
          content: after[i],
          newLineNumber: i + 1,
        ));
      }
      return hunks;
    }

    if (changeType == DiffChangeType.deleted) {
      for (var i = 0; i < before.length; i++) {
        hunks.add(DiffHunk(
          kind: DiffLineKind.removed,
          content: before[i],
          oldLineNumber: i + 1,
        ));
      }
      return hunks;
    }

    final dp = List.generate(
      before.length + 1,
      (_) => List<int>.filled(after.length + 1, 0),
      growable: false,
    );
    for (var i = before.length - 1; i >= 0; i--) {
      for (var j = after.length - 1; j >= 0; j--) {
        dp[i][j] = before[i] == after[j]
            ? dp[i + 1][j + 1] + 1
            : (dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1]);
      }
    }

    var i = 0;
    var j = 0;
    while (i < before.length && j < after.length) {
      if (before[i] == after[j]) {
        hunks.add(DiffHunk(
          kind: DiffLineKind.unchanged,
          content: before[i],
          oldLineNumber: i + 1,
          newLineNumber: j + 1,
        ));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        hunks.add(DiffHunk(
          kind: DiffLineKind.removed,
          content: before[i],
          oldLineNumber: i + 1,
        ));
        i++;
      } else {
        hunks.add(DiffHunk(
          kind: DiffLineKind.added,
          content: after[j],
          newLineNumber: j + 1,
        ));
        j++;
      }
    }
    while (i < before.length) {
      hunks.add(DiffHunk(
        kind: DiffLineKind.removed,
        content: before[i],
        oldLineNumber: i + 1,
      ));
      i++;
    }
    while (j < after.length) {
      hunks.add(DiffHunk(
        kind: DiffLineKind.added,
        content: after[j],
        newLineNumber: j + 1,
      ));
      j++;
    }
    return hunks;
  }

  List<String> _splitLines(String content) {
    if (content.isEmpty) {
      return <String>[];
    }
    return content.split('\n').map((l) => l.replaceAll('\r', '')).toList();
  }
}
