import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../core/constants.dart';
import '../core/ui.dart';
import '../models/workspace_models.dart';
import '../services/cloud_service.dart';
import '../services/hive_service.dart';
import '../services/workspace_agent.dart';
import '../services/workspace_service.dart';

/// Controller tab **Code** (khusus desktop).
///
/// Alur kerjanya meniru agent coding: pilih folder project → pilih file →
/// minta AI menganalisa/memperbaiki → AI mengusulkan isi file baru → user
/// menekan "Terapkan" (file asli dibackup dulu) → jalankan build/test dari
/// panel terminal.
class WorkspaceController extends GetxController {
  final WorkspaceService _service = Get.find<WorkspaceService>();
  final HiveService _hive = Get.find<HiveService>();

  final root = Rxn<String>();
  final recentRoots = <String>[].obs;
  final files = <WorkspaceFile>[].obs;
  final visibleFiles = <WorkspaceFile>[].obs;
  final fileQuery = ''.obs;
  final isScanning = false.obs;

  final activePath = Rxn<String>();
  final originalContent = ''.obs;
  final isEditorDirty = false.obs;
  final editorController = TextEditingController();

  /// Daftar file yang sedang dibuka di editor (tab). File aktif
  /// ditandai lewat `activePath` — VS Code tidak menutup tab lain saat
  /// kamu berpindah tab aktif.
  final openTabs = <String>[].obs;

  /// File yang selalu ikut dikirim sebagai konteks ke model.
  final contextPaths = <String>{}.obs;

  /// Model yang dipakai untuk aksi AI di tab Code (Agent / Build + Fix).
  /// Kosong = pakai model aktif aplikasi (default dari Model List).
  final codeModel = ''.obs;

  final messages = <WorkspaceMessage>[].obs;
  final streamingReply = ''.obs;
  final isThinking = false.obs;
  final pendingEdits = <WorkspaceEdit>[].obs;
  final suggestedCommands = <String>[].obs;

  final commandOutput = ''.obs;
  final isRunningCommand = false.obs;
  final commandInput = TextEditingController();
  final chatInput = TextEditingController();
  final lastCommand = Rxn<CommandResult>();
  final statusText = ''.obs;

  /// Panel kode di samping chat (khusus desktop) sedang terbuka.
  final chatPanelOpen = false.obs;

  /// Animasi "sedang mengedit file" saat usulan AI diterapkan.
  final isApplyingEdits = false.obs;
  final applyingPath = ''.obs;
  final editFlashTick = 0.obs;

  bool get isSupported => _service.isSupported;
  void setCodeModel(String value) => codeModel.value = value;
  bool get hasWorkspace => (root.value ?? '').isNotEmpty;
  bool get isBusy => isThinking.value || isRunningCommand.value;
  String get projectLabel => detectProjectLabel(files);
  List<WorkspaceCommandSuggestion> get commandSuggestions =>
      detectProjectCommands(files);

  WorkspaceFile? get activeFile {
    final path = activePath.value;
    if (path == null) return null;
    for (final file in files) {
      if (file.relativePath == path) return file;
    }
    return null;
  }

  /// Cari WorkspaceFile dari tab terbuka (dipakai untuk ikon tab).
  WorkspaceFile? openTabFile(String path) {
    for (final file in files) {
      if (file.relativePath == path) return file;
    }
    return null;
  }

  String get activeContent => editorController.text;
  bool get canUndoEdit => pendingEdits.isNotEmpty;

  @override
  void onInit() {
    super.onInit();
    editorController.addListener(_onEditorChanged);
    if (!isSupported) return;
    _restoreWorkspace();
  }

  @override
  void onClose() {
    editorController.dispose();
    commandInput.dispose();
    chatInput.dispose();
    super.onClose();
  }

  void _onEditorChanged() {
    final dirty = editorController.text != originalContent.value;
    if (isEditorDirty.value != dirty) isEditorDirty.value = dirty;
  }

