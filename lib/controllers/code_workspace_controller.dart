import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';

import '../core/constants.dart';
import '../models/web_project_model.dart';
import '../services/hive_service.dart';
import '../utils/ai_code_parser.dart';

/// State proyek Editor web per percakapan (per `ChatController.sessionId`).
///
/// Setiap chat punya proyek sendiri: file bawaan (html/css/js) + file
/// tambahan yang bisa ditambahkan/diubah nama/dihapus. Kode hanya disimpan di
/// Hive lokal dan dikirim ke model sebagai bagian dari prompt chat.
class CodeWorkspaceController extends GetxController {
  final Rxn<WebProjectModel> project = Rxn<WebProjectModel>();

  /// Dokumen preview yang sudah digabung + jembatan console.
  final RxString previewDocument = ''.obs;

  /// `preview` atau nama file (html/css/js/file tambahan).
  final RxString activePane = 'preview'.obs;
  final RxBool showLineNumbers = true.obs;
  final RxBool showConsole = false.obs;
  final RxList<PreviewConsoleEntry> consoleEntries =
      <PreviewConsoleEntry>[].obs;

  /// Session ID percakapan yang sedang aktif untuk proyek ini.
  final RxString activeSessionId = ''.obs;

  Timer? _previewTimer;
  Timer? _saveTimer;
  bool _legacyMigrated = false;

  static const Duration previewDebounce = Duration(milliseconds: 400);
  static const int _maxConsoleEntries = 200;

  @override
  void onInit() {
    super.onInit();
    // Tidak ada session aktif saat startup; proyek dimuat saat chat dibuka.
    project.value = null;
    previewDocument.value = '';
    consoleEntries.clear();
  }

  bool get hasProject => project.value?.hasCode == true;

  bool get isEditorVisible =>
      hasProject && (project.value?.isEditorTabOpen ?? false);

  String get title => project.value?.title ?? 'Untitled project';

  // ── Persistence ───────────────────────────────────────────────────────

  /// Pindah session chat: simpan proyek lama (jika ada), muat proyek baru
  /// yang cocok dengan session ini. Dipanggil dari
  /// `ChatController.openChat` / `deleteChat`.
  void switchSession(String sessionId) {
    final id = sessionId.trim();
    if (id.isEmpty) {
      clearProject(persist: false);
      activeSessionId.value = '';
      return;
    }
    if (activeSessionId.value == id) return;

    // Pindah session sekali: pindahkan proyek lama ke cadangan lalu hapus
    // key tunggalnya. Tanpa ini, setiap chat baru akan selalu membaca proyek
    // lama tersebut dan kode dari chat sebelumnya terus muncul.
    _migrateLegacyOnce();

    // Simpan proyek lama (jika ada) ke session-nya.
    _persistTo(activeSessionId.value);

    // Muat proyek session baru.
    _loadFor(id);
    activeSessionId.value = id;
  }

  String _storageKey(String sessionId) =>
      'web_editor_project_v2:$sessionId';

  void _persistTo(String sessionId) {
    final id = sessionId.trim();
    final p = project.value;
    if (id.isEmpty) return;
    if (p == null) {
      // Hapus entri session kalau tidak ada proyek aktif.
      try {
        Get.find<HiveService>().settingsBox.delete(_storageKey(id));
      } catch (_) {}
      return;
    }
    if (!p.hasCode) return;
    try {
      Get.find<HiveService>().setSetting(
        _storageKey(id),
        jsonEncode(p.toMap()),
      );
    } catch (_) {
      // Penyimpanan best-effort; edit tetap jalan di memori.
    }
  }

