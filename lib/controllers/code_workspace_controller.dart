import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';

import '../core/constants.dart';
import '../models/web_project_model.dart';
import '../services/hive_service.dart';
import '../utils/ai_code_parser.dart';

/// State proyek Editor web (HTML/CSS/JS) + live preview.
///
/// Controller ini sengaja tidak menyentuh backend: kode hanya disimpan di
/// Hive lokal dan dikirim ke model sebagai bagian dari prompt chat.
class CodeWorkspaceController extends GetxController {
  final Rxn<WebProjectModel> project = Rxn<WebProjectModel>();

  /// Dokumen preview yang sudah digabung + jembatan console.
  final RxString previewDocument = ''.obs;

  /// `preview`, `html`, `css`, atau `js`.
  final RxString activePane = 'preview'.obs;
  final RxBool showLineNumbers = true.obs;
  final RxBool showConsole = false.obs;
  final RxList<PreviewConsoleEntry> consoleEntries =
      <PreviewConsoleEntry>[].obs;

  Timer? _previewTimer;
  Timer? _saveTimer;

  static const Duration previewDebounce = Duration(milliseconds: 400);
  static const int _maxConsoleEntries = 200;

  @override
  void onInit() {
    super.onInit();
    _restore();
  }

  bool get hasProject => project.value?.hasCode == true;

  bool get isEditorVisible =>
      hasProject && (project.value?.isEditorTabOpen ?? false);

  String get title => project.value?.title ?? 'Untitled project';

  // ── Persistence ───────────────────────────────────────────────────────

  void _restore() {
    try {
      if (!Get.isRegistered<HiveService>()) return;
      final raw = Get.find<HiveService>()
          .getSetting<String>(AppConstants.keyWebEditorProject);
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final restored = WebProjectModel.fromMap(decoded);
      if (restored == null) return;
      project.value = restored;
      if (restored.hasCode) refreshPreview(immediate: true);
    } catch (_) {
      // Data rusak tidak boleh menggagalkan startup; mulai proyek kosong.
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _save);
  }

  void _save() {
    try {
      if (!Get.isRegistered<HiveService>()) return;
      final p = project.value;
      final box = Get.find<HiveService>();
      if (p == null) {
        box.settingsBox.delete(AppConstants.keyWebEditorProject);
        return;
      }
      box.setSetting(AppConstants.keyWebEditorProject, jsonEncode(p.toMap()));
    } catch (_) {
      // Penyimpanan best-effort; edit tetap jalan di memori.
    }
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

  void clearProject() {
    project.value = null;
    previewDocument.value = '';
    consoleEntries.clear();
    _previewTimer?.cancel();
    _saveTimer?.cancel();
    _save();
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
  /// pesan selama proyek aktif. Ditulis dengan `write()` agar `$` di kode
  /// pengguna tidak dianggap interpolasi string Dart.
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
        'languages you actually changed — omit the others.');
    b.writeln('Incremental edit rules (very important):');
    b.writeln(
        '- Fix only what the user asked for or what is broken; leave unrelated '
        'parts of the page unchanged.');
    b.writeln(
        '- Emit ONLY the block(s) for changed languages. If the user asks to '
        'fix CSS, send only a ```css block — do not resend html or js.');
    b.writeln(
        '- Never output an empty block and never resend an unchanged language '
        'as a placeholder; omitted languages are preserved automatically.');
    b.writeln(
        '- The block you do send must be the complete runnable file for that '
        'language (never placeholders like "// rest of code").');
    b.writeln('- Keep HTML as markup only (no <style>/<script> inline); explain '
        'the change briefly outside the blocks.');
    b.writeln('Project title: ${p.title}');
    b.writeln('```html');
    b.writeln(p.html);
    b.writeln('```');
    b.writeln('```css');
    b.writeln(p.css);
    b.writeln('```');
    b.writeln('```js');
    b.writeln(p.js);
    b.writeln('```');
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
    _previewTimer?.cancel();
    _saveTimer?.cancel();
    super.onClose();
  }
}