  Future<void> _restoreWorkspace() async {
    final saved = _hive.getSetting<List>(AppConstants.keyWorkspaceRecentRoots);
    if (saved != null) {
      recentRoots.value = saved
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .take(8)
          .toList();
    }
    final last = _hive.getSetting<String>(AppConstants.keyWorkspaceRoot) ?? '';
    if (last.trim().isNotEmpty) {
      await openWorkspace(last, addRecent: false);
    }
  }

  /// Pilih folder project lewat dialog Windows.
  Future<void> chooseWorkspace() async {
    if (!isSupported) {
      showToast('Khusus desktop',
          'Tab Code hanya tersedia di aplikasi Windows.', tone: ToastTone.info);
      return;
    }
    final picked = await _service.pickFolder();
    if (picked == null) return;
    await openWorkspace(picked);
  }

  /// Buka folder project (dari dialog atau daftar recent).
  Future<void> openWorkspace(String path, {bool addRecent = true}) async {
    if (!isSupported) return;
    root.value = path;
    activePath.value = null;
    originalContent.value = '';
    editorController.text = '';
    isEditorDirty.value = false;
    contextPaths.clear();
    pendingEdits.clear();
    suggestedCommands.clear();
    streamingReply.value = '';
    fileQuery.value = '';
    commandOutput.value = '';
    lastCommand.value = null;
    messages
      ..clear()
      ..add(WorkspaceMessage(
        role: 'system',
        text: 'Workspace dibuka: "${_folderName(path)}"\n'
            'Pilih file di panel kiri, lalu minta AI menganalisa atau '
            'memperbaiki. Semua perubahan file menunggu persetujuanmu.',
      ));
    if (addRecent) {
      recentRoots.remove(path);
      recentRoots.insert(0, path);
      if (recentRoots.length > 8) {
        recentRoots.removeRange(8, recentRoots.length);
      }
      await _hive.setSetting(
          AppConstants.keyWorkspaceRecentRoots, recentRoots.toList());
      await _hive.setSetting(AppConstants.keyWorkspaceRoot, path);
    }
    await refreshFiles();
  }

  Future<void> refreshFiles() async {
    final workspace = root.value;
    if (workspace == null || !isSupported) return;
    isScanning.value = true;
    try {
      files.value = await _service.listFiles(workspace);
      _applyFilter();
      statusText.value =
          '${files.length} file · $projectLabel';
    } catch (error) {
      showToast('Gagal memindai folder', '$error', tone: ToastTone.error);
    } finally {
      isScanning.value = false;
    }
  }

  void setFileQuery(String value) {
    fileQuery.value = value;
    _applyFilter();
  }

  void _applyFilter() {
    final query = fileQuery.value.trim().toLowerCase();
    if (query.isEmpty) {
      visibleFiles.value = List<WorkspaceFile>.from(files);
      return;
    }
    final terms = query.split(RegExp(r'\s+'));
    visibleFiles.value = files.where((file) {
      final path = file.relativePath.toLowerCase();
      return terms.every(path.contains);
    }).toList();
  }

  /// Buka file di editor (isi lama yang belum disimpan tetap di editor sampai
  /// user memilih; view yang menanyakan konfirmasi).
  /// Buffer teks yang diedit tetapi belum disimpan ke disk. Kunci = relative
  /// path; nilai = teks unsaved. Disk hanya diubah saat `saveFile()`.
  /// Map ini per-tab, jadi perubahan pada file lain tidak hilang saat
  /// berpindah tab.
  final openBuffers = <String, String>{}.obs;
  final _openOriginals = <String, String>{};

  Future<void> openFileAt(String relativePath, {bool force = false}) async {
    final workspace = root.value;
    if (workspace == null) return;
    if (!force && isEditorDirty.value && activePath.value != relativePath) {
      // File aktif sekarang sedang dimodifikasi — biarkan tersimpan di tab
      // aktif, hanya pindah fokus ke tab lain. Editor harus menyimpan isi
      // tab lama ke openBuffers dulu.
      await _stashCurrentBuffer();
    }
    final abs = _service.absolute(workspace, relativePath);
    final text = await _service.readText(abs);
    if (text == null) {
      showToast('Tidak bisa membaca file',
          '$relativePath mungkin biner atau terkunci.', tone: ToastTone.error);
      return;
    }
    _openOriginals[relativePath] = text;
    if (!openTabs.contains(relativePath)) openTabs.add(relativePath);
    activePath.value = relativePath;
    final buffer = openBuffers[relativePath];
    originalContent.value = text;
    if (buffer != null && buffer != text) {
      editorController.text = buffer;
      isEditorDirty.value = true;
    } else {
      openBuffers.remove(relativePath);
      editorController.text = text;
      isEditorDirty.value = false;
    }
  }

