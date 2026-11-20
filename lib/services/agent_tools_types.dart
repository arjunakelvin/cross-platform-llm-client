/// Tipe data bersama antara implementasi tool agent (native & web stub).
library;

/// Jenis perubahan file yang dicatat oleh tool agent.
enum AgentFileChangeType { created, modified, deleted }

/// Hasil operasi file dari tool `create_file` / `edit_file` /
/// `multi_edit_file` / `delete_file`.
///
/// `relativePath`, `originalContent`, `updatedContent` dan `changeType`
/// kosong (`null`) kalau operasi gagal, sehingga pemanggil tinggal
/// memeriksa `relativePath != null` sebelum mencatat ke DiffTracker.
class AgentFileOpResult {
  const AgentFileOpResult({
    required this.ok,
    required this.output,
    this.relativePath,
    this.originalContent,
    this.updatedContent,
    this.changeType,
    this.added = 0,
    this.removed = 0,
  });

  const AgentFileOpResult.failed(String message)
      : ok = false,
        output = message,
        relativePath = null,
        originalContent = null,
        updatedContent = null,
        changeType = null,
        added = 0,
        removed = 0;

  final bool ok;
  final String output;
  final String? relativePath;
  final String? originalContent;
  final String? updatedContent;
  final AgentFileChangeType? changeType;
  final int added;
  final int removed;

  bool get hasChange => ok && relativePath != null && changeType != null;
}
