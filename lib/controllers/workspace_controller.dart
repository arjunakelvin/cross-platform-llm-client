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
import '../services/diff_tracker_service.dart';
import '../services/agent_tools_service.dart';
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

  /// Log aktivitas agent (tool yang sedang/ sudah dijalankan), ditampilkan
  /// live di panel chat supaya user tahu agent benar-benar bekerja.
  final agentActivity = <String>[].obs;

  /// Pelacak perubahan file dari tool agent (Accept / Reject / Undo).
  final DiffTrackerService diffTracker = DiffTrackerService();

  /// Naik setiap kali status diff berubah, supaya widget yang membaca
  /// [diffTracker] ikut rebuild (ChangeNotifier bukan observable GetX).
  final diffTick = 0.obs;

  /// Service eksekutor tool agent untuk workspace yang sedang dibuka.
  AgentToolsService? _agentTools;

  /// Rencana kerja agent (checklist seperti todo list opencode).
  final agentPlan = <AgentPlanStep>[].obs;

  /// Ronde agent saat ini (read → edit → verifikasi → …).
  final agentRound = 0.obs;

  /// Di-set oleh tombol Stop; loop agent berhenti di kesempatan berikutnya.
  bool _stopRequested = false;

  /// Batas waktu maksimum satu round agent (request ke cloud) sebelum
  /// dihentikan dengan error agar tidak kebuntuan selamanya.
  static const Duration _agentRequestTimeout = Duration(minutes: 5);

  /// Batas konteks yang dipertahankan agent (dipadatkan bila melebihi).
  static const int _agentContextMaxChars = 120000;

  /// Izinkan agent menjalankan perintah shell tanpa konfirmasi.
  /// Default mati: perintah hanya diantrikan untuk disetujui user.
  final autoRunCommands = false.obs;

  /// File yang sudah "ditulis" agent di ronde ini (staged, belum ke disk).
  /// Dipakai supaya `read` mengembalikan versi terbaru, bukan isi disk lama.
  final _proposedFiles = <String, String>{};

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
    _agentTools = null;
    diffTracker.dispose();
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
    autoRunCommands.value =
        _hive.getSetting<bool>(AppConstants.keyWorkspaceAutoRun) ?? false;
    if (last.trim().isNotEmpty) {
      await openWorkspace(last, addRecent: false);
    }
  }

  /// Muat riwayat percakapan agent untuk folder project ini.
  void _restoreMessages(String workspace) {
    try {
      final raw = _hive.getSetting<Map>(AppConstants.keyWorkspaceChat);
      final stored = raw?[workspace];
      if (stored is! List || stored.isEmpty) return;
      final restored = <WorkspaceMessage>[];
      for (final item in stored) {
        if (item is! Map) continue;
        final text = (item['text'] ?? '').toString();
        if (text.trim().isEmpty) continue;
        restored.add(WorkspaceMessage(
          role: (item['role'] ?? 'assistant').toString(),
          text: text,
          time: DateTime.tryParse((item['time'] ?? '').toString()),
          isError: item['error'] == true,
        ));
      }
      if (restored.isEmpty) return;
      messages.addAll(restored);
    } catch (_) {
      // Riwayat rusak / versi lama: mulai dari awal saja.
    }
  }

  /// Simpan riwayat percakapan agent (per folder project) ke Hive supaya
  /// tidak hilang saat pindah tab atau aplikasi ditutup.
  Future<void> _persistMessages() async {
    final workspace = root.value;
    if (workspace == null) return;
    try {
      final raw = _hive.getSetting<Map>(AppConstants.keyWorkspaceChat);
      final map = <String, dynamic>{};
      if (raw != null) {
        raw.forEach((key, value) => map[key.toString()] = value);
      }
      final history = messages.where((m) => m.role != 'system').toList();
      final recent = history.length > 80
          ? history.sublist(history.length - 80)
          : history;
      map[workspace] = [
        for (final message in recent)
          {
            'role': message.role,
            'text': message.text,
            'time': message.time.toIso8601String(),
            'error': message.isError,
          }
      ];
      if (map.length > 6) {
        final keys = map.keys.toList();
        for (final key in keys.take(map.length - 6)) {
          map.remove(key);
        }
      }
      await _hive.setSetting(AppConstants.keyWorkspaceChat, map);
    } catch (_) {
      // Penyimpanan riwayat tidak boleh mengganggu alur agent.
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
    agentActivity.clear();
    _proposedFiles.clear();
    _agentTools = null;
    diffTracker.clear();
    diffTick.value++;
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
    _restoreMessages(path);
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

  /// Hentikan agent yang sedang berjalan (round terakhir, shell, request).
  void stopAgent() {
    _stopRequested = true;
    try {
      Get.find<CloudService>().cancel();
    } catch (_) {}
    _agentTools?.cancelShell();
    _pushActivity('Dihentikan user');
  }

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

  /// Jumlah maksimum ronde agent (tool → jawaban → tool → …).
  static const int _maxAgentRounds = 40;

  /// Kirim instruksi ke model + konteks workspace, lalu jalankan loop agent
  /// gaya opencode: model boleh memanggil tool (read/list/grep/glob/bash),
  /// hasilnya dikembalikan, dan model lanjut sampai selesai.
  Future<void> ask(String instruction) async {
    if (!isSupported) {
      showToast('Code tab hanya untuk desktop',
          'Buka aplikasi Windows untuk memakai agent ini.',
          tone: ToastTone.warning);
      return;
    }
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
    agentActivity.clear();
    agentRound.value = 0;
    _proposedFiles.clear();
    _stopRequested = false;
    agentPlan.clear();
    agentPlan.addAll(<AgentPlanStep>[]);
    _agentTools = null;

    try {
      final mentions = extractMentions(instruction);
      final mentionPaths =
          mentions.expand((m) => resolveMentionPaths(workspace, m)).toSet();
      final contextFiles = await _collectContextFiles(
        workspace,
        extra: mentionPaths,
      );
      final systemPrompt = buildCodeAgentSystemPrompt(
        rootName: _folderName(workspace),
        treeText: buildWorkspaceTreeText(files, pinned: contextPaths),
        contextFiles: contextFiles,
        commands: commandSuggestions,
        projectLabel: projectLabel,
        autoRunCommands: autoRunCommands.value,
      );

      final cloud = Get.find<CloudService>();
      final conversation = <Map<String, dynamic>>[
        {'role': 'system', 'content': systemPrompt},
        ..._agentHistory(instruction),
      ];

      final responses = <String>[];
      var rounds = 0;
      while (rounds < _maxAgentRounds) {
        if (_stopRequested) {
          break;
        }
        rounds++;
        agentRound.value = rounds;
        streamingReply.value = '';
        final response = await cloud
            .sendMessage(
              messages: conversation,
              temperature: 0.25,
              maxTokens: 8192,
              modelOverride: codeModel.value,
              onToken: (token) => streamingReply.value += token,
            )
            .timeout(_agentRequestTimeout);

        if (_stopRequested) {
          messages.add(WorkspaceMessage(
            role: 'system',
            text: 'Agent dihentikan oleh user di antara langkah.',
          ));
          break;
        }

        if (response.startsWith('ERROR:')) {
          messages.add(WorkspaceMessage(
            role: 'assistant',
            text: response.replaceFirst('ERROR:', '').trim(),
            isError: true,
          ));
          return;
        }

        responses.add(response);
        conversation.add({'role': 'assistant', 'content': response});

        // Terapkan patch <edit> dulu supaya ronde berikutnya (read/grep)
        // melihat versi file yang sudah diperbarui.
        await _applyAgentPatches(response, workspace);

        final calls = parseAgentToolCalls(response);
        final visible = stripAgentFileBlocks(
                stripAgentPatches(stripAgentToolCalls(response)))
            .trim();
        if (visible.isNotEmpty) {
          messages.add(WorkspaceMessage(role: 'assistant', text: visible));
        }
        if (calls.isEmpty) break;

        final toolOutput = StringBuffer();
        for (final call in calls) {
          toolOutput.writeln(await _runAgentTool(call, workspace));
          if (_stopRequested) break;
        }
        conversation.add({
          'role': 'user',
          'content': '<tool_result>\n${toolOutput.toString().trim()}\n'
              '</tool_result>\n'
              'Lanjutkan tugasnya. Panggil <tool_call> lagi hanya kalau masih '
              'butuh informasi; kalau sudah cukup, selesaikan dengan blok '
              '`path=` dan jawaban singkat.',
        });
      }

      // Kumpulkan semua file yang diusulkan (tool `write` + blok `path=`).
      final combined = responses.join('\n\n');
      for (final block in parseAgentEdits(combined)) {
        _proposedFiles.putIfAbsent(block.path, () => block.content);
      }
      final edits = <WorkspaceEdit>[];
      for (final entry in _proposedFiles.entries) {
        final abs = _service.absolute(workspace, entry.key);
        final original = await _service.readText(abs);
        final stats = lineDiffStats(original, entry.value);
        edits.add(WorkspaceEdit(
          path: entry.key,
          content: entry.value,
          original: original,
          language: languageForPath(entry.key),
          added: stats.added,
          removed: stats.removed,
        ));
      }
      pendingEdits.value = edits;
      final commands = parseSuggestedCommands(combined);
      for (final command in commands) {
        if (!suggestedCommands.contains(command)) suggestedCommands.add(command);
      }
      if (edits.isNotEmpty) {
        messages.add(WorkspaceMessage(
          role: 'system',
          text: 'Agent mengusulkan ${edits.length} file. Periksa kartu '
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
      agentRound.value = 0;
      await _persistMessages();
    }
  }

  /// History percakapan untuk model (tanpa instruksi terbaru, karena
  /// instruksi itu dikirim terpisah di akhir).
  List<Map<String, dynamic>> _agentHistory(String instruction) {
    final history = <Map<String, dynamic>>[];
    final recent =
        messages.where((m) => m.role == 'user' || m.role == 'assistant').toList();
    final start = recent.length > 8 ? recent.length - 8 : 0;
    for (final message in recent.sublist(start)) {
      final text = message.text.length > 3000
          ? '${message.text.substring(0, 3000)}…'
          : message.text;
      history.add({'role': message.role, 'content': text});
    }
    if (history.isNotEmpty &&
        history.last['role'] == 'user' &&
        history.last['content'] == instruction) {
      history.removeLast();
    }
    // Konteks: pertahankan isi akhir; buang awal bila melebihi batas.
    var kept = <Map<String, dynamic>>[];
    var used = 0;
    for (var i = history.length - 1; i >= 0; i--) {
      final message = history[i];
      final size = (message['content'] as String).length;
      if (used + size > _agentContextMaxChars && kept.isNotEmpty) {
        break;
      }
      kept.add(message);
      used += size;
    }
    kept = kept.reversed.toList();
    return kept;
  }

  // ── Tool agent ────────────────────────────────────────────────────────

  void _pushActivity(String text) {
    agentActivity.add(text);
    if (agentActivity.length > 8) {
      agentActivity.removeRange(0, agentActivity.length - 8);
    }
  }

  String _toolLabel(AgentToolCall call) {
    switch (call.name) {
      case 'read':
        return 'Baca ${call.str('path')}';
      case 'read_file':
        return 'Baca ${call.str('path')}';
      case 'list':
        final path = call.str('path');
        return 'Lihat ${path.isEmpty ? 'root project' : path}';
      case 'list_dir':
        final dir = call.str('path');
        return 'Lihat ${dir.isEmpty ? 'root project' : dir}';
      case 'grep':
        return 'Cari "${call.str('pattern')}"';
      case 'grep_search':
        return 'Cari "${call.str('query')}"';
      case 'find_by_name':
        return 'Cari file "${call.str('pattern')}"';
      case 'view_file_outline':
        return 'Outline ${call.str('path')}';
      case 'glob':
        return 'Cocokkan ${call.str('pattern')}';
      case 'bash':
      case 'run_shell':
        final command = call.str('command');
        return autoRunCommands.value
            ? 'Jalankan: $command'
            : 'Saran perintah: $command';
      case 'write':
        return 'Tulis ${call.str('path')}';
      case 'create_file':
        return 'Buat ${call.str('path')}';
      case 'edit_file':
      case 'multi_edit_file':
        return 'Edit ${call.str('path')}';
      case 'delete_file':
        return 'Hapus ${call.str('path')}';
      case 'get_diagnostics':
        return 'Jalankan static analyzer';
      case 'update_plan':
        return 'Rencana diperbarui.';
      case 'fetch_url':
        return 'Buka URL.';
      default:
        return '';
    }
  }

  /// Bangun (atau pakai ulang) service eksekutor 11 tool agent.
  AgentToolsService _toolsFor(String workspace) {
    final existing = _agentTools;
    if (existing != null && existing.root == workspace) return existing;
    final service = AgentToolsService(
      root: workspace,
      tracker: diffTracker,
      autoRunCommands: autoRunCommands.value,
      approveCommand: _approveAgentCommand,
      onOutput: (chunk) {
        if (commandOutput.value.length > 220000) return;
        commandOutput.value += chunk;
      },
      onFileChanged: (path) => _onAgentFileChanged(path),
    );
    _agentTools = service;
    return service;
  }

  /// Minta persetujuan user sebelum agent menjalankan perintah shell.
  Future<bool> _approveAgentCommand(String command) async {
    final risky = AgentToolsService.isRiskyCommand(command);
    if (autoRunCommands.value && !risky) return true;
    final result = await Get.dialog<bool>(
      AlertDialog(
        title: Text(risky ? 'Perintah berisiko' : 'Agent ingin menjalankan'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Perintah ini akan dijalankan di folder project:'),
            const SizedBox(height: 8),
            SelectableText(command,
                style: const TextStyle(
                    fontFamily: 'monospace', fontSize: 12.5)),
            if (risky) ...[
              const SizedBox(height: 10),
              const Text(
                'Perintah ini bisa menghapus / merusak file. Periksa dulu '
                'sebelum mengizinkan.',
                style: TextStyle(color: Color(0xFFE5484D), fontSize: 12),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(Get.context!, rootNavigator: true)
                .pop(false),
            child: const Text('Tolak'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(Get.context!, rootNavigator: true)
                .pop(true),
            child: const Text('Izinkan'),
          ),
        ],
      ),
    );
    return result == true;
  }

  /// Dipanggil setiap agent mengubah file di disk: refresh daftar file,
  /// buka tab file tersebut, dan tampilkan diff-nya.
  Future<void> _onAgentFileChanged(String path) async {
    diffTick.value++;
    _proposedFiles.remove(path);
    await refreshFiles();
    if (!openTabs.contains(path)) openTabs.add(path);
    final workspace = root.value;
    if (workspace == null) return;
    final abs = _service.absolute(workspace, path);
    if (await workspaceFileSize(abs) < 0) {
      // File dihapus agent: kosongkan editor agar diff penghapusan tampil.
      activePath.value = path;
      originalContent.value = '';
      editorController.text = '';
      isEditorDirty.value = false;
      editFlashTick.value++;
      return;
    }
    await openFileAt(path, force: true);
    editFlashTick.value++;
  }

  /// Hentikan perintah shell yang sedang dijalankan agent.
  void cancelAgentShell() {
    _agentTools?.cancelShell();
    isRunningCommand.value = false;
  }

  /// Catatan perubahan terbaru untuk [path] (dipakai DiffCodeViewer).
  FileChangeRecord? changeFor(String path) => diffTracker.changeFor(path);

  /// Terima perubahan agent (file di disk tetap seperti sekarang).
  void acceptDiff(String id) {
    final change = diffTracker.changeById(id);
    diffTracker.acceptChange(id);
    diffTick.value++;
    if (change != null) {
      showToast('Perubahan diterima', change.filePath,
          tone: ToastTone.success);
    }
  }

  /// Tolak perubahan agent: kembalikan file ke isi sebelum diedit, hapus file
  /// baru, atau buat ulang file yang dihapus.
  Future<void> rejectDiff(String id) async {
    final workspace = root.value;
    final change = diffTracker.changeById(id);
    if (workspace == null || change == null) return;
    diffTracker.rejectChange(id);
    try {
      final abs = _service.absolute(workspace, change.filePath);
      if (change.changeType == DiffChangeType.created) {
        await _service.deletePath(abs);
        openTabs.remove(change.filePath);
        openBuffers.remove(change.filePath);
        if (activePath.value == change.filePath) {
          activePath.value = null;
          originalContent.value = '';
          editorController.text = '';
          isEditorDirty.value = false;
        }
      } else {
        await _service.writeText(abs, change.originalContent);
        if (!openTabs.contains(change.filePath)) {
          openTabs.add(change.filePath);
        }
        await openFileAt(change.filePath, force: true);
      }
      await refreshFiles();
      diffTick.value++;
      showToast('Perubahan dibatalkan', change.filePath,
          tone: ToastTone.success);
    } catch (error) {
      showToast('Gagal mengembalikan file', '$error', tone: ToastTone.error);
    }
  }

  Future<String> _runAgentTool(AgentToolCall call, String workspace) async {
    final label = _toolLabel(call);
    if (label.isNotEmpty) _pushActivity(label);
    try {
      switch (call.name) {
        case 'read':
          return await _toolRead(call, workspace);
        case 'list':
          return _toolList(call);
        case 'grep':
          return await _toolGrep(call, workspace);
        case 'glob':
          return _toolGlob(call);
        case 'bash':
          return await _toolBash(call, workspace);
        case 'write':
          return _toolWrite(call);
        case 'list_dir':
        case 'find_by_name':
        case 'grep_search':
        case 'read_file':
        case 'view_file_outline':
        case 'create_file':
        case 'edit_file':
        case 'multi_edit_file':
        case 'delete_file':
          return await _toolsFor(workspace).execute(call.name, call.args);
        case 'run_shell':
        case 'get_diagnostics': {
          isRunningCommand.value = true;
          try {
            final output =
                await _toolsFor(workspace).execute(call.name, call.args);
            await refreshFiles();
            return output;
          } finally {
            isRunningCommand.value = false;
          }
        }
        case 'update_plan':
          return await _toolUpdatePlan(call);
        case 'fetch_url':
          return await _toolsFor(workspace).execute('fetch_url', call.args);
        default:
          return 'Error: tool "${call.name}" tidak dikenal. Tool yang ada: '
              '${agentToolNames.join(', ')}.';
      }
    } catch (error) {
      return 'Error menjalankan ${call.name}: $error';
    }
  }

  Future<String> _toolRead(AgentToolCall call, String workspace) async {
    final rel = normalizeWorkspacePath(call.str('path'));
    if (rel.isEmpty) return 'Error: `read` butuh "path" relatif.';
    final staged = _proposedFiles[rel];
    final text = staged ??
        await _service.readText(_service.absolute(workspace, rel));
    if (text == null) {
      return 'Error: "$rel" tidak bisa dibaca (biner/terkunci). Pakai `list` '
          'atau `glob` untuk menemukan path yang benar.';
    }
    final lines = text.split('\n');
    var offset = call.intOr('offset', 1);
    if (offset < 1) offset = 1;
    var limit = call.intOr('limit', 200);
    if (limit < 1) limit = 200;
    if (limit > 400) limit = 400;
    final startIdx = offset - 1;
    if (startIdx >= lines.length) {
      return 'Error: offset $offset di luar file ($rel punya ${lines.length} '
          'baris).';
    }
    var endIdx = startIdx + limit;
    if (endIdx > lines.length) endIdx = lines.length;
    final buffer = StringBuffer()
      ..writeln('File: $rel (${lines.length} baris)'
          '${staged != null ? ' [staged, belum ditulis ke disk]' : ''}');
    for (var i = startIdx; i < endIdx; i++) {
      buffer.writeln('${(i + 1).toString().padLeft(5)}| ${lines[i]}');
    }
    if (endIdx < lines.length) {
      buffer.writeln('… ${lines.length - endIdx} baris lagi. '
          'Lanjut dengan offset=${endIdx + 1}.');
    }
    return buffer.toString();
  }

  String _toolList(AgentToolCall call) {
    final prefix = normalizeWorkspacePath(call.str('path'));
    final needle = prefix.isEmpty
        ? ''
        : (prefix.endsWith('/') ? prefix : '$prefix/');
    final matches = files
        .where((f) =>
            prefix.isEmpty ||
            f.relativePath == prefix ||
            f.relativePath.startsWith(needle))
        .toList();
    if (matches.isEmpty) {
      return 'Tidak ada file di "${prefix.isEmpty ? '.' : prefix}". '
          'Coba `glob` untuk mencari berdasarkan pola.';
    }
    const cap = 250;
    final buffer = StringBuffer(
        'Folder: ${prefix.isEmpty ? '.' : prefix} (${matches.length} file)\n');
    for (final file in matches.take(cap)) {
      buffer.writeln(file.relativePath);
    }
    if (matches.length > cap) {
      buffer.writeln('… ${matches.length - cap} file lagi (persempit "path").');
    }
    return buffer.toString();
  }

  Future<String> _toolGrep(AgentToolCall call, String workspace) async {
    final pattern = call.str('pattern');
    if (pattern.isEmpty) return 'Error: `grep` butuh "pattern".';
    final ignoreCase = call.boolOr('ignoreCase', true);
    RegExp regex;
    try {
      regex = RegExp(pattern, caseSensitive: !ignoreCase);
    } catch (_) {
      regex = RegExp(RegExp.escape(pattern), caseSensitive: !ignoreCase);
    }
    final prefix = normalizeWorkspacePath(call.str('path'));
    final needle = prefix.isEmpty
        ? ''
        : (prefix.endsWith('/') ? prefix : '$prefix/');
    final candidates = files
        .where((f) =>
            (prefix.isEmpty ||
                f.relativePath == prefix ||
                f.relativePath.startsWith(needle)) &&
            f.size <= 400000)
        .take(150)
        .toList();
    final hits = <String>[];
    for (final file in candidates) {
      if (hits.length >= 120) break;
      final text = _proposedFiles[file.relativePath] ??
          await _service.readText(
            _service.absolute(workspace, file.relativePath),
            maxBytes: 400000,
          );
      if (text == null || text.isEmpty) continue;
      final lines = text.split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (!regex.hasMatch(lines[i])) continue;
        final preview = lines[i].trim();
        hits.add('${file.relativePath}:${i + 1}: '
            '${preview.length > 160 ? '${preview.substring(0, 160)}…' : preview}');
        if (hits.length >= 120) break;
      }
    }
    if (hits.isEmpty) {
      return 'Tidak ada hasil untuk /$pattern/ di '
          '${prefix.isEmpty ? 'workspace' : prefix}.';
    }
    return 'Hasil /$pattern/ (${hits.length}${hits.length >= 120 ? '+' : ''}):\n'
        '${hits.join('\n')}';
  }

  String _toolGlob(AgentToolCall call) {
    final pattern = call.str('pattern').trim();
    if (pattern.isEmpty) return 'Error: `glob` butuh "pattern".';
    final regex = _globToRegExp(pattern);
    final matches = files
        .where((f) => regex.hasMatch(f.relativePath))
        .take(300)
        .toList();
    if (matches.isEmpty) return 'Tidak ada file cocok "$pattern".';
    return 'Cocok "$pattern" (${matches.length}):\n'
        '${matches.map((f) => f.relativePath).join('\n')}';
  }

  RegExp _globToRegExp(String glob) {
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
    return RegExp(buffer.toString(), caseSensitive: false);
  }

  Future<String> _toolBash(AgentToolCall call, String workspace) async {
    final command = call.str('command').trim();
    if (command.isEmpty) return 'Error: `bash` butuh "command".';
    if (!autoRunCommands.value) {
      if (!suggestedCommands.contains(command)) {
        suggestedCommands.add(command);
      }
      return 'Perintah "$command" diantrikan untuk disetujui user di panel '
          'terminal. Kamu TIDAK menerima output-nya di sesi ini — jangan '
          'mengklaim hasilnya.';
    }
    isRunningCommand.value = true;
    commandOutput.value = '> $command\n';
    try {
      final result = await _service.run(
        workspace,
        command,
        onOutput: (chunk) {
          if (commandOutput.value.length > 200000) return;
          commandOutput.value += chunk;
        },
      );
      lastCommand.value = result;
      commandOutput.value += '\n${result.summary}\n';
      await refreshFiles();
      final output = result.output.length > 8000
          ? '${result.output.substring(0, 8000)}\n… (dipotong)'
          : result.output;
      return 'Perintah: $command\nexit ${result.exitCode}\n$output';
    } finally {
      isRunningCommand.value = false;
    }
  }

  /// Terapkan rencana (checklist) dari tool `update_plan`.
  Future<String> _toolUpdatePlan(AgentToolCall call) async {
    final steps = parseAgentPlanSteps(call.args);
    if (steps.isEmpty) {
      return 'Error: `update_plan` butuh argumen "steps".';
    }
    final current = <AgentPlanStep>[...agentPlan];
    for (final incoming in steps) {
      final idx = current.indexWhere((s) => s.title == incoming.title);
      if (idx < 0) {
        current.add(incoming);
      } else {
        current[idx] = AgentPlanStep(
          title: current[idx].title,
          status: incoming.status,
        );
      }
    }
    agentPlan.clear();
    agentPlan.addAll(current);
    final done = current.where((s) => s.isDone).length;
    return 'Rencana diperbarui: ${current.length} langkah, $done selesai.';
  }

  String _toolWrite(AgentToolCall call) {
    final rel = normalizeWorkspacePath(call.str('path'));
    final content = call.str('content');
    if (rel.isEmpty) return 'Error: `write` butuh "path".';
    if (content.isEmpty) {
      return 'Error: `write` butuh "content" berisi isi file lengkap.';
    }
    _proposedFiles[rel] = content;
    return 'Staged $rel (${content.split('\n').length} baris). User akan '
        'menyetujui sebelum ditulis ke disk.';
  }

  /// Terapkan semua blok `<edit>` pada jawaban model ke buffer staged.
  ///
  /// Pencocokan berbasis baris + `trimRight` supaya toleran terhadap spasi
  /// di akhir baris (penyebab paling umum patch gagal di agent coding).
  Future<void> _applyAgentPatches(String response, String workspace) async {
    final patches = parseAgentPatches(response);
    if (patches.isEmpty) return;
    for (final patch in patches) {
      var current = _proposedFiles[patch.path];
      current ??= await _service.readText(
        _service.absolute(workspace, patch.path),
      );
      if (current == null) {
        _pushActivity('Patch gagal: ${patch.path} tidak bisa dibaca');
        continue;
      }
      final result = _applyPatchToText(current, patch);
      if (!result.ok) {
        _pushActivity('Patch gagal: SEARCH tidak cocok di ${patch.path}');
        continue;
      }
      _proposedFiles[patch.path] = result.text;
      _pushActivity('Patch ${patch.path}');
    }
  }

  ({String text, bool ok}) _applyPatchToText(String text, AgentPatch patch) {
    final sourceLines = text.split('\n');
    final needle = patch.search
        .split('\n')
        .map((line) => line.trimRight())
        .toList();
    while (needle.isNotEmpty && needle.last.trim().isEmpty) {
      needle.removeLast();
    }
    if (needle.isEmpty) return (text: text, ok: false);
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
      final replacement = patch.replace.split('\n');
      // Buang baris kosong terakhir yang biasanya artefak format blok.
      if (replacement.isNotEmpty && replacement.last.trim().isEmpty) {
        replacement.removeLast();
      }
      final merged = <String>[
        ...sourceLines.sublist(0, i),
        ...replacement,
        ...sourceLines.sublist(i + needle.length),
      ];
      return (text: merged.join('\n'), ok: true);
    }
    return (text: text, ok: false);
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
      _proposedFiles.clear();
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
      await _persistMessages();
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
    _proposedFiles.clear();
    messages.add(WorkspaceMessage(
      role: 'system',
      text: 'Usulan perubahan dibatalkan. Tidak ada file yang diubah.',
    ));
    _persistMessages();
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
    agentActivity.clear();
    agentRound.value = 0;
    _proposedFiles.clear();
    messages.add(WorkspaceMessage(
      role: 'system',
      text: 'Sesi baru. Pilih file atau minta AI menganalisa project.',
    ));
    _persistMessages();
  }

  /// Aktif/nonaktifkan eksekusi perintah otomatis oleh agent.
  /// Disimpan di Hive supaya pilihan user tidak hilang setelah restart.
  Future<void> setAutoRunCommands(bool value) async {
    autoRunCommands.value = value;
    await _hive.setSetting(AppConstants.keyWorkspaceAutoRun, value);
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