  Future<void> _stashCurrentBuffer() async {
    final cur = activePath.value;
    if (cur == null) return;
    if (editorController.text != originalContent.value) {
      openBuffers[cur] = editorController.text;
    } else {
      openBuffers.remove(cur);
    }
  }

  /// Pindah antar tab editor. Tab lama dipertahankan isinya di openBuffers.
  Future<void> switchTab(String path) async {
    if (path == activePath.value) return;
    if (!openTabs.contains(path)) return;
    await _stashCurrentBuffer();
    await openFileAt(path, force: true);
  }

  /// Tutup satu tab tertentu. Jika tab yang ditutup sedang aktif, pindah ke
  /// tab berikutnya yang masih terbuka. Jika tidak ada tab tersisa, editor
  /// kosong.
  Future<void> closeTab(String path) async {
    _openOriginals.remove(path);
    openBuffers.remove(path);
    final wasActive = path == activePath.value;
    openTabs.remove(path);
    if (wasActive) {
      if (openTabs.isEmpty) {
        activePath.value = null;
        originalContent.value = '';
        editorController.text = '';
        isEditorDirty.value = false;
        return;
      }
      await openFileAt(openTabs.last, force: true);
    }
  }

  void closeFile() {
    activePath.value = null;
    originalContent.value = '';
    editorController.text = '';
    isEditorDirty.value = false;
  }

  /// Buat file baru di dalam workspace lalu buka di editor.
  Future<void> createFile(String relativePath) async {
    final workspace = root.value;
    if (workspace == null) return;
    final clean = normalizeWorkspacePath(relativePath);
    if (clean.isEmpty) {
      showToast('Path tidak valid',
          'Pakai path relatif, mis. lib/fitur_baru.dart',
          tone: ToastTone.warning);
      return;
    }
    final abs = _service.absolute(workspace, clean);
    if (await workspaceFileSize(abs) >= 0) {
      showToast('File sudah ada', clean, tone: ToastTone.warning);
      await openFileAt(clean, force: true);
      return;
    }
    try {
      await _service.writeText(abs, '');
      await refreshFiles();
      await openFileAt(clean, force: true);
      setFileQuery('');
      showToast('File dibuat', clean, tone: ToastTone.success);
    } catch (error) {
      showToast('Gagal membuat file', '$error', tone: ToastTone.error);
    }
  }

  /// Hapus file workspace (butuh konfirmasi dari view).
  Future<void> deleteFile(String relativePath) async {
    final workspace = root.value;
    if (workspace == null) return;
    final clean = normalizeWorkspacePath(relativePath);
    if (clean.isEmpty) return;
    try {
      await _service.deletePath(_service.absolute(workspace, clean));
      if (activePath.value == clean) closeFile();
      pendingEdits.removeWhere((edit) => edit.path == clean);
      await refreshFiles();
      showToast('Dihapus', clean, tone: ToastTone.success);
    } catch (error) {
      showToast('Gagal menghapus', '$error', tone: ToastTone.error);
    }
  }

  Future<void> saveEditor() async {
    final workspace = root.value;
    final path = activePath.value;
    if (workspace == null || path == null) return;
    final abs = _service.absolute(workspace, path);
    try {
      await _service.backup(workspace, path);
      await _service.writeText(abs, editorController.text);
      _openOriginals[path] = editorController.text;
      openBuffers.remove(path);
      originalContent.value = editorController.text;
      isEditorDirty.value = false;
      editFlashTick.value++;
      await refreshFiles();
      showToast('Tersimpan', path, tone: ToastTone.success);
    } catch (error) {
      showToast('Gagal menyimpan', '$error', tone: ToastTone.error);
    }
  }