  void _loadFor(String sessionId) {
    final id = sessionId.trim();
    _saveTimer?.cancel();
    _previewTimer?.cancel();
    consoleEntries.clear();
    activePane.value = 'preview';
    try {
      if (!Get.isRegistered<HiveService>()) return;
      final box = Get.find<HiveService>();
      final raw = box.getSetting<String>(_storageKey(id));
      WebProjectModel? restored;
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          restored = WebProjectModel.fromMap(decoded);
        }
      }
      if (restored == null) {
        // Chat yang belum punya proyek harus benar-benar kosong. Proyek lama
        // (global) sudah dipindah ke cadangan oleh [_migrateLegacyOnce] dan
        // sengaja tidak dipakai di sini.
        project.value = null;
        previewDocument.value = '';
        return;
      }
      project.value = restored;
      if (restored.hasCode) refreshPreview(immediate: true);
    } catch (_) {
      project.value = null;
      previewDocument.value = '';
    }
  }

  /// Pindahkan proyek lama (key tunggal) ke key cadangan sekali saja, lalu
  /// hapus key lamanya. Cadangan tidak pernah dimuat oleh [switchSession],
  /// jadi chat baru tidak akan mewarisi kode dari chat sebelumnya.
  void _migrateLegacyOnce() {
    if (_legacyMigrated) return;
    _legacyMigrated = true;
    try {
      if (!Get.isRegistered<HiveService>()) return;
      final box = Get.find<HiveService>();
      final raw =
          box.getSetting<String>(AppConstants.keyWebEditorProject);
      if (raw == null || raw.trim().isEmpty) return;
      unawaited(box.setSetting(
        'web_editor_project_v2:legacy-backup',
        raw,
      ));
      box.settingsBox.delete(AppConstants.keyWebEditorProject);
    } catch (_) {
      // Migrasi best-effort; kegagalan tidak boleh menghalangi chat baru.
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), () {
      _persistTo(activeSessionId.value);
    });
  }

  // ── Mutasi proyek ─────────────────────────────────────────────────────

  /// Muat hasil jawaban AI ke proyek. Hanya bahasa yang benar-benar ada di
  /// jawaban yang diganti — blok CSS baru tidak menghapus HTML/JS lama.
  void applyFromAi(AiCodeResult result, {String? title}) {
    if (!result.hasAny) return;
    final base = project.value ?? WebProjectModel.empty();
    final resolvedTitle = (title != null && title.trim().isNotEmpty)
        ? title.trim()
        : _titleFromHtml(result.html) ?? base.title;
    project.value = base.mergePartial(
      html: result.html,
      css: result.css,
      js: result.js,
      title: resolvedTitle,
      isEditorTabOpen: true,
    );
    activePane.value = 'preview';
    showConsole.value = true;
    consoleEntries.clear();
    _scheduleSave();
    refreshPreview(immediate: true);
  }

  /// Simpan kode dari jawaban AI ke proyek chat tanpa membuka tab Editor.
  ///
  /// Dipanggil otomatis setelah jawaban lengkap diterima. Ini yang membuat
  /// permintaan perbaikan berikutnya punya [base] berisi file asli (mis. 600
  /// baris), sehingga potongan perbaikan tidak menjadi satu-satunya kode.
  void recordFromAi(AiCodeResult result) {
    if (!result.hasAny || result.incomplete) return;
    final base = project.value ?? WebProjectModel.empty();
    project.value = base.mergePartial(
      html: result.html,
      css: result.css,
      js: result.js,
      title: _titleFromHtml(result.html) ?? base.title,
    );
    _scheduleSave();
    refreshPreview(immediate: true);
  }

  void updateCode(String language, String value) {
    final p = project.value;
    if (p == null) return;
    final now = DateTime.now();
    project.value = switch (language) {
      'html' => p.copyWith(html: value, updatedAt: now),
      'css' => p.copyWith(css: value, updatedAt: now),
      'js' => p.copyWith(js: value, updatedAt: now),
      _ => p.copyWith(updatedAt: now),
    };
    _scheduleSave();
    _schedulePreview();
  }

  void setTitle(String value) {
    final p = project.value;
    if (p == null) return;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == p.title) return;
    project.value = p.copyWith(title: trimmed, updatedAt: DateTime.now());
    _scheduleSave();
  }

  // ── File tambahan (tambah / ganti nama / hapus / edit) ────────────────

  /// Tambah file baru dengan [name]. Nama harus unik (case-insensitive) dan
  /// tidak boleh bentrok dengan file bawaan (index.html / styles.css / app.js).
  /// Mengembalikan nama file yang dipakai, atau null kalau gagal.
  String? addFile(String name) {
    final p = project.value;
    if (p == null) return null;
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    final lower = trimmed.toLowerCase();
    // File bawaan tidak boleh ditambahkan ulang.
    if (lower == 'index.html' || lower == 'styles.css' || lower == 'app.js') {
      return null;
    }
    // Uniq per proyek.
    if (p.files.any((f) => f.name.toLowerCase() == lower)) return null;
    final file = WebProjectFile(name: trimmed, code: '');
    final nextFiles = [...p.files, file];
    project.value = p.copyWith(
      files: nextFiles,
      updatedAt: DateTime.now(),
      isEditorTabOpen: true,
    );
    activePane.value = trimmed;
    _scheduleSave();
    return trimmed;
  }

  /// Ganti nama file (case-insensitive lookup). Mengembalikan nama baru, atau
  /// null kalau gagal (nama bentrok / tidak ditemukan).
  String? renameFile(String oldName, String newName) {
    final p = project.value;
    if (p == null) return null;
    final trimmed = newName.trim();
    if (trimmed.isEmpty) return null;
    final lowerOld = oldName.toLowerCase();
    final lowerNew = trimmed.toLowerCase();
    if (lowerOld == lowerNew) return trimmed;
    // Jangan bentrok dengan file bawaan.
    if (lowerNew == 'index.html' ||
        lowerNew == 'styles.css' ||
        lowerNew == 'app.js') {
      return null;
    }
    // Jangan bentrok dengan file lain di proyek.
    if (p.files.any((f) => f.name.toLowerCase() == lowerNew)) return null;
    final nextFiles = <WebProjectFile>[];
    for (final f in p.files) {
      if (f.name.toLowerCase() == lowerOld) {
        nextFiles.add(WebProjectFile(name: trimmed, code: f.code));
      } else {
        nextFiles.add(f);
      }
    }
    if (nextFiles.length != p.files.length) return null;
    project.value = p.copyWith(files: nextFiles, updatedAt: DateTime.now());
    // Kalau file yang diganti nama sedang aktif, pindah ke nama baru.
    if (activePane.value.toLowerCase() == lowerOld) {
      activePane.value = trimmed;
    }
    _scheduleSave();
    return trimmed;
  }

  /// Hapus file (hanya file tambahan; file bawaan html/css/js tidak bisa
  /// dihapus lewat ini — cukup dikosongkan isinya).
  void deleteFile(String name) {
    final p = project.value;
    if (p == null) return;
    final lower = name.toLowerCase();
    final nextFiles =
        p.files.where((f) => f.name.toLowerCase() != lower).toList();
    if (nextFiles.length == p.files.length) return;
    project.value =
        p.copyWith(files: nextFiles, updatedAt: DateTime.now());
    if (activePane.value.toLowerCase() == lower) {
      activePane.value = 'preview';
    }
    _scheduleSave();
  }

  /// Edit isi file tambahan (nama dipakai sebagai key).
  void updateFileCode(String name, String value) {
    final p = project.value;
    if (p == null) return;
    final lower = name.toLowerCase();
    final nextFiles = <WebProjectFile>[];
    for (final f in p.files) {
      if (f.name.toLowerCase() == lower) {
        nextFiles.add(WebProjectFile(name: f.name, code: value));
      } else {
        nextFiles.add(f);
      }
    }
    project.value = p.copyWith(files: nextFiles, updatedAt: DateTime.now());
    _scheduleSave();
  }

  void openTab() {
    final p = project.value;
    if (p == null || !p.hasCode) return;
    project.value = p.copyWith(isEditorTabOpen: true);
    _scheduleSave();
    refreshPreview(immediate: true);
  }

  void closeTab() {
    final p = project.value;
    if (p == null) return;
    project.value = p.copyWith(isEditorTabOpen: false);
    _scheduleSave();
  }

  void clearProject({bool persist = true}) {
    final session = activeSessionId.value;
    project.value = null;
    previewDocument.value = '';
    consoleEntries.clear();
    _previewTimer?.cancel();
    _saveTimer?.cancel();
    if (persist && session.isNotEmpty) {
      _persistTo(session);
    }
  }

  // ── Live preview ──────────────────────────────────────────────────────

  void _schedulePreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(previewDebounce, _buildPreview);
  }

  void refreshPreview({bool immediate = false}) {
    if (immediate) {
      _previewTimer?.cancel();
      _buildPreview();
      return;
    }
    _schedulePreview();
  }

  void _buildPreview() {
    final p = project.value;
    if (p == null) {
      previewDocument.value = '';
      return;
    }
    previewDocument.value = AiCodeParser.composeDocument(
      html: p.html,
      css: p.css,
      js: p.js,
      headScript: previewConsoleBridge,
    );
  }

  // ── Console panel ─────────────────────────────────────────────────────

  void pushConsole(String level, String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    if (consoleEntries.length >= _maxConsoleEntries) {
      consoleEntries.removeRange(
          0, consoleEntries.length - _maxConsoleEntries + 1);
    }
    consoleEntries.add(PreviewConsoleEntry(
      level: level.isEmpty ? 'log' : level,
      text: clean,
      at: DateTime.now(),
    ));
  }

  void clearConsole() => consoleEntries.clear();

  // ── Prompt untuk chat ─────────────────────────────────────────────────

  /// Konteks kode yang disisipkan ke system prompt setiap kali user mengirim
  /// pesan selama proyek aktif. Menampilkan nama file tiap bahasa + file
  /// tambahan supaya model tahu file mana yang sedang/akan diedit.
  String promptContext() {
    final p = project.value;
    if (p == null || !p.hasCode) return '';
    final b = StringBuffer();
    b.writeln('## Web Editor workspace');
    b.writeln(
        'The user builds a web page in the app editor. The files below are '
        'the current source of truth; do not ask them to paste code again.');
    b.writeln(
        'When you change code, reply with fenced code blocks ONLY for the '
        'languages you actually changed (```html, ```css, or ```js) — '
        'omit the others.');
    b.writeln('Incremental edit rules (very important):');
    b.writeln(
        '- Fix only what the user asked for or what is broken; leave '
        'unrelated parts of the page unchanged.');
    b.writeln(
        '- Emit ONLY the block(s) for changed files. If the user asks to '
        'fix CSS, send only a ```css block — do not resend html or js.');
    b.writeln(
        '- Never output an empty block and never resend an unchanged file '
        'as a placeholder; omitted files are preserved automatically.');
    b.writeln(
        '- The block you do send must be the complete runnable file for '
        'that file (never placeholders like "// rest of code").');
    b.writeln('- Keep HTML as markup only (no <style>/<script> inline); '
        'explain the change briefly outside the blocks.');
    b.writeln('Project title: ${p.title}');
    b.writeln('Files in this project:');
    b.writeln('- index.html (html)');
    b.writeln('- styles.css (css)');
    b.writeln('- app.js (js)');
    for (final f in p.files) {
      b.writeln('- ${f.name}');
    }
    if (p.html.trim().isNotEmpty) {
      b.writeln('### index.html');
      b.writeln('```html');
      b.writeln(p.html);
      b.writeln('```');
    }
    if (p.css.trim().isNotEmpty) {
      b.writeln('### styles.css');
      b.writeln('```css');
      b.writeln(p.css);
      b.writeln('```');
    }
    if (p.js.trim().isNotEmpty) {
      b.writeln('### app.js');
      b.writeln('```js');
      b.writeln(p.js);
      b.writeln('```');
    }
    // File tambahan hanya disertakan sebagai nama + isi singkat; blok fenced
    // hanya dipakai untuk file bawaan (parser hanya mengenali html/css/js).
    for (final f in p.files) {
      if (f.code.trim().isEmpty) continue;
      b.writeln('### ${f.name}');
      b.writeln(f.code);
    }
    return b.toString().trim();
  }

  String? _titleFromHtml(String html) {
    final match =
        RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false)
            .firstMatch(html);
    final raw = match?.group(1)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw.length > 60 ? raw.substring(0, 60) : raw;
  }

  @override
  void onClose() {
    // Simpan proyek ke session yang aktif sebelum controller ditutup.
    _persistTo(activeSessionId.value);
    _previewTimer?.cancel();
    _saveTimer?.cancel();
    super.onClose();
  }
}