  /// Buka/tutup panel kode di samping chat.
  void toggleChatPanel() {
    if (!hasWorkspace) {
      showToast('Belum ada workspace',
          'Buka folder project dulu di tab Code.', tone: ToastTone.warning);
      return;
    }
    chatPanelOpen.toggle();
  }

  void toggleContext(String relativePath) {    if (contextPaths.contains(relativePath)) {
      contextPaths.remove(relativePath);
      return;
    }
    if (contextPaths.length >= 6) {
      showToast('Konteks penuh',
          'Maksimal 6 file tambahan. Hapus salah satu dulu.',
          tone: ToastTone.warning);
      return;
    }
    contextPaths.add(relativePath);
  }

  // ── Agent ─────────────────────────────────────────────────────────────

  Future<void> send() async {
    final text = chatInput.text.trim();
    if (text.isEmpty || isThinking.value) return;
    chatInput.clear();
    await ask(text);
  }

  Future<void> analyzeProject() => ask(
      'Analisa project ini. Jelaskan struktur & arsitektur secara singkat, '
      'sebutkan file paling penting, lalu daftar masalah/bug nyata yang kamu '
      'temukan. Jangan ubah file dulu.');

  Future<void> explainActive() {
    final path = activePath.value;
    if (path == null) {
      showToast('Pilih file dulu', 'Buka satu file untuk dijelaskan.',
          tone: ToastTone.warning);
      return Future.value();
    }
    return ask('Jelaskan cara kerja file $path secara ringkas: fungsi utama, '
        'alur data, dan bagian yang rawan bug.');
  }

  Future<void> reviewActive() {
    final path = activePath.value;
    if (path == null) {
      showToast('Pilih file dulu', 'Buka satu file untuk direview.',
          tone: ToastTone.warning);
      return Future.value();
    }
    return ask('Review file $path. Cari bug, race condition, dan error '
        'handling yang kurang. Kalau perlu perbaikan, tulis file lengkapnya '
        'dalam blok path=$path.');
  }

  Future<void> fixActive() {
    final path = activePath.value;
    if (path == null) {
      showToast('Pilih file dulu', 'Buka satu file untuk diperbaiki.',
          tone: ToastTone.warning);
      return Future.value();
    }
    return ask('Perbaiki file $path. Tulis versi lengkap file yang sudah '
        'diperbaiki dalam blok path=$path, lalu jelaskan perubahannya singkat.');
  }

  Future<void> fixBuildErrors() {
    final last = lastCommand.value;
    if (last == null || last.output.trim().isEmpty) {
      showToast('Belum ada output build',
          'Jalankan build/test dulu di panel Terminal.', tone: ToastTone.warning);
      return Future.value();
    }
    final output = last.output.length > 12000
        ? '${last.output.substring(0, 12000)}\n… (dipotong)'
        : last.output;
    return ask('Perintah `$last.command` gagal (exit ${last.exitCode}). '
        'Ini outputnya:\n```text\n$output\n```\n'
        'Cari akar masalahnya dan tulis file yang perlu diperbaiki dalam blok '
        'path=<file>. Jangan mengubah hal yang tidak berhubungan.');
  }

  /// Kirim instruksi ke model + konteks workspace.
  Future<void> ask(String instruction) async {
    if (!isSupported) return;
    if (isThinking.value) {
      showToast('Masih bekerja', 'Tunggu jawaban sebelumnya selesai.',
          tone: ToastTone.warning);
      return;
    }
    final workspace = root.value;
    if (workspace == null) {
      showToast('Belum ada workspace', 'Buka folder project dulu.',
          tone: ToastTone.warning);
      return;
    }
    messages.add(WorkspaceMessage(role: 'user', text: instruction));
    streamingReply.value = '';
    isThinking.value = true;
    pendingEdits.clear();
    suggestedCommands.clear();

    try {
      final mentions = extractMentions(instruction);
      final mentionPaths = mentions.expand((m) => resolveMentionPaths(workspace, m)).toSet();
      final contextFiles = await _collectContextFiles(
        workspace,
        extra: mentionPaths,
      );
      final systemPrompt = buildCodeAgentSystemPrompt(
        rootName: _folderName(workspace),
        treeText: buildWorkspaceTreeText(files, pinned: contextPaths),
        contextFiles: contextFiles,
        commands: commandSuggestions,
      );
      final history = <Map<String, dynamic>>[];
      final recent = messages
          .where((m) => m.role == 'user' || m.role == 'assistant')
          .toList();
      final start = recent.length > 8 ? recent.length - 8 : 0;
      for (final message in recent.sublist(start)) {
        final text = message.text.length > 3000
            ? '${message.text.substring(0, 3000)}…'
            : message.text;
        history.add({'role': message.role, 'content': text});
      }
      // Pesan terakhir = instruksi baru; jangan dobel di history.
      if (history.isNotEmpty &&
          history.last['role'] == 'user' &&
          history.last['content'] == instruction) {
        history.removeLast();
      }

      final cloud = Get.find<CloudService>();
      final response = await cloud.sendMessage(
        messages: [
          {'role': 'system', 'content': systemPrompt},
          ...history,
          {'role': 'user', 'content': instruction},
        ],
        temperature: 0.25,
        maxTokens: 8192,
        modelOverride: codeModel.value,
        onToken: (token) => streamingReply.value += token,
      );

      if (response.startsWith('ERROR:')) {
        messages.add(WorkspaceMessage(
          role: 'assistant',
          text: response.replaceFirst('ERROR:', '').trim(),
          isError: true,
        ));
        return;
      }

      messages.add(WorkspaceMessage(role: 'assistant', text: response));
      final blocks = parseAgentEdits(response);
      final edits = <WorkspaceEdit>[];
      for (final block in blocks) {
        final abs = _service.absolute(workspace, block.path);
        final original = await _service.readText(abs);
        final stats = lineDiffStats(original, block.content);
        edits.add(WorkspaceEdit(
          path: block.path,
          content: block.content,
          original: original,
          language: block.language.isEmpty
              ? languageForPath(block.path)
              : block.language,
          added: stats.added,
          removed: stats.removed,
        ));
      }
      pendingEdits.value = edits;
      suggestedCommands.value = parseSuggestedCommands(response);
      if (edits.isNotEmpty) {
        messages.add(WorkspaceMessage(
          role: 'system',
          text: 'AI mengusulkan ${edits.length} file. Periksa kartu '
              '"Usulan perubahan" lalu tekan Terapkan.',
        ));
      }
    } catch (error) {
      messages.add(WorkspaceMessage(
        role: 'assistant',
        text: 'Gagal menghubungi model: $error',
        isError: true,
      ));
    } finally {
      isThinking.value = false;
      streamingReply.value = '';
    }
  }

  /// Ambil token `@path` dari instruksi pengguna. Mention ini dipakai untuk
  /// memaksa file/folder terbaca sebagai konteks AI (sama seperti agent
  /// opencode/Claude). Token boleh berupa path relatif
  /// (`lib/views/chat_view.dart`), nama file (`pubspec.yaml`) atau nama
  /// folder (`lib/widgets`).
  Set<String> extractMentions(String instruction) {
    final out = <String>{};
    final matches = RegExp(r'@([A-Za-z0-9_./\\-]+)').allMatches(instruction);
    for (final match in matches) {
      var token = (match.group(1) ?? '').trim();
      if (token.isEmpty) continue;
      token = token.replaceAll('\\', '/');
      while (token.startsWith('./')) {
        token = token.substring(2);
      }
      while (token.startsWith('/')) {
        token = token.substring(1);
      }
      if (token.isNotEmpty) out.add(token);
    }
    return out;
  }

  /// Path file mana dari workspace yang cocok dengan mention `@path`
  /// (cocok dengan file persis ATAU prefix folder). Mengembalikan daftar
  /// path relatif yang bisa dijadikan konteks.
  List<String> resolveMentionPaths(String workspace, String mention) {
    final out = <String>[];
    final clean = normalizeWorkspacePath(mention);
    if (clean.isNotEmpty) {
      final exact = files
          .where((f) => f.relativePath == clean || f.name == clean)
          .map((f) => f.relativePath)
          .toSet()
          .toList();
      out.addAll(exact);
      if (exact.isNotEmpty) return out;
      // Folder: ambil file langsung di bawah mention, atau semua yang
      // memiliki prefix folder ini.
      final prefix = clean.endsWith('/') ? clean : '$clean/';
      final inFolder = files
          .where((f) => f.relativePath.startsWith(prefix))
          .map((f) => f.relativePath)
          .toList();
      out.addAll(inFolder);
    }
    return out;
  }

  Future<Map<String, String>> _collectContextFiles(
    String workspace, {
    Set<String> extra = const {},
  }) async {
    final wanted = <String>{
      if (activePath.value != null) activePath.value!,
      ...contextPaths,
      ...extra,
    };
    final contextSize =
        _hive.getSetting<int>(AppConstants.keyContextSize) ?? 8192;
    final totalBudget = (contextSize * 1.6).round().clamp(12000, 72000);
    final perFile = (totalBudget * 0.35).round().clamp(6000, 24000);
    final out = <String, String>{};
    var used = 0;
    for (final path in wanted.take(WorkspaceContextBudget.maxFiles)) {
      final abs = _service.absolute(workspace, path);
      final text = await _service.readText(abs, maxBytes: perFile);
      if (text == null || text.trim().isEmpty) continue;
      if (used + text.length > totalBudget) break;
      out[path] = text;
      used += text.length;
    }
    return out;
  }

  // ── Terapkan / batalkan usulan AI ─────────────────────────────────────

  Future<void> applyEdits() async {
    final workspace = root.value;
    if (workspace == null || pendingEdits.isEmpty) return;
    final edits = List<WorkspaceEdit>.from(pendingEdits);
    var applied = 0;
    isApplyingEdits.value = true;
    try {
      for (final edit in edits) {
        applyingPath.value = edit.path;
        await _service.backup(workspace, edit.path);
        await _service.writeText(
            _service.absolute(workspace, edit.path), edit.content);
        applied++;
        // Jeda kecil: memberi kesempatan UI menampilkan animasi
        // "sedang mengedit <file>" seperti agent editor.
        await Future<void>.delayed(const Duration(milliseconds: 260));
      }
      pendingEdits.clear();
      messages.add(WorkspaceMessage(
        role: 'system',
        text: 'Menerapkan $applied file. Backup asli ada di '
            '.piercingblow/backups.',
      ));
      final active = activePath.value;
      await refreshFiles();
      if (active != null) {
        await openFileAt(active, force: true);
      }
      showToast('Perubahan diterapkan', '$applied file ditulis.',
          tone: ToastTone.success);
    } catch (error) {
      showToast('Gagal menerapkan', '$error', tone: ToastTone.error);
    } finally {
      isApplyingEdits.value = false;
      applyingPath.value = '';
      editFlashTick.value++;
    }
  }

  void discardEdits() {
    pendingEdits.clear();
    messages.add(WorkspaceMessage(
      role: 'system',
      text: 'Usulan perubahan dibatalkan. Tidak ada file yang diubah.',
    ));
  }

  // ── Terminal / build ──────────────────────────────────────────────────

  Future<void> runCommand([String? command]) async {
    final workspace = root.value;
    if (workspace == null || isRunningCommand.value) return;
    final cmd = (command ?? commandInput.text).trim();
    if (cmd.isEmpty) return;
    commandInput.text = cmd;
    isRunningCommand.value = true;
    commandOutput.value = '> $cmd\n';
    try {
      final result = await _service.run(
        workspace,
        cmd,
        onOutput: (chunk) {
          if (commandOutput.value.length > 220000) return;
          commandOutput.value += chunk;
        },
      );
      lastCommand.value = result;
      commandOutput.value += '\n${result.summary}\n';
      await refreshFiles();
    } catch (error) {
      commandOutput.value += '\nGagal: $error\n';
    } finally {
      isRunningCommand.value = false;
    }
  }

  void clearCommandOutput() {
    commandOutput.value = '';
    lastCommand.value = null;
  }

  /// Jalankan build yang terdeteksi, lalu otomatis minta AI memperbaiki
  /// error-nya (loop agent seperti opencode: build → baca error → patch).
  Future<void> buildAndFix() async {
    final suggestions = commandSuggestions;
    if (suggestions.isEmpty) {
      showToast('Tidak ada perintah build',
          'Project ini belum dikenali. Jalankan perintah manual di Terminal.',
          tone: ToastTone.warning);
      return;
    }
    final build = suggestions.firstWhere(
      (item) => item.label.toLowerCase().contains('build'),
      orElse: () => suggestions.first,
    );
    await runCommand(build.command);
    final last = lastCommand.value;
    if (last == null) return;
    if (last.ok) {
      showToast('Build sukses', build.command, tone: ToastTone.success);
      return;
    }
    await fixBuildErrors();
  }

  /// Mulai percakapan baru dengan model (tidak menyentuh file).
  void resetConversation() {
    messages.clear();
    streamingReply.value = '';
    pendingEdits.clear();
    suggestedCommands.clear();
    messages.add(WorkspaceMessage(
      role: 'system',
      text: 'Sesi baru. Pilih file atau minta AI menganalisa project.',
    ));
  }

  void copySuggestionsToInput(String command) {
    commandInput.text = command;
  }

  /// Buka file aktif di File Explorer (Windows).
  Future<void> revealActive() async {
    final workspace = root.value;
    final path = activePath.value;
    if (workspace == null || path == null) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    final abs = _service.absolute(workspace, path)
        .replaceAll('/', r'\');
    await _service.run(workspace, 'explorer /select,"$abs"');
  }

  /// Salin path relatif file aktif ke clipboard.
  Future<void> copyActivePath() async {
    final path = activePath.value;
    if (path == null) return;
    await _copyToClipboard(path);
  }

  Future<void> _copyToClipboard(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
      showToast('Disalin', text, tone: ToastTone.success);
    } catch (_) {}
  }

  Future<void> copyMessage(WorkspaceMessage message) =>
      _copyToClipboard(message.text);

  String _folderName(String path) {
    final cleaned = path.replaceAll('\\', '/');
    final parts =
        cleaned.split('/').where((part) => part.trim().isNotEmpty).toList();
    if (parts.isEmpty) return path;
    return parts.last;
  }

  /// Info singkat untuk header: jumlah file + ukuran.
  String get workspaceSummary {
    if (!hasWorkspace) return '';
    var bytes = 0;
    for (final file in files) {
      bytes += file.size;
    }
    final mb = bytes / (1024 * 1024);
    final size = mb >= 1
        ? '${mb.toStringAsFixed(1)} MB'
        : '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${files.length} file · $size';
  }

  String get activeLanguage =>
      activePath.value == null ? 'plaintext' : languageForPath(activePath.value!);

  /// Dipakai view untuk menampilkan cuplikan cepat pada file besar.
  String prettyActiveContent({int maxChars = 120000}) {
    final text = editorController.text;
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars)}\n\n… (dipotong untuk ditampilkan)';
  }

  /// Path lengkap file aktif (untuk ditampilkan di header).
  String? get activeAbsolutePath {
    final workspace = root.value;
    final path = activePath.value;
    if (workspace == null || path == null) return null;
    return _service.absolute(workspace, path);
  }

  /// Ekspor ringkasan workspace sebagai teks (dipakai tombol "Copy ringkasan").
  String buildWorkspaceDigest() {
    final buffer = StringBuffer()
      ..writeln('Workspace: ${root.value ?? '-'}')
      ..writeln('Project: $projectLabel')
      ..writeln('Files: ${files.length}');
    for (final file in files.take(300)) {
      buffer.writeln('- ${file.relativePath} (${file.size} B)');
    }
    return buffer.toString();
  }

  /// Untuk tombol "Copy ringkasan".
  Future<void> copyDigest() => _copyToClipboard(buildWorkspaceDigest());

  /// Konversi state ke JSON (dipakai untuk debugging / test).
  String debugStateJson() => jsonEncode({
        'root': root.value,
        'files': files.length,
        'active': activePath.value,
        'pendingEdits': pendingEdits.map((e) => e.path).toList(),
      });
}
