import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute, kIsWeb;
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:uuid/uuid.dart';
import 'package:gal/gal.dart';
import '../controllers/settings_controller.dart';
import '../controllers/cloud_model_controller.dart';
import '../controllers/code_workspace_controller.dart';
import '../core/constants.dart';
import '../core/response_variants.dart';
import '../core/ui.dart';
import '../core/routes.dart';
import '../models/ai_model.dart';
import '../models/chat_message.dart';
import '../models/unified_ai_message.dart';
import '../models/chat_session.dart';
import '../services/discord_service.dart';
import '../services/web_search_service.dart';
import '../ffi/sd_ffi_bindings.dart'
    if (dart.library.html) '../ffi/sd_ffi_bindings_web.dart';
import '../services/hive_service.dart';
import '../services/inference_service.dart';
import '../services/cloud_service.dart';
import '../services/context_window.dart';
import '../services/dashboard_config_service.dart';
import '../services/file_safety.dart';
import '../services/local_image_service.dart';
import '../services/app_log_service.dart';
import '../services/image_generation_notification_service.dart';
import '../services/document_extractor_service.dart';
import '../services/model_capability.dart';
import '../services/pdf_exporter.dart';
import '../services/pdf_intent.dart';
import '../services/media_intent.dart';
import '../services/svg_extract.dart';
import '../utils/chat_links.dart';
import '../utils/ai_code_parser.dart';
import '../utils/assistant_text_cleanup.dart';
import '../utils/thought_parser.dart';

const int _visionImageMaxSide = 768;
const int _visionImageJpegQuality = 72;

Uint8List? _resizeVisionImageBytes(Map<String, dynamic> args) {
  final bytes = args['bytes'] as Uint8List;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;

  final longestSide =
      decoded.width > decoded.height ? decoded.width : decoded.height;
  // Selalu encode ulang ke JPEG: mime payload jadi konsisten (web sering
  // mengirim PNG/WEBP) dan ukuran base64 lebih kecil.
  final resized = longestSide <= _visionImageMaxSide
      ? decoded
      : img.copyResize(
          decoded,
          width: decoded.width >= decoded.height ? _visionImageMaxSide : null,
          height: decoded.height > decoded.width ? _visionImageMaxSide : null,
          interpolation: img.Interpolation.average,
        );
  return Uint8List.fromList(
    img.encodeJpg(resized, quality: _visionImageJpegQuality),
  );
}

class ChatController extends GetxController {
  final HiveService _hive = Get.find<HiveService>();
  final _uuid = const Uuid();

  // State
  final sessions = <ChatSession>[].obs;
  final messages = <ChatMessage>[].obs;
  final currentSessionId = ''.obs;
  final isLoading = false.obs;
  final inputText = ''.obs;

  /// Varian respons yang dipilih user. Default = deteksi otomatis model.
  final responseVariant = 'auto'.obs;

  void setResponseVariant(String key) {
    final normalized = resolveResponseVariant(key).key;
    responseVariant.value = normalized;
    _hive.setSetting(AppConstants.keyResponseVariant, normalized);
  }
  final selectedImagePath = Rxn<String>();
  final selectedImageBase64 = Rxn<String>();
  final selectedFileName = Rxn<String>();
  final selectedFileContent = Rxn<String>();
  final selectedFilePath = Rxn<String>();
  final selectedFileType = Rxn<String>();
  final selectedFileSize = 0.obs;

  // Batch Image Generation
  final batchPrompts = <String>[].obs;
  final batchModeAccepted = false.obs;
  final lastBatchImagesBase64 = <String>[].obs;

  // Real-time streaming state — the AI response as it's being generated
  /// True saat aplikasi sedang mencari sumber di web — menampilkan
  /// indikator "Searching the web" di chat.
  final isSearching = false.obs;

  /// Progres pencarian: "Mencari…", "Membaca N sumber…", "Menyusun…".
  final searchStatus = ''.obs;

  /// Buffer pre-directive — menahan token sampai bisa dipastikan apakah
  /// model akan menjawab biasa atau memilih [[websearch: ...]].
  String _preBuf = '';

  /// True setelah dipastikan jawaban bukan directive → alirkan streaming
  /// langsung ke streamingResponse.
  bool _streamingConfirmed = false;

  /// True setelah model memilih web search — token berikutnya dari request
  /// pertama dibuang (query sudah diproses terpisah).
  bool _webSearchDirectiveSeen = false;

  /// Sumber web dari request terakhir, disimpan bersama pesan assistant.
  List<WebCitation> _pendingWebSources = const <WebCitation>[];

  final streamingResponse = ''.obs;
  final isStreaming = false.obs;
  final streamingAttachmentType = Rxn<String>();
  // Posisi antrean server AI (event SSE dari proxy). Null = tidak antre.
  final queueStatus = Rxn<QueueStatus>();

  // Chat ini sudah mencapai batas context model. Sesuai aturan admin,
  // context TIDAK bisa di-reset — user harus mulai chat baru untuk lanjut.
  final contextExhausted = false.obs;

  // Batas RPM (request per model) tercapai. Kolom chat diblokir dan
  // diganti hitung mundur sampai reset periode (Harian / 7 hari).
  final dailyLimitReached = false.obs;
  final resetCountdown = ''.obs;
  Timer? _resetTimer;

  bool get inputBlocked => contextExhausted.value || dailyLimitReached.value;

  // Image generation progress (lightweight, replaces text-heavy updates)
  final imageGenStep = 0.obs;
  final imageGenTotal = 0.obs;
  final imageGenEstimatedSecs = 0.obs;
  final imageGenStartTime = Rxn<DateTime>();
  final imageGenDecoding = false.obs;
  // Cloud image generation: tidak ada progres step, tampilkan indikator
  // indeterminate (shimmer) selama request berjalan.
  final imageGenIndeterminate = false.obs;
  // Video generation (model yang bisa membuat video): tampilkan shimmer
  // "Sedang membuat video…" selama request berjalan.
  final videoGenPending = false.obs;
  // Permintaan PDF (model menulis isi dokumen): tampilkan shimmer
  // "Sedang membuat file…" selama jawaban di-generate.
  final pdfGenPending = false.obs;

  // Speech-to-text
  final isListening = false.obs;
  final sttAvailable = false.obs;
  final _speech = stt.SpeechToText();

  final textController = TextEditingController();
  final inputFocus = FocusNode();
  final scrollController = ScrollController();
  Timer? _scrollTimer;
  bool _followStreaming = true;
  bool _scrollListenerAttached = false;
  int _generationSerial = 0;
  bool _batchCancelled = false;

  @override
  void onInit() {
    super.onInit();
    scrollController.addListener(_handleUserScroll);
    _scrollListenerAttached = true;
    batchModeAccepted.value = _hive.getSetting<bool>(
            AppConstants.keyBatchModeWarningAccepted,
            defaultValue: false) ??
        false;
    final savedVariant = _hive.getSetting<String>(
            AppConstants.keyResponseVariant,
            defaultValue: 'auto') ??
        'auto';
    responseVariant.value = resolveResponseVariant(savedVariant).key;
    loadSessions();
    _initSpeech();
  }

  Future<void> _initSpeech() async {
    try {
      sttAvailable.value = await _speech.initialize(
        onError: (_) => isListening.value = false,
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            isListening.value = false;
          }
        },
      );
    } catch (_) {
      sttAvailable.value = false;
    }
  }

  Future<void> toggleListening() async {
    try {
      if (isListening.value) {
        await _speech.stop();
        isListening.value = false;
        return;
      }
      if (!sttAvailable.value) {
        try {
          final ok = await _speech.initialize();
          sttAvailable.value = ok;
        } catch (_) {
          sttAvailable.value = false;
        }
        if (!sttAvailable.value) return;
      }
      await _speech.listen(
        onResult: (result) {
          textController.text = result.recognizedWords;
          inputText.value = result.recognizedWords;
        },
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 4),
        localeId: 'en_US',
      );
      isListening.value = true;
    } catch (_) {
      isListening.value = false;
    }
  }

  @override
  void onClose() {
    _scrollTimer?.cancel();
    _resetTimer?.cancel();
    if (_scrollListenerAttached) {
      scrollController.removeListener(_handleUserScroll);
    }
    textController.dispose();
    inputFocus.dispose();
    scrollController.dispose();
    super.onClose();
  }

  // ─── Session Management ─────────────────────────

  void acceptBatchMode() {
    batchModeAccepted.value = true;
    _hive.setSetting(AppConstants.keyBatchModeWarningAccepted, true);
  }

  void loadSessions() {
    final raw = _hive.getAllSessions();
    sessions.value = raw.map((m) => ChatSession.fromMap(m)).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  void createNewChat() {
    final id = _uuid.v4();
    final session = ChatSession(id: id, title: 'New Chat');
    // Chat baru = context baru; blokir context penuh dilepas di sini.
    contextExhausted.value = false;
    if (!dailyLimitReached.value) {
      _resetTimer?.cancel();
      resetCountdown.value = '';
    }
    _hive.saveSession(id, session.toMap());
    sessions.insert(0, session);
    openChat(id);
  }

  void _resetInferenceContext() {
    final inference = Get.find<InferenceService>();
    if (inference.isModelLoaded.value) {
      unawaited(inference.resetConversation());
    }
  }

  void openChat(String sessionId) {
    stopGenerating();
    // Pindah chat = mulai dari context chat itu; flag lama tidak berlaku.
    contextExhausted.value = false;
    if (!dailyLimitReached.value) {
      _resetTimer?.cancel();
      resetCountdown.value = '';
    }
    currentSessionId.value = sessionId;
    // Pindah percakapan = pindah proyek editor (tiap chat punya kode sendiri).
    if (kIsWeb && Get.isRegistered<CodeWorkspaceController>()) {
      Get.find<CodeWorkspaceController>().switchSession(sessionId);
    }
    final raw = _hive.getMessagesForChat(sessionId);
    messages.value = raw.map((m) => ChatMessage.fromMap(m)).toList()
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final inference = Get.find<InferenceService>();
    if (inference.isModelLoaded.value) {
      inference.refreshContextInfo();
    }
    _resetInferenceContext();
    _scrollToBottom(force: true);
  }

  void deleteChat(String sessionId) {
    if (currentSessionId.value == sessionId && isLoading.value) {
      stopGenerating();
    }
    _hive.deleteSession(sessionId);
    sessions.removeWhere((s) => s.id == sessionId);
    if (currentSessionId.value == sessionId) {
      currentSessionId.value = '';
      messages.clear();
      contextExhausted.value = false;
      // Hapus proyek editor milik percakapan yang dihapus.
      if (kIsWeb && Get.isRegistered<CodeWorkspaceController>()) {
        Get.find<CodeWorkspaceController>().clearProject(persist: true);
        Get.find<CodeWorkspaceController>().switchSession('');
      }
      if (!dailyLimitReached.value) {
        _resetTimer?.cancel();
        resetCountdown.value = '';
      }
    }
  }

  // ─── Image Handling ─────────────────────────────

  Future<void> pickImage({ImageSource source = ImageSource.gallery}) async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: source,
      maxWidth: _visionImageMaxSide.toDouble(),
      maxHeight: _visionImageMaxSide.toDouble(),
      imageQuality: _visionImageJpegQuality,
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!isSafeMediaBytes(bytes, video: false)) {
      showToast(
        'Berkas ditolak',
        'Isi berkas bukan gambar yang valid (JPG/PNG/WebP) atau mengandung '
            'konten berbahaya.',
        tone: ToastTone.error,
      );
      return;
    }
    await _applyPickedImage(
      bytes: bytes,
      originalName: file.name,
      fallbackPath: file.path,
    );
  }

  /// Simpan gambar sebagai base64 supaya preview + pengiriman multimodal
  /// bekerja di web (blob URL tidak bisa dibaca `dart:io`). Di desktop/mobile
  /// path temp tetap dibuat untuk mesin inference lokal.
  Future<void> _applyPickedImage({
    required Uint8List bytes,
    required String originalName,
    String? fallbackPath,
  }) async {
    var optimized = bytes;
    try {
      optimized =
          await compute(_resizeVisionImageBytes, {'bytes': bytes}) ?? bytes;
    } catch (_) {}

    selectedImageBase64.value = base64Encode(optimized);
    selectedFileName.value = originalName;
    selectedFileType.value = 'image';
    selectedFileContent.value = null;
    selectedFileSize.value = optimized.length;

    if (kIsWeb) {
      selectedImagePath.value = null;
      selectedFilePath.value = null;
    } else {
      try {
        final tempDir = await getTemporaryDirectory();
        final path = '${tempDir.path}/ai_chat_vision_'
            '${DateTime.now().millisecondsSinceEpoch}.jpg';
        await File(path).writeAsBytes(optimized, flush: false);
        selectedImagePath.value = path;
        selectedFilePath.value = path;
        selectedFileSize.value = await File(path).length();
      } catch (_) {
        selectedImagePath.value = fallbackPath;
        selectedFilePath.value = fallbackPath;
      }
    }
    _checkVisionSupport();
  }

  void clearImage({bool deleteFile = true}) {
    final path = selectedImagePath.value;
    selectedImagePath.value = null;
    selectedImageBase64.value = null;
    if (deleteFile && path != null && path.isNotEmpty) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    if (selectedFileType.value == 'image') {
      clearFile();
    }
  }

  void _checkVisionSupport() {
    final s = Get.find<SettingsController>();
    if (s.inferenceMode.value != 'cloud') return;

    final provider = s.cloudProvider.value;
    String modelName = '';
    switch (provider) {
      case 'local':
        modelName = s.localCloudModel.value;
        break;
      case 'anthropic':
        modelName = s.anthropicModel.value;
        break;
      case 'google':
        modelName = s.googleModel.value;
        break;
      case 'kimi':
        modelName = s.kimiModel.value;
        break;
      case 'stability':
        modelName = s.stabilityModel.value;
        break;
      case 'nvidia':
        modelName = s.nvidiaModel.value;
        break;
      case 'openrouter':
        modelName = s.openRouterModel.value;
        break;
      case 'deepseek':
        modelName = s.deepSeekModel.value;
        break;
      case 'custom':
        modelName = s.customCloudModel.value;
        break;
      default:
        modelName = s.openaiModel.value;
        break;
    }

    final model = modelName.toLowerCase();

    // Known vision keywords in cloud model names
    final isVision = model.contains('vision') ||
        model.contains('-vl') ||
        model.contains('gpt-4o') ||
        model.contains('claude-3') ||
        model.contains('gemini') ||
        model.contains('pixtral') ||
        model.contains('llava') ||
        model.contains('omni');

    if (!isVision) {
      showToast(
        'Warning: Text-Only Model',
        'The selected model ($modelName) might not support images. If you get an error, switch to a vision model (like Gemini, GPT-4o, or Claude 3).',
        tone: ToastTone.warning,
        duration: const Duration(seconds: 6),
      );
    }
  }

  /// [documentsOnly] limits the picker to PDF/DOCX/text/code — used for
  /// text-only local models (e.g. GGUF) that can't take images or audio.
  Future<void> pickFile({bool documentsOnly = false}) async {
    try {
      const mediaExtensions = {
        'png', 'jpg', 'jpeg', 'webp', 'gif', 'heic', //
        'mp3', 'm4a', 'wav', 'aac', 'ogg', 'flac',
      };
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'png',
          'jpg',
          'jpeg',
          'webp',
          'gif',
          'heic',
          'pdf',
          'docx',
          'mp3',
          'm4a',
          'wav',
          'aac',
          'ogg',
          'flac',
          'txt',
          'md',
          'json',
          'csv',
          'log',
          'yaml',
          'yml',
          'xml',
          'dart',
          'kt',
          'java',
          'js',
          'ts',
          'py'
        ].where((e) => !documentsOnly || !mediaExtensions.contains(e)).toList(),
        withData: kIsWeb,
      );
      if (result == null) return;
      final file = result.files.single;
      final extension = file.extension?.toLowerCase() ?? '';
      final fileType = _attachmentTypeForExtension(extension);

      // Reject unsupported or extension-less files
      if (documentsOnly && (fileType == 'image' || fileType == 'audio')) {
        showToast(
          'Not supported by this model',
          'This model reads text only. Attach a PDF, DOCX, or text/code file.',
          tone: ToastTone.warning,
        );
        return;
      }

      if (extension.isEmpty || fileType == 'file') {
        showToast(
          'Unsupported file',
          'Only images, audio, PDF, DOCX, and text/code files are supported.',
          tone: ToastTone.warning,
        );
        return;
      }

      if (fileType == 'image') {
        final bytes = file.bytes ??
            (!kIsWeb && file.path != null
                ? await File(file.path!).readAsBytes()
                : null);
        if (bytes == null) return;
        await _applyPickedImage(
          bytes: bytes,
          originalName: file.name,
          fallbackPath: file.path,
        );
        return;
      }

      selectedFileName.value = file.name;
      selectedFilePath.value = file.path;
      selectedFileType.value = fileType;
      selectedFileSize.value = file.size;
      selectedFileContent.value = null;

      selectedImagePath.value = null;
      selectedImageBase64.value = null;

      if (fileType == 'pdf' || fileType == 'docx') {
        final path = file.path;
        if (path != null) {
          try {
            var content = await DocumentExtractorService.extractText(
              path,
              extension,
            );
            selectedFileContent.value = _fitToContext(content);
          } catch (e) {
            Get.find<AppLogService>().warning(
              'Document extraction failed',
              details: e,
            );
            selectedFileContent.value =
                '[Could not extract text from ${selectedFileName.value}: $e]';
          }
        }
      } else if (fileType == 'text') {
        final bytes = file.bytes ??
            (file.path != null ? await File(file.path!).readAsBytes() : null);
        if (bytes == null) return;
        selectedFileSize.value = file.size > 0 ? file.size : bytes.length;
        selectedFileContent.value =
            _fitToContext(utf8.decode(bytes, allowMalformed: true));
      }
    } catch (e) {
      Get.find<AppLogService>().warning('File attachment failed', details: e);
      showToast('File not attached', '$e', tone: ToastTone.error);
    }
  }

  /// Trims extracted document text so it fits the model's context window.
  /// Cloud models get up to 12k chars; local models get roughly half their
  /// context (~4 chars per token), leaving room for history and the reply.
  String _fitToContext(String content) {
    var limit = 12000;
    final s = Get.find<SettingsController>();
    if (s.inferenceMode.value == 'local') {
      final inf = Get.find<InferenceService>();
      final ctx = inf.contextTokensTotal.value > 0
          ? inf.contextTokensTotal.value
          : s.contextSize.value;
      if (ctx > 0) limit = (ctx * 2).clamp(2000, 12000).toInt();
    }
    if (content.length <= limit) return content;
    return '${content.substring(0, limit)}\n\n[File truncated to fit the model\'s context window]';
  }

  void clearFile() {
    selectedFileName.value = null;
    selectedFileContent.value = null;
    selectedFilePath.value = null;
    selectedFileType.value = null;
    selectedFileSize.value = 0;
  }

  // ─── Send Message ───────────────────────────────

  Future<void> generateBatch() async {
    if (batchPrompts.isEmpty || isLoading.value || isStreaming.value) return;

    // Copy the list to avoid concurrent modification issues
    final promptsToRun = List<String>.from(batchPrompts);
    batchPrompts.clear();
    lastBatchImagesBase64.clear();

    final generatedImagesBase64 = <String>[];
    _batchCancelled = false;

    for (final prompt in promptsToRun) {
      if (_batchCancelled) break;
      textController.text = prompt;
      // sendMessage() returns once this prompt's generation has finished.
      await sendMessage();
      if (_batchCancelled) break; // User tapped stop

      // Capture generated image
      final lastMsg = messages.lastOrNull;
      if (lastMsg != null &&
          lastMsg.role == 'assistant' &&
          lastMsg.imageBase64 != null) {
        generatedImagesBase64.add(lastMsg.imageBase64!);
      }

      // Add a small delay between generations to let UI breathe
      await Future.delayed(const Duration(milliseconds: 1000));
    }

    if (generatedImagesBase64.isNotEmpty) {
      lastBatchImagesBase64.value = generatedImagesBase64;
    }
  }

  /// Callback token dari cloud model — menahan directive websearch agar
  /// tidak bocor ke UI; tampilkan searching indicator jika terdeteksi.
  void _handleCloudToken(String token, int generationId,
      void Function() trackThoughtTiming) {
    if (generationId != _generationSerial) return;
    queueStatus.value = null;
    if (_webSearchDirectiveSeen) return;
    if (_streamingConfirmed) {
      streamingResponse.value += token;
      trackThoughtTiming();
      _scrollToBottom();
      return;
    }
    _preBuf += token;
    final trimmed = _preBuf.trimLeft();
    final lower = trimmed.toLowerCase();
    // Directive [[websearch: ...]] — bisa muncul SETELAH artefak seperti
    // `</parameter></think>` atau di tengah buffer. Deteksi di mana saja.
    if (lower.contains('[[websearch:')) {
      _webSearchDirectiveSeen = true;
      isSearching.value = true;
      // Pertahankan bagian reasoning agar tampil sebelum indikator search.
      final thought = splitThoughtTags(_preBuf).thought.trim();
      streamingResponse.value =
          thought.isEmpty ? '' : '<think>$thought</think>';
      _preBuf = '';
      return;
    }
    // Awalan `[[` yang membutuhkan lebih banyak token untuk dipastikan.
    if (lower.startsWith('[[') && '[[websearch:'.startsWith(lower)) {
      return;
    }
    // Bukan directive → alirkan semua buffer + lanjutkan biasa.
    streamingResponse.value += _preBuf;
    _preBuf = '';
    _streamingConfirmed = true;
    trackThoughtTiming();
    _scrollToBottom();
  }

  /// Reset buffer pre-directive sebelum request cloud dimulai.
  void _resetCloudTokenBuffer() {
    _preBuf = '';
    _streamingConfirmed = false;
    _webSearchDirectiveSeen = false;
    _pendingWebSources = const <WebCitation>[];
    isSearching.value = false;
    searchStatus.value = '';
  }

  Future<void> downloadLastBatch() async {
    if (lastBatchImagesBase64.isEmpty) return;
    try {
      final hasAccess = await Gal.hasAccess();
      if (!hasAccess) {
        final granted = await Gal.requestAccess();
        if (!granted) {
          showToast(
              'Permission Denied', 'Cannot save images without gallery access.',
              tone: ToastTone.error);
          return;
        }
      }
      for (final base64 in lastBatchImagesBase64) {
        await Gal.putImageBytes(base64Decode(base64));
      }
      showToast(
          'Success', 'Saved ${lastBatchImagesBase64.length} images to gallery.',
          tone: ToastTone.success);
      lastBatchImagesBase64.clear();
    } catch (e) {
      showToast('Error', 'Failed to save images: $e', tone: ToastTone.error);
    }
  }

  Future<void> sendMessage() async {
    if (isLoading.value || isStreaming.value) return;
    _compactedThisTurn = false;

    final text = textController.text.trim();
    final hasAttachment =
        selectedImagePath.value != null || selectedFileName.value != null;
    if (text.isEmpty && !hasAttachment) return;
    if (inputBlocked) {
      if (contextExhausted.value) {
        await compactContext(reason: 'context ditandai penuh oleh gateway');
      } else {
        _startResetCountdown();
        showToast(
          'Chat diblokir',
          'Batas RPM untuk model ini tercapai. Chat bisa dilanjutkan '
              'setelah hitung mundur reset RPM selesai.',
          tone: ToastTone.warning,
        );
        return;
      }
    }
    // Guest yang memakai model lewat gateway wajib login dulu — jangan kirim
    // request yang hanya akan berujung 401/403.
    final settingsNow = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    final discordNow = Get.isRegistered<DiscordService>()
        ? Get.find<DiscordService>()
        : null;
    final guest = discordNow == null ||
        (!discordNow.isLoggedIn && discordNow.sessionToken.isEmpty);
    final viaGateway = settingsNow != null &&
        (settingsNow.inferenceMode.value == 'cloud' ||
            settingsNow.localAiViaGateway);
    final hasOwnKey = (settingsNow?.userApiKey.value ?? '').trim().isNotEmpty;
    if (guest && viaGateway && !hasOwnKey) {
      _showLoginRequiredNotice();
      return;
    }
    final fileName = selectedFileName.value;
    final fileContent = selectedFileContent.value;
    final filePath = selectedFilePath.value;
    final fileType = selectedFileType.value;
    final fileSize = selectedFileSize.value;
    final imagePath = selectedImagePath.value;
    final imageBase64 = selectedImageBase64.value;
    final visibleText =
        text.isEmpty ? _defaultAttachmentPrompt(fileType) : text;
    final effectiveText = (fileContent != null && fileContent.trim().isNotEmpty)
        ? '$visibleText\n\nAttached file: $fileName\n```text\n$fileContent\n```'
        : visibleText;

    // Context penuh tidak lagi memblokir chat: ringkas otomatis dengan penanda
    // `------------session complicat-------------`, lalu lanjutkan request.
    // Aturan sama seperti opencode: begitu percakapan mendekati batas, isi
    // lama diringkas dan context kembali kecil (reset ke ringkasan).
    final modelContext = _activeModelContextSize;
    if (modelContext > 0) {
      final estimated = _estimateConversationTokens(effectiveText);
      if (contextExhausted.value ||
          shouldCompactContext(estimated, modelContext)) {
        await compactContext(
          reason: contextExhausted.value
              ? 'context ditandai penuh oleh gateway'
              : 'perkiraan $estimated / $modelContext token',
        );
      }
    }

    // Create a session if none selected
    if (currentSessionId.value.isEmpty) {
      createNewChat();
    }

    // Mark busy before the first await (reading an attached image), so a
    // double tap can't pass the guard above twice and send duplicates.
    // Done after createNewChat(), which stops any in-flight generation.
    isLoading.value = true;

    // Encode image to base64 if it's not already pre-encoded, so the message
    // saved in history contains the image bytes and is 100% stable. Di web
    // `imagePath` berupa blob URL yang tidak bisa dibaca `dart:io`, jadi
    // memakai XFile (bekerja di semua platform).
    String? imgBase64 = imageBase64;
    if ((imgBase64 == null || imgBase64.isEmpty) && imagePath != null) {
      try {
        imgBase64 = base64Encode(await XFile(imagePath).readAsBytes());
      } catch (_) {}
    }

    // Add user message
    final userMsg = ChatMessage(
      id: _uuid.v4(),
      chatId: currentSessionId.value,
      role: 'user',
      content: effectiveText,
      imageBase64: imgBase64, // Always save the encoded base64 string
      imagePath: imagePath,
      fileName: fileName,
      fileContent: fileContent,
      filePath: filePath,
      fileType: fileType,
      fileSize: fileSize > 0 ? fileSize : null,
    );
    messages.add(userMsg);
    _hive.saveMessage(userMsg.id, userMsg.toMap());

    // Clear input preview UI state — but KEEP the physical file on disk
    // because the native inference engine needs to read it during generation.
    textController.clear();
    inputText.value = '';
    clearImage(deleteFile: false); // Reset visual fields, do NOT delete file!
    clearFile();
    _scrollToBottom(force: true);

    // Update session title (use first message as title)
    if (messages.where((m) => m.role == 'user').length == 1) {
      final title = visibleText.length > 40
          ? '${visibleText.substring(0, 40)}...'
          : visibleText;
      final session =
          sessions.firstWhere((s) => s.id == currentSessionId.value);
      final updated = session.copyWith(title: title, lastMessage: visibleText);
      _hive.saveSession(updated.id, updated.toMap());
      final idx = sessions.indexWhere((s) => s.id == updated.id);
      if (idx >= 0) sessions[idx] = updated;
    }

    // Permintaan dokumen PDF: pastikan model aktif bisa menulis teks.
    // Model text-to-image / audio / video tidak bisa menyusun isi dokumen,
    // jadi beri tahu user + tautan ke Model List (bukan mengirim prompt ke
    // model gambar yang akan menghasilkan gambar acak).
    final pdfRequested = PdfIntent.detect(visibleText);
    if (pdfRequested) {
      final profile = _activeModelCapability;
      if (profile != null && profile.isMediaOnly) {
        final modelLabel = profile.modelName.isEmpty
            ? 'Model ini'
            : '**${profile.modelName}**';
        final notice = ChatMessage(
          id: _uuid.v4(),
          chatId: currentSessionId.value,
          role: 'assistant',
          content:
              '$modelLabel ${profile.unsupportedDocumentReason}, jadi belum '
              'bisa menyusun isi dokumen PDF.\n\n'
              'Pilih model teks terlebih dahulu, lalu kirim ulang permintaanmu.\n\n'
              '[Buka Model List →]($modelListLink)',
        );
        messages.add(notice);
        _hive.saveMessage(notice.id, notice.toMap());
        isLoading.value = false;
        isStreaming.value = false;
        _scrollToBottom(force: true);
        showToast(
          'Model tidak mendukung PDF',
          'Model ini hanya menghasilkan media. Pilih model teks untuk membuat dokumen.',
          tone: ToastTone.warning,
        );
        return;
      }
    }

    // Indikator "Sedang membuat file…" selama jawaban PDF di-generate.
    if (pdfRequested) pdfGenPending.value = true;

    // Instruction khusus supaya model menulis isi dokumen, bukan menolak
    // karena merasa tidak bisa membuat berkas (aplikasi yang membuat PDF).
    final basePrompt = pdfRequested
        ? '${_effectiveSystemPrompt}\n\n${PdfIntent.systemInstruction}'
        : _effectiveSystemPrompt;
    // Web search otomatis: model yang memutuskan lewat directive — tidak
    // perlu tombol on/off dari user.
    // Ringkasan kompaksi ikut dikirim sebagai konteks supaya model tidak
    // "kehilangan" percakapan sebelumnya setelah context di-reset.
    final compactNote = _compactSummaryForPrompt();
    final basePromptWithMemory =
        compactNote.isEmpty ? basePrompt : '$basePrompt\n\n$compactNote';
    final codeFormatBlock = _webCodeFormatInstruction.isEmpty
        ? ''
        : '\n\n$_webCodeFormatInstruction';
    final systemPromptForSend =
        '$basePromptWithMemory\n\n$_webSearchInstruction$codeFormatBlock'
        '\n\nBefore answering, put your private reasoning inside a think block '
        '(the think tags the app shows as the live reasoning panel). Write '
        'that reasoning in English, even when the final answer is in '
        'Indonesian. Keep it short and practical.';
    // Editor web: proyek HTML/CSS/JS yang sedang dibuka ikut dikirim sebagai
    // konteks supaya model tidak perlu meminta kode yang sudah ada.
    final promptForCloud = _withCodeWorkspaceContext(systemPromptForSend);

    // Check token/credit depletion before generating
    if (kIsWeb) {
      final settings = Get.find<SettingsController>();
      if (settings.tokenRemaining <= 0) {
        final ds = Get.isRegistered<DiscordService>()
            ? Get.find<DiscordService>()
            : null;
        final credit = ds?.sessionAccount.value?.creditBalance ?? 0;
        if (credit <= 0) {
          isLoading.value = false;
          isStreaming.value = false;
          final botMsg = ChatMessage(
            id: _uuid.v4(),
            chatId: currentSessionId.value,
            role: 'assistant',
            content:
                'Your tokens and credits are exhausted. Please refill your balance or upgrade your tier to continue using the AI services.',
          );
          messages.add(botMsg);
          _hive.saveMessage(botMsg.id, botMsg.toMap());
          _scrollToBottom(force: true);
          return;
        }
      }
    }

    // Start generating
    final generationId = ++_generationSerial;
    final generationStartedAt = DateTime.now();
    isLoading.value = true;
    isStreaming.value = true;
    streamingAttachmentType.value = (imagePath != null ||
            (imgBase64 != null && imgBase64.isNotEmpty) ||
            fileType == 'audio')
        ? fileType
        : null;
    streamingResponse.value = '';
    queueStatus.value = null;
    _followStreaming = true;
    _scrollToBottom(force: true);

    try {
      DateTime? thoughtStartedAt;
      int? thoughtDurationSeconds;

      void trackThoughtTiming() {
        final parts = splitThoughtTags(streamingResponse.value);
        if (parts.hasThought && parts.isThinking && thoughtStartedAt == null) {
          thoughtStartedAt = DateTime.now();
        }
        if (parts.hasThought &&
            !parts.isThinking &&
            thoughtStartedAt != null &&
            thoughtDurationSeconds == null) {
          thoughtDurationSeconds =
              DateTime.now().difference(thoughtStartedAt!).inSeconds;
        }
      }

      final inferenceMode = _hive.getSetting(
            AppConstants.keyInferenceMode,
            defaultValue: 'local',
          ) ??
          'local';

      String rawResponse;

      // Build conversation history. `textHistory` dipakai mesin inference
      // lokal; `cloudHistory` membawa gambar per pesan supaya model vision
      // tetap bisa menjawab pertanyaan lanjutan tentang foto lama.
      final history = messages
          .where((m) => m.role == 'user' || m.role == 'assistant')
          .map((m) => {
                'role': m.role,
                'content': m.role == 'assistant'
                    ? splitThoughtTags(m.content).answer
                    : m.content,
              })
          .toList();

      final cloudHistory = messages
          .where((m) => m.role == 'user' || m.role == 'assistant')
          .map<Map<String, dynamic>>((m) {
        final text = m.role == 'assistant'
            ? splitThoughtTags(m.content).answer
            : m.content;
        final image = m.imageBase64;
        if (m.role == 'user' && image != null && image.isNotEmpty) {
          return {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': text},
              {
                'type': 'image_url',
                'image_url': {'url': imageDataUrl(image)},
              },
            ],
          };
        }
        return {'role': m.role, 'content': text};
      }).toList();

      if (inferenceMode == 'local') {
        final localImage = Get.find<LocalImageService>();

        if (localImage.isModelLoaded.value) {
          // Local image generation
          final settings = Get.find<SettingsController>();
          final imageNotifications =
              Get.find<ImageGenerationNotificationService>();
          final steps = _hive.getSetting<int>(AppConstants.keyImageSteps,
                  defaultValue: AppConstants.defaultImageSteps) ??
              AppConstants.defaultImageSteps;
          final sizeSetting = settings.imageGenSize.value;
          final sizeLabel =
              sizeSetting == 0 ? 'Auto size' : '${sizeSetting}x$sizeSetting';
          final backendLabel = localImage.currentBackend.value == Backend.cpu
              ? 'CPU'
              : localImage.currentBackend.value.displayName
                  .split(' ')
                  .first
                  .toUpperCase();
          imageGenStep.value = 0;
          imageGenTotal.value = steps;
          imageGenEstimatedSecs.value = 0;
          imageGenStartTime.value = DateTime.now();
          imageGenDecoding.value = false;
          imageGenIndeterminate.value = false;
      videoGenPending.value = false;
      pdfGenPending.value = false;
          videoGenPending.value = false;
          pdfGenPending.value = false;
          await imageNotifications.start(
            modelName: localImage.loadedModelName.value,
            backend: backendLabel,
            steps: steps,
            sizeLabel: sizeLabel,
          );
          print('[ChatController] Starting image generation for: $text');
          final pngBytes = await localImage.generateImage(
            prompt: text,
            onProgress: (step, total) {
              if (generationId != _generationSerial) return;
              print(
                  '[ChatController] Progress callback: step=$step, total=$total');
              imageGenStep.value = step;
              imageGenTotal.value = total;
              if (step >= total && total > 0) {
                imageGenDecoding.value = true;
                print(
                    '[ChatController] Sampling complete, VAE decode in progress');
                imageNotifications.decoding();
              }
              if (step > 0 && total > 0 && step < total) {
                final start = imageGenStartTime.value;
                if (start != null) {
                  final elapsed =
                      DateTime.now().difference(start).inMilliseconds;
                  final avgMsPerStep = elapsed / step;
                  final remainingSteps = total - step;
                  imageGenEstimatedSecs.value =
                      (avgMsPerStep * remainingSteps / 1000).ceil();
                }
              }
              imageNotifications.update(
                step: step,
                total: total,
                etaSeconds: imageGenEstimatedSecs.value,
                elapsedSeconds: imageGenStartTime.value == null
                    ? 0
                    : DateTime.now()
                        .difference(imageGenStartTime.value!)
                        .inSeconds,
              );
              _scrollToBottom();
            },
          );
          // Calculate total generation time
          final genDurationMs = imageGenStartTime.value != null
              ? DateTime.now()
                  .difference(imageGenStartTime.value!)
                  .inMilliseconds
              : null;
          print(
              '[ChatController] generateImage returned, bytes=${pngBytes?.length}, duration=${genDurationMs}ms');

          // A stopped job must not post a completed/failed notification.
          if (generationId != _generationSerial) return;
          if (pngBytes != null) {
            await imageNotifications.complete(durationMs: genDurationMs ?? 0);
            rawResponse = '[IMAGE_BASE64]${base64Encode(pngBytes)}';
          } else {
            await imageNotifications.failed();
            final reason = localImage.lastFailureReason;
            rawResponse = reason != null
                ? '⏳ $reason'
                : '❌ Local image generation failed.';
          }
        } else {
          final inference = Get.find<InferenceService>();

          // LiteRT models can consume image/audio attachments. GGUF currently
          // returns a clear unsupported message from the inference layer.

          rawResponse = await inference.generate(
            prompt: effectiveText,
            systemPrompt: systemPromptForSend,
            conversationHistory: history,
            source: 'chat',
            imagePath: imagePath,
            audioPath: fileType == 'audio' ? filePath : null,
            stopSequences:
                Get.find<SettingsController>().stopSequences.toList(),
            onToken: (token) {
              // Ignore tokens from a generation the user already stopped.
              if (generationId != _generationSerial) return;
              streamingResponse.value += token;
              trackThoughtTiming();
              _scrollToBottom();
            },
          );
        }
      } else {
        final cloud = Get.find<CloudService>();
        // Model yang bisa membuat gambar/video (mis. gemini-2.5-flash-image,
        // recraft, hydrogen): tampilkan indikator khusus HANYA saat user
        // memang meminta gambar/video, bukan seketika untuk semua pesan
        // (mis. "say hello" tidak memicu generate image).
        final capability = _activeModelCapability;
        final imageCapable = capability?.canGenerateImage ?? false;
        final textCapable = capability?.canWriteText ?? true;
        final videoCapable = capability?.canGenerateVideo ?? false;
        final wantsImg = wantsImage(effectiveText);
        final wantsVid = wantsVideo(effectiveText);
        if (wantsImg && imageCapable) {
          imageGenStartTime.value = DateTime.now();
          imageGenTotal.value = 1;
          imageGenStep.value = 0;
          imageGenDecoding.value = false;
          imageGenIndeterminate.value = true;
        }
        if (wantsVid && videoCapable) {
          videoGenPending.value = true;
        }
        final apiMessages = <Map<String, dynamic>>[
          {'role': 'system', 'content': promptForCloud},
          ...cloudHistory,
        ];
        _resetCloudTokenBuffer();
        rawResponse = await cloud.sendMessage(
          messages: apiMessages,
          imageBase64: imgBase64, // already encoded before clearImage()
          imageCapable: imageCapable,
          textCapable: textCapable,
          wantsImage: wantsImg,
          responseMode: responseVariant.value,
          onQueue: (status) {
            if (generationId != _generationSerial) return;
            // `position: 0` = request sudah mulai diproses → sembunyikan
            // indikator antrean, bukan menampilkan "Antrean ke-0".
            queueStatus.value =
                (status.isWaiting || status.retrying) ? status : null;
          },
          onToken: (token) {
            if (generationId != _generationSerial) return;
            // Token pertama berarti request sudah keluar dari antrean.
            queueStatus.value = null;
            _handleCloudToken(token, generationId, trackThoughtTiming);
          },
        );
        // Gemini native grounding mengirim sumber lewat SSE — simpan supaya
        // citation chips tetap tampil walau model tidak pakai directive.
        if (cloud.lastCitations.isNotEmpty) {
          _pendingWebSources = List<WebCitation>.from(cloud.lastCitations);
        }
        //
        // Web search: kalau model menjawab dengan baris khusus
        // `[[websearch: kueri]]`, aplikasi mencari sumber di web lalu
        // memanggil model lagi dengan sumber tersebut.
        // Directive bisa disisipkan model di mana saja (sering diawali sisa
        // tag `</parameter></think>`). Selalu buang dari jawaban akhir,
        // termasuk saat pencarian gagal / hasil kosong.
        final queries = extractWebSearchQueries(rawResponse);
        rawResponse = stripWebSearchDirectives(rawResponse);
        if (queries.isNotEmpty) {
          isSearching.value = true;
          try {
            final web = Get.isRegistered<WebSearchService>()
                ? Get.find<WebSearchService>()
                : null;
            final results = <WebSearchResult>[];
            final seenUrls = <String>{};
            var executedQuery = queries.first;
            // Beberapa directive bisa muncul di jawaban yang sama atau di
            // permintaan lanjutan — semua dicari, hasilnya digabungkan.
            for (var i = 0; i < queries.length && i < 3; i++) {
              final q = queries[i];
              searchStatus.value = i == 0
                  ? 'Mencari di web: "$q"...'
                  : 'Mencari lanjutan: "$q"...';
              final found = web == null
                  ? const UniversalWebSearchResult(
                      results: [], executedQuery: '', empty: true)
                  : await web.searchUniversal(q, maxResults: 10);
              if (i == 0) executedQuery = found.executedQuery;
              for (final r in found.results) {
                if (seenUrls.add(r.url)) results.add(r);
              }
            }
            searchStatus.value = results.isEmpty
                ? 'Tidak ada sumber — menyusun jawaban...'
                : 'Membaca ${results.length} sumber...';
            if (web != null) {
              _pendingWebSources = results
                  .map((r) => WebCitation(
                        title: r.title,
                        url: r.url,
                        snippet: r.snippet,
                      ))
                  .toList(growable: false);
              final context = results.isEmpty
                  ? 'Data web real-time tidak ditemukan untuk '
                      '"${queries.join(', ')}". '
                      'Jawab memakai pengetahuanmu dan sebutkan singkat bahwa '
                      'data real-time belum tersedia. Berikan jawaban '
                      'substansial, bukan daftar tautan.'
                  : web.formatContext(executedQuery, results);
              streamingResponse.value = '';
              isStreaming.value = true;
              try {
                rawResponse = await cloud.sendMessage(
                    messages: [
                      {
                        'role': 'system',
                        'content': '$promptForCloud\n\n$context',
                      },
                      ...cloudHistory,
                      {'role': 'user', 'content': effectiveText},
                    ],
                    imageCapable: imageCapable,
                    textCapable: textCapable,
                    wantsImage: wantsImg,
                    responseMode: responseVariant.value,
                    onQueue: (status) {
                      if (generationId != _generationSerial) return;
                      queueStatus.value =
                  (status.isWaiting || status.retrying) ? status : null;
                    },
                    onToken: (token) {
                      if (generationId != _generationSerial) return;
                      queueStatus.value = null;
                      streamingResponse.value += token;
                      trackThoughtTiming();
                      _scrollToBottom();
                    },
                  );
              } catch (_) {
                // Request kedua bisa gagal (rate limit / stream putus) —
                // jawaban pertama yang sudah bersih tetap dipakai.
              }
              if (cloud.lastCitations.isNotEmpty) {
                _pendingWebSources = List<WebCitation>.from(cloud.lastCitations);
              }
              if (isLinkOnlyAnswer(rawResponse) && results.isNotEmpty) {
                final summary = _pendingWebSources.take(5).map((c) {
                  final body = c.snippet.trim().isEmpty
                      ? c.url : c.snippet.trim();
                  return '• ${c.title}: $body';
                }).join('\n');
                rawResponse = 'Berikut ringkasan dari sumber web untuk '
                    '"${queries.join(', ')}":\n\n$summary';
              }
              searchStatus.value = 'Menyusun jawaban dengan sitasi...';
            }
          } finally {
            isSearching.value = false;
            searchStatus.value = '';
          }
        } else if (rawResponse.trim().isEmpty) {
          rawResponse = 'Saya tidak menemukan sumber web yang bisa diandalkan '
              'untuk pertanyaan ini. Coba kata kunci lain.';
        }
      }

      if (thoughtStartedAt != null && thoughtDurationSeconds == null) {
        thoughtDurationSeconds =
            DateTime.now().difference(thoughtStartedAt!).inSeconds;
      }

      // Usage & RPM langsung segar setelah chat (tidak tunggu timer).
      if (Get.isRegistered<DashboardConfigService>()) {
        final cfg = Get.find<DashboardConfigService>();
        unawaited(cfg.refreshCacheStats());
        unawaited(cfg.refreshRequestQuota());
      }

      if (generationId != _generationSerial) return;

      // Simpan potongan jawaban yang sempat mengalir. Kalau provider
      // memutus/keblok di tengah jawaban, potongan ini TETAP dikirim ke chat
      // (tidak dihapus) dan error-nya hanya muncul sebagai notifikasi.
      final partialStreamText = streamingResponse.value.trim();

      // Stop streaming UI
      final tps = inferenceMode == 'local'
          ? Get.find<InferenceService>().tokensPerSecond.value
          : null;
      isStreaming.value = false;
      streamingAttachmentType.value = null;
      streamingResponse.value = '';
      queueStatus.value = null;
      imageGenStep.value = 0;
      imageGenTotal.value = 0;
      imageGenDecoding.value = false;
      imageGenIndeterminate.value = false;
      videoGenPending.value = false;
      pdfGenPending.value = false;

      String? outImageBase64;
      if (rawResponse.startsWith('[IMAGE_BASE64]')) {
        outImageBase64 = rawResponse.substring('[IMAGE_BASE64]'.length);
        rawResponse = 'Ini gambar yang kamu minta:';
      }

      String? outVideoUrl;
      if (rawResponse.startsWith('[VIDEO]')) {
        outVideoUrl = rawResponse.substring('[VIDEO]'.length).trim();
        rawResponse = 'Ini video yang kamu minta:';
      }

      // Calculate total generation time for image gen
      final genDurationMs = imageGenStartTime.value != null
          ? DateTime.now().difference(imageGenStartTime.value!).inMilliseconds
          : null;

      // Stream yang putus di tengah jawaban: CloudService mengembalikan teks
      // parsial + menyimpan alasannya di `lastStreamError`. Tampilkan teks
      // di chat (tidak dihapus) dan beri notifikasi error terpisah.
      final streamErr = (inferenceMode == 'cloud' &&
              Get.isRegistered<CloudService>())
          ? Get.find<CloudService>().lastStreamError
          : null;
      if (streamErr != null && streamErr.trim().isNotEmpty) {
        showToast('Jawaban belum selesai', streamErr, tone: ToastTone.warning);
        if (Get.isRegistered<AppLogService>()) {
          Get.find<AppLogService>().warning('Stream partial: $streamErr');
        }
      }

      // If the response is an AI error (connectivity / API failure), show it
      // as a popup toast instead of adding it to the chat.
      // Exception: token/credit depletion messages stay in chat so the user
      // sees them in context.
      if (rawResponse.startsWith('ERROR:')) {
        final lower = rawResponse.toLowerCase();
        final discord = Get.isRegistered<DiscordService>()
            ? Get.find<DiscordService>()
            : null;
        final notLoggedIn = discord == null ||
            (!discord.isLoggedIn && discord.sessionToken.isEmpty);
        final needsLogin = notLoggedIn &&
            (lower.contains('invalid api key') ||
                lower.contains('session tidak valid') ||
                lower.contains('invalid or expired session') ||
                lower.contains('login required') ||
                lower.contains('pending deletion') ||
                lower.contains('unauthorized') ||
                lower.contains('returned 401') ||
                lower.contains('returned 403'));
        // User yang belum login tidak perlu melihat pesan error teknis —
        // beri notifikasi bahwa ia harus login dulu.
        if (needsLogin) {
          isLoading.value = false;
          isStreaming.value = false;
          imageGenStartTime.value = null;
          _showLoginRequiredNotice();
          _scrollToBottom(force: true);
          return;
        }
        // Model khusus tier (403 requires tier): ajak user upgrade ke Pro/VIP.
        if (lower.contains('requires tier')) {
          isLoading.value = false;
          isStreaming.value = false;
          imageGenStartTime.value = null;
          _showUpgradePlansToast(rawResponse);
          _scrollToBottom(force: true);
          return;
        }
        // Gateway melaporkan context penuh → kompaksi otomatis lalu kirim
        // ulang sekali. Penanda `session complicat` tampil di chat.
        final isContextError = lower.contains('context model ini') ||
            lower.contains('pesan terlalu panjang') ||
            lower.contains('context penuh');
        if (isContextError) {
          isLoading.value = false;
          isStreaming.value = false;
          imageGenStartTime.value = null;
          if (!_compactedThisTurn) {
            _compactedThisTurn = true;
            await compactContext(reason: 'gateway melaporkan context penuh');
            textController.text = text;
            inputText.value = text;
            unawaited(sendMessage());
          } else {
            showToast(
              'Context masih penuh',
              'Percakapan sudah diringkas dua kali. Mulai chat baru untuk '
                  'melanjutkan.',
              tone: ToastTone.warning,
            );
            _scrollToBottom(force: true);
          }
          return;
        }
        // Batas RPM dari gateway untuk model ini (kalau server mengirim 429).
        if (lower.contains('rpm') || lower.contains('request/hari')) {
          dailyLimitReached.value = true;
          // Ambil `resetAt` terbaru dari gateway.
          if (Get.isRegistered<DashboardConfigService>()) {
            unawaited(Get.find<DashboardConfigService>().refreshRequestQuota());
          }
          _startResetCountdown();
          isLoading.value = false;
          imageGenStartTime.value = null;
          showToast(
            'Batas RPM',
            'Batas RPM untuk model ini tercapai. Chat bisa dilanjutkan '
                'setelah hitung mundur reset RPM selesai.',
            tone: ToastTone.warning,
          );
          _scrollToBottom(force: true);
          return;
        }
        final isDepletionError = lower.contains('exhausted') ||
            lower.contains('no credits') ||
            lower.contains('insufficient') ||
            lower.contains('token') ||
            lower.contains('kredit') ||
            lower.contains('habis');
        if (!isDepletionError) {
          // Connection / API error. Jawaban yang sempat mengalir TIDAK
          // dibuang: simpan potongannya ke chat, lalu tetap munculkan
          // notifikasi error-nya.
          final errText = rawResponse.replaceFirst('ERROR:', '').trim();
          isLoading.value = false;
          imageGenStartTime.value = null;
          if (partialStreamText.isNotEmpty) {
            _saveAssistantMessage(
              content: cleanAssistantText(partialStreamText),
              usedModel: chatModelDisplayName,
            );
          }
          showToast('AI Error', errText, tone: ToastTone.error);
          _scrollToBottom(force: true);
          return;
        }
      }

      // Display response directly (no command processing)
      // Permintaan PDF: aplikasi yang membuat berkas dari jawaban model.
      // Kalau model menolak ("tidak bisa membuat file"), isinya tetap
      // dijadikan PDF + catatan agar user tidak buntu.
      var finalResponse = rawResponse;
      String? pdfFileName;
      String? pdfSource;
      if (pdfRequested &&
          !rawResponse.startsWith('[IMAGE_BASE64]') &&
          !rawResponse.startsWith('[VIDEO]') &&
          !rawResponse.startsWith('ERROR:') &&
          rawResponse.trim().isNotEmpty) {
        // Bersih dari <think>/artefak + H1 dokumen = judul permintaan user;
        // nama berkas juga diambil dari permintaan user.
        pdfSource = preparePdfSource(rawResponse, visibleText);
        pdfFileName = pdfFilenameForRequest(visibleText);
        if (PdfIntent.looksLikeRefusal(pdfSource)) {
          finalResponse =
              'Dokumen belum tersusun dengan baik, jadi PDF dibuat dari '
              'balasannya. Untuk hasil terbaik, pilih model teks lain: '
              '[Buka Model List]($modelListLink).';
        } else {
          finalResponse = _pdfChatNotice(pdfFileName, pdfSource);
        }
      }

      // Permintaan gambar ke model yang TIDAK bisa generate gambar:
      // tampilkan catatan + arahan ke Model List (mirip alur PDF).
      // Kalau modelnya menulis SVG, SVG dirender jadi ilustrasi di chat.
      if (!pdfRequested &&
          wantsImage(effectiveText) &&
          !(_activeModelCapability?.canGenerateImage ?? false) &&
          !rawResponse.startsWith('[IMAGE_BASE64]') &&
          !rawResponse.startsWith('[VIDEO]') &&
          !rawResponse.startsWith('ERROR:') &&
          rawResponse.trim().isNotEmpty) {
        if (extractSvg(rawResponse) != null) {
          finalResponse =
              '$finalResponse\n\n---\n🖼️ Model ini tidak bisa generate gambar AI, '
              'ilustrasi di atas dirender dari SVG yang ditulis model. Untuk '
              'gambar AI, pilih model gambar di Model List: '
              '[Buka Model List]($modelListLink)';
        } else {
          finalResponse =
              '$finalResponse\n\n---\nℹ️ Model ini tidak bisa generate gambar '
              '(raster/PNG/JPG) — tidak ada model gambar yang dimuat. '
              'Untuk gambar AI, pilih model yang mendukung di Model List: '
              '[Buka Model List]($modelListLink)';
        }
      }

      // Pastikan tidak ada tag internal yang ikut tersimpan / tampil.
      finalResponse = cleanAssistantText(finalResponse);
      // Simpan kode dari jawaban lengkap ke proyek percakapan ini. Tanpa ini,
      // jawaban perbaikan berikutnya hanya punya potongan kecil sebagai basis
      // dan menimpa kode asli di editor.
      if (kIsWeb && Get.isRegistered<CodeWorkspaceController>()) {
        final coded = AiCodeParser.parse(finalResponse);
        if (coded.hasAny && !coded.incomplete) {
          Get.find<CodeWorkspaceController>().recordFromAi(coded);
        }
      }
      final unified = UnifiedAiMessage(
        textContent: finalResponse,
        citations: _pendingWebSources,
        activeEngine: Get.isRegistered<CloudService>()
            ? Get.find<CloudService>().lastEngine
            : '',
      );
      final aiMsg = ChatMessage(
        id: _uuid.v4(),
        chatId: currentSessionId.value,
        role: 'assistant',
        content: unified.textContent,
        webSources:
            unified.hasCitations ? unified.citations : null,
        fileName: pdfFileName,
        fileType: pdfFileName == null ? null : 'pdf',
        imageBase64: outImageBase64,
        videoBase64: outVideoUrl,
        pdfSource: pdfSource,
        tokensPerSec: tps,
        thoughtDurationSeconds: thoughtDurationSeconds,
        imageGenDurationMs: genDurationMs,
        responseDurationMs:
            DateTime.now().difference(generationStartedAt).inMilliseconds,
        usedModel: chatModelDisplayName,
      );
      messages.add(aiMsg);
      _hive.saveMessage(aiMsg.id, aiMsg.toMap());
      if (pdfFileName != null && kIsWeb) {
        // Web: berkas langsung terunduh agar user tidak perlu tap lagi.
        // Perangkat lain: tombol "Unduh" di kartu PDF membuka share sheet.
        unawaited(_autoDeliverPdf(pdfSource!, pdfFileName));
      }
      imageGenStartTime.value = null;

      // Token quota + request log for the local AI server.
      // Tokens are only deducted when running on the local AI server; when a
      // cloud provider (user-owned API key) is used, no shared token balance
      // is consumed.
      // If the response is an error, do NOT deduct tokens or credits.
      final isErrorResponse = rawResponse.startsWith('ERROR:');
      try {
        final settings = Get.find<SettingsController>();
        final approxTokens = (effectiveText.length + rawResponse.length) ~/ 4;
        final usesLocalAi = settings.inferenceMode.value == 'local' ||
            (settings.inferenceMode.value == 'cloud' &&
                settings.cloudProvider.value == 'local');
        // Lewat gateway, token sudah dipotong server (itu acuan resmi),
        // jadi jangan dipotong dua kali di perangkat.
        // Jika error, jangan kurangi token sama sekali.
        if (!isErrorResponse && usesLocalAi && !settings.localAiViaGateway) {
          await settings.consumeTokens(approxTokens);
        }
        // Pemakaian yang dilaporkan gateway (token/kredit) langsung
        // ditampilkan di UI supaya angka saldo turun seketika.
        // Jika response error, jangan kurangi kredit/token.
        if (!isErrorResponse && settings.localAiViaGateway) {
          final cloud = Get.find<CloudService>();
          settings.applyGatewayUsage(
            tokens: cloud.lastGatewayTokens ?? 0,
            credits: cloud.lastGatewayCredits ?? 0,
          );
        }
        if (Get.isRegistered<AppLogService>()) {
          final cloud = Get.find<CloudService>();
          final usage = cloud.lastGatewayUsageLabel;
          Get.find<AppLogService>().info(
            'AI request: ${settings.inferenceMode.value} · '
            '${settings.selectedCloudModelName} · ~$approxTokens tokens'
            '${usage.isEmpty ? '' : ' · server: $usage'}',
          );
        }
      } catch (_) {}

      // Update session
      final session =
          sessions.firstWhereOrNull((s) => s.id == currentSessionId.value);
      if (session != null) {
        final updated = session.copyWith(lastMessage: aiMsg.content);
        _hive.saveSession(updated.id, updated.toMap());
        final idx = sessions.indexWhere((s) => s.id == updated.id);
        if (idx >= 0) sessions[idx] = updated;
      }
    } catch (e) {
      if (generationId != _generationSerial) return;
      // Jawaban yang sempat mengalir tidak boleh hilang karena exception
      // (mis. koneksi putus di tengah jawaban). Simpan potongannya dulu.
      final partialOnError = streamingResponse.value.trim();
      isStreaming.value = false;
      streamingAttachmentType.value = null;
      streamingResponse.value = '';
      queueStatus.value = null;
      imageGenStep.value = 0;
      imageGenTotal.value = 0;
      imageGenDecoding.value = false;
      imageGenIndeterminate.value = false;
      videoGenPending.value = false;
      pdfGenPending.value = false;
      if (imageGenStartTime.value != null) {
        await Get.find<ImageGenerationNotificationService>().failed();
      }
      imageGenStartTime.value = null;
      Get.find<AppLogService>().error('Chat response failed', details: e);
      if (partialOnError.isNotEmpty) {
        // Ada jawaban parsial → kirim ke chat apa adanya, lalu notifikasi error.
        _saveAssistantMessage(
          content: cleanAssistantText(partialOnError),
          usedModel: chatModelDisplayName,
        );
        showToast(
          'Jawaban belum selesai',
          'Koneksi terputus sebelum jawaban selesai: $e',
          tone: ToastTone.warning,
        );
      } else {
        final errorMsg = ChatMessage(
          id: _uuid.v4(),
          chatId: currentSessionId.value,
          role: 'assistant',
          content: '❌ Error: $e',
        );
        messages.add(errorMsg);
        _hive.saveMessage(errorMsg.id, errorMsg.toMap());
      }
      _scrollToBottom(force: true);
    }

    if (generationId == _generationSerial) {
      isLoading.value = false;
      _scrollToBottom();
    }
  }

  void stopGenerating() {
    if (!isLoading.value && !isStreaming.value) return;
    final partialResponse = streamingResponse.value.trim();
    if (partialResponse.isNotEmpty) {
      final tps = Get.find<InferenceService>().tokensPerSecond.value;
      _saveAssistantMessage(
        content: partialResponse,
        tokensPerSec: tps > 0 ? tps : null,
        usedModel: chatModelDisplayName,
      );
    }
    _generationSerial++;
    isLoading.value = false;
    isStreaming.value = false;
    streamingAttachmentType.value = null;
    streamingResponse.value = '';
    queueStatus.value = null;
    Get.find<ImageGenerationNotificationService>().cancel();
    imageGenStep.value = 0;
    imageGenTotal.value = 0;
    imageGenEstimatedSecs.value = 0;
    imageGenStartTime.value = null;
    imageGenDecoding.value = false;
    imageGenIndeterminate.value = false;
    _batchCancelled = true;
    unawaited(Get.find<InferenceService>().stopGeneration());
    Get.find<LocalImageService>().cancelGeneration();
    Get.find<CloudService>().cancel();
  }

  /// User belum login: ganti pesan error teknis dengan notifikasi login.
  void _showLoginRequiredNotice() {
    if (Get.context == null) return;
    final discord = Get.isRegistered<DiscordService>()
        ? Get.find<DiscordService>()
        : null;
    if (Get.isSnackbarOpen) Get.closeCurrentSnackbar();
    Get.snackbar(
      'Login diperlukan',
      'Ketuk Login untuk masuk dulu sebelum memakai AI.',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 8),
      backgroundColor: const Color(0xFF0A1220),
      colorText: const Color(0xFFD9F4FF),
      borderRadius: 14,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      icon: const Icon(Icons.lock_outline_rounded,
          color: Color(0xFF00E5FF), size: 24),
      shouldIconPulse: false,
      mainButton: TextButton(
        onPressed: () {
          Get.closeCurrentSnackbar();
          discord?.beginLogin();
        },
        child: const Text('Login',
            style: TextStyle(
                color: Color(0xFFFF41C8),
                fontWeight: FontWeight.w700,
                fontSize: 15)),
      ),
      titleText: const Text('Login diperlukan',
          style: TextStyle(
              color: Color(0xFF00E5FF),
              fontSize: 14,
              fontWeight: FontWeight.w700)),
      messageText: const Text(
        'Masuk dulu untuk memakai AI. Ketuk Login untuk melanjutkan.',
        style: TextStyle(color: Color(0xFF7FA6BB), fontSize: 13, height: 1.4),
      ),
    );
  }

  /// Model khusus tier (mis. PRO/VIP): toast + CTA "Upgrade →" ke halaman
  /// Subscribe/Paket. Dipicu saat gateway menolak 403 "requires tier".
  void _showUpgradePlansToast(String rawError) {
    if (Get.context == null) return;
    final tierMatch =
        RegExp(r'requires tier:\s*([a-zA-Z, ]+)', caseSensitive: false)
            .firstMatch(rawError);
    final required = tierMatch
        ?.group(1)
        ?.split(',')
        .map((t) => t.trim().toUpperCase())
        .where((t) => t.isNotEmpty)
        .join(' / ');
    final modelMatch =
        RegExp(r'Model\s+"([^"]+)"', caseSensitive: false).firstMatch(rawError);
    final modelName = modelMatch?.group(1) ?? 'Model ini';
    final tierLabel =
        (required == null || required.isEmpty) ? 'PRO / VIP' : required;

    if (Get.isSnackbarOpen) Get.closeCurrentSnackbar();
    Get.snackbar(
      '🔒 Model khusus $tierLabel',
      'Model "$modelName" hanya tersedia untuk member $tierLabel. '
          'Upgrade sekarang untuk membuka model ini & model premium lainnya.',
      snackPosition: SnackPosition.BOTTOM,
      duration: const Duration(seconds: 8),
      backgroundColor: const Color(0xFF1C1C1E),
      colorText: Colors.white,
      borderRadius: 18,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      icon: const Icon(Icons.workspace_premium_rounded,
          color: Color(0xFFFFD60A), size: 26),
      shouldIconPulse: false,
      mainButton: TextButton(
        onPressed: () {
          Get.closeCurrentSnackbar();
          // Buka halaman Subscribe/Paket (PlansView).
          Get.toNamed(AppRoutes.plans);
        },
        child: const Text('Upgrade →',
            style: TextStyle(
              color: Color(0xFFFFD60A),
              fontWeight: FontWeight.w700,
              fontSize: 15,
            )),
      ),
      titleText: Text('🔒 Model khusus $tierLabel',
          style: const TextStyle(
            color: Color(0xFFFFD60A),
            fontSize: 14,
            fontWeight: FontWeight.w700,
          )),
      messageText: Text(
        'Model "$modelName" hanya tersedia untuk member $tierLabel. '
        'Upgrade untuk membuka model ini & model premium lainnya.',
        style: const TextStyle(
          color: Color(0xFFC7C7CC),
          fontSize: 13,
          height: 1.4,
        ),
      ),
    );
  }

  /// Unduh PDF otomatis (web) tanpa mengganggu alur chat.
  Future<void> _autoDeliverPdf(String answer, String filename) async {
    try {
      await downloadAssistantAsPdf(answer, filename: filename);
    } catch (_) {}
  }

  /// Balasan singkat untuk permintaan PDF: ringkas, tanpa menumpuk seluruh
  /// isi dokumen di chat (isi lengkap hanya masuk ke berkas PDF).
  String _pdfChatNotice(String filename, String answer) {
    final headings = RegExp(r'^#{1,3}\s+(.+)$', multiLine: true)
        .allMatches(answer)
        .map((m) => m.group(1)!.trim())
        .where((h) => h.isNotEmpty)
        .take(6)
        .toList();
    final isi = headings.isEmpty
        ? 'Dokumen disusun dari jawaban AI.'
        : headings.map((h) => '• $h').join('\n');
    return '📄 **$filename** sudah dibuat.\n\n'
        '**Isi dokumen**\n'
        '$isi\n\n'
        'Ketuk **Unduh PDF** di bawah untuk menyimpan berkasnya.';
  }

  void _saveAssistantMessage({
    required String content,
    String? imageBase64,
    String? videoBase64,
    double? tokensPerSec,
    int? thoughtDurationSeconds,
    String? usedModel,
  }) {
    final aiMsg = ChatMessage(
      id: _uuid.v4(),
      chatId: currentSessionId.value,
      role: 'assistant',
      content: content,
      imageBase64: imageBase64,
      videoBase64: videoBase64,
      tokensPerSec: tokensPerSec,
      thoughtDurationSeconds: thoughtDurationSeconds,
      usedModel: usedModel,
    );
    messages.add(aiMsg);
    _hive.saveMessage(aiMsg.id, aiMsg.toMap());

    final session =
        sessions.firstWhereOrNull((s) => s.id == currentSessionId.value);
    if (session != null) {
      final updated = session.copyWith(lastMessage: aiMsg.content);
      _hive.saveSession(updated.id, updated.toMap());
      final idx = sessions.indexWhere((s) => s.id == updated.id);
      if (idx >= 0) sessions[idx] = updated;
    }
  }

  void _handleUserScroll() {
    if (!scrollController.hasClients) return;
    final position = scrollController.position;
    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    if (!isStreaming.value) {
      _followStreaming = distanceFromBottom <= 180;
    } else if (distanceFromBottom <= 48) {
      _followStreaming = true;
    }
  }

  void pauseStreamingFollow() {
    if (isStreaming.value) {
      _followStreaming = false;
    }
  }

  void resumeStreamingFollowIfNearBottom() {
    if (!scrollController.hasClients) return;
    final position = scrollController.position;
    final distanceFromBottom = position.maxScrollExtent - position.pixels;
    if (distanceFromBottom <= 48) {
      _followStreaming = true;
    }
  }

  void _scrollToBottom({bool force = false}) {
    if (!force && isStreaming.value && !_followStreaming) return;
    if (_scrollTimer?.isActive == true) return;

    _scrollTimer = Timer(const Duration(milliseconds: 80), () {
      if (!scrollController.hasClients) return;
      if (!force && isStreaming.value && !_followStreaming) return;
      final target = scrollController.position.maxScrollExtent;
      if ((target - scrollController.position.pixels).abs() < 8) return;
      scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Context window model aktif dari dashboard admin (0 = tidak diketahui,
  /// berarti pengecekan context dilewati).
  /// Nama model yang dipakai untuk jawaban terakhir — tampil di footer chat
  /// (dekat tombol copy) supaya user tahu model mana yang menjawab, apalagi
  /// setelah model di-switch mid-chat.
  String get chatModelDisplayName {
    try {
      final settings = Get.find<SettingsController>();
      if (settings.inferenceMode.value == 'local') {
        final inference = Get.find<InferenceService>();
        final local = Get.isRegistered<LocalImageService>()
            ? Get.find<LocalImageService>()
            : null;
        final name = inference.loadedModelName.value.isNotEmpty
            ? inference.loadedModelName.value
            : (local?.loadedModelName.value ?? '');
        return name;
      }
      final provider = settings.cloudProvider.value;
      if (provider != 'local') {
        final cloud = Get.find<CloudModelController>();
        final id = cloud.activeModelFor(provider);
        if (id.isNotEmpty) {
          return cloud.displayNameForModel(provider, id);
        }
      }
      return settings.selectedCloudModelName;
    } catch (_) {
      return '';
    }
  }

  /// Kemampuan model aktif: dipakai untuk menolak permintaan PDF pada model
  /// yang hanya menghasilkan gambar/audio/video (deteksi otomatis).
  ModelCapabilityProfile? get _activeModelCapability {
    if (!Get.isRegistered<SettingsController>()) return null;
    final settings = Get.find<SettingsController>();

    // Model native di perangkat (bukan lewat gateway).
    if (settings.inferenceMode.value == 'local' &&
        !settings.localAiViaGateway) {
      if (Get.isRegistered<LocalImageService>() &&
          Get.find<LocalImageService>().isModelLoaded.value) {
        return detectModelCapability(
          name: Get.find<LocalImageService>().loadedModelName.value,
          runtime: AiModel.runtimeSd,
        );
      }
      final name = Get.find<InferenceService>().loadedModelName.value;
      if (name.isNotEmpty) {
        return detectModelCapability(
          id: name,
          name: name,
          runtime: AiModel.runtimeLlama,
        );
      }
      return null;
    }

    // Model dari dashboard admin (lewat gateway).
    if (Get.isRegistered<DashboardConfigService>()) {
      final config = Get.find<DashboardConfigService>();
      final wanted = <String>{
        settings.localCloudModel.value.trim(),
        settings.selectedCloudModelName.trim(),
      }..removeWhere((value) => value.isEmpty);
      for (final model in config.models) {
        if (wanted.contains(model.modelId) ||
            wanted.contains(model.name) ||
            (model.backendModelId.isNotEmpty &&
                wanted.contains(model.backendModelId))) {
          return detectModelCapability(
            id: model.modelId,
            name: model.displayName,
            runtime: model.runtime,
            capabilities: model.capabilities,
            transitions: model.capabilities,
          );
        }
      }
    }

    // Provider API milik user (OpenRouter dll): modality dari provider.
    if (Get.isRegistered<CloudModelController>() &&
        settings.inferenceMode.value == 'cloud' &&
        settings.cloudProvider.value != 'local') {
      final cloud = Get.find<CloudModelController>();
      final provider = settings.cloudProvider.value;
      final id = cloud.activeModelFor(provider);
      if (id.isNotEmpty) {
        return detectModelCapability(
          id: id,
          name: cloud.displayNameForModel(provider, id),
          capabilities: cloud.modelTagsFor(provider, id),
          outputModalities: cloud.outputModalitiesFor(provider, id),
          inputModalities: cloud.inputModalitiesFor(provider, id),
        );
      }
    }
    return null;
  }

  /// Ukuran context window model yang aktif (token). 0 = tidak diketahui.
  ///
  /// Untuk model dari dashboard admin (server/gateway) dipakai `contextSize`
  /// yang diatur admin. Untuk model lokal native dipakai context engine-nya
  /// sendiri. Provider API luar (OpenAI/Anthropic/Gemini/…) memakai ukuran
  /// umum provider tersebut.
  int get _activeModelContextSize {
    final settings = Get.find<SettingsController>();
    // Model native di perangkat punya context sendiri (bukan dari dashboard).
    if (settings.inferenceMode.value == 'local' &&
        !settings.localAiViaGateway &&
        Get.find<InferenceService>().isModelLoaded.value) {
      return Get.find<InferenceService>().contextTokensTotal.value > 0
          ? Get.find<InferenceService>().contextTokensTotal.value
          : settings.contextSize.value;
    }

    final localProvider = settings.cloudProvider.value == 'local';

    final wanted = <String>{
      settings.localCloudModel.value.trim(),
      settings.selectedCloudModelName.trim(),
    }..removeWhere((value) => value.isEmpty);

    if (Get.isRegistered<DashboardConfigService>() && wanted.isNotEmpty) {
      final config = Get.find<DashboardConfigService>();
      for (final model in config.models) {
        if (wanted.contains(model.modelId) ||
            wanted.contains(model.name) ||
            (model.backendModelId.isNotEmpty &&
                wanted.contains(model.backendModelId))) {
          if (model.contextSize > 0) return model.contextSize;
        }
      }
    }

    // Model gateway/local yang tidak ada di config admin → context default.
    if (localProvider) return defaultContextForProvider('local');

    // Provider API luar yang dipakai user dengan key sendiri.
    return defaultContextForProvider(settings.cloudProvider.value);
  }

  /// Perkiraan token percakapan (≈4 karakter/token) termasuk pesan baru.
  int _estimateConversationTokens(String pendingText) {
    return estimateConversationTokens(
      systemChars: _effectiveSystemPrompt.length,
      messageChars: messages
          .where((m) =>
              m.role == 'user' ||
              m.role == 'assistant' ||
              (m.role == 'system' && m.content.startsWith(contextCompactMarker)))
          .map((m) => m.content.length),
      pendingChars: pendingText.length,
    );
  }

  /// Pemakaian context window saat ini untuk UI (web & seluruh platform).
  /// Null kalau ukuran context model tidak diketahui.
  ///
  /// Memakai `inputText` (obs) supaya meter ikut berubah saat user mengetik.
  ContextUsage? get contextUsage {
    final window = _activeModelContextSize;
    if (window <= 0) return null;
    final pending = inputText.value.isNotEmpty
        ? inputText.value
        : textController.text.trim();
    final used = _estimateConversationTokens(pending);
    return ContextUsage(used: used, window: window);
  }

  /// Ringkas percakapan yang sudah kepanjangan lalu reset context.
  ///
  /// Pesan lama diganti satu penanda [contextCompactMarker] berisi ringkasan,
  /// request berikutnya tetap bisa lanjut tanpa mulai chat baru. System prompt
  /// tidak ikut dibuang.
  bool _compactedThisTurn = false;

  /// Ringkasan kompaksi terakhir (tanpa penanda), atau '' kalau belum ada.
  String _compactSummaryForPrompt() {
    for (var i = messages.length - 1; i >= 0; i--) {
      final message = messages[i];
      if (message.role == 'system' &&
          message.content.startsWith(contextCompactMarker)) {
        return message.content.substring(contextCompactMarker.length).trim();
      }
    }
    return '';
  }

  Future<void> compactContext({String reason = 'context penuh'}) async {
    final sessionId = currentSessionId.value;
    if (sessionId.isEmpty || messages.isEmpty) return;

    // Pertahankan ringkasan + 2 pesan terakhir agar alur chat tidak putus.
    // Penanda kompaksi lama ikut jadi bahan ringkasan, bukan dipertahankan
    // mentah (kalau tidak, potongan bisa terus menumpuk).
    final keepCount = compactKeepCount(messages.length);
    final keep = messages.sublist(messages.length - keepCount);
    final older = messages.sublist(0, messages.length - keepCount);

    final trimmed = buildCompactSummary(
      messages: older.map((m) => (role: m.role, content: m.content)),
      reason: reason,
    );

    final marker = ChatMessage(
      id: _uuid.v4(),
      chatId: sessionId,
      role: 'system',
      content: '$contextCompactMarker\n$trimmed',
    );

    await _hive.deleteMessagesForChat(sessionId);
    for (final message in keep) {
      await _hive.saveMessage(message.id, message.toMap());
    }
    await _hive.saveMessage(marker.id, marker.toMap());

    // Penanda ditaruh paling awal: ringkasan = konteks "dulu", bukan pesan
    // yang baru saja terjadi. Urutan percakapan tetap: ringkasan → 2 terakhir.
    messages.value = <ChatMessage>[marker, ...keep];
    contextExhausted.value = false;
    _startResetCountdown();
    _resetInferenceContext();
    _scrollToBottom(force: true);
    showToast('Context dikompaksi',
        'Percakapan lama diringkas. Silakan lanjutkan chat.',
        tone: ToastTone.success);
  }

  /// Hitung mundur sampai reset RPM berikutnya. Kalau gateway sudah memberi
  /// `resetAt`, pakai itu; kalau belum, fallback ke UTC tengah malam.
  void _startResetCountdown() {
    _resetTimer?.cancel();
    void tick() {
      final now = DateTime.now();
      DateTime? serverReset;
      if (Get.isRegistered<DashboardConfigService>()) {
        serverReset =
            Get.find<DashboardConfigService>().requestQuota.value?.resetAt;
      }
      final utcNow = now.toUtc();
      final fallbackMidnight =
          DateTime.utc(utcNow.year, utcNow.month, utcNow.day + 1);
      final target = serverReset != null && serverReset.isAfter(now)
          ? serverReset
          : fallbackMidnight;
      final total = target.difference(now).inSeconds;
      if (total <= 0) {
        resetCountdown.value = '00:00:00';
        dailyLimitReached.value = false;
        _resetTimer?.cancel();
        return;
      }
      String two(int value) => value.toString().padLeft(2, '0');
      resetCountdown.value =
          '${two(total ~/ 3600)}:${two((total % 3600) ~/ 60)}:${two(total % 60)}';
    }

    tick();
    _resetTimer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  /// Instruksi web search — hanya dipakai untuk mode cloud (model bisa
  /// memilih melakukan pencarian web dengan membalas baris khusus).
  String get _webSearchInstruction =>
      '[INSTRUKSI PENCARIAN WEB]\n'
      '1. Pakai pencarian hanya untuk data terkini, dokumentasi teknis, '
      'fakta spesifik, atau kode CVE. Untuk matematika/pengetahuan umum, '
      'jawab langsung.\n'
      '2. Jika perlu mencari, balas HANYA satu baris:\n'
      '[[websearch: <kata kunci natural, maksimal 5-6 kata>]]\n'
      'DILARANG memakai tanda kutip, kurung, atau operator OR/AND/NOT.\n'
      '3. Saat aplikasi memberikan hasil pencarian, gunakan SEMUA sumber '
      'yang relevan dan beri jawaban LENGKAP TERSTRUKTUR: ringkasan di '
      'awal, poin-poin detail (fakta/angka/tanggal/status), analisis '
      'mana yang paling akurat & alasannya, lalu langkah/rekomendasi '
      'bila perlu. Sertakan sitasi [1], [2] per kalimat. Jangan hanya '
      'memberi daftar link atau jawaban sangat singkat.\n'
      '4. Jika hasil kosong, jawab dengan pengetahuanmu dan sebutkan '
      'singkat bahwa data real-time belum ditemukan.\n'
      '5. Jangan pernah menulis directive [[websearch: ...]] atau tag XML '
      'di jawaban akhir.';

  /// Format kode web: hanya aktif di build web, dan selalu disertakan supaya
  /// kartu "View" di bubble AI bisa memuat hasilnya ke tab Editor.
  String get _webCodeFormatInstruction => kIsWeb
      ? '[FORMAT KODE WEB]\n'
          'Hanya kirim blok kode untuk bahasa yang benar-benar berubah.\n'
          'ATURAN EDIT INKREMENTAL (wajib):\n'
          '- Perbaiki HANYA bagian yang diminta user atau yang error. Bagian '
          'lain jangan disentuh.\n'
          '- Hanya bahasa yang berubah yang boleh dikirim. Contoh: user '
          'minta perbaiki CSS, maka kirim HANYA blok css; jangan kirim '
          'blok html atau js.\n'
          '- Jika tidak ada perubahan, jangan kirim blok apa pun.\n'
          '- Jangan pernah mengirim blok kosong. Bahasa yang tidak '
          'ditulis otomatis dipertahankan dari kode yang sudah ada.\n'
          '- Blok yang dikirim harus kode utuh untuk bahasa itu, tanpa '
          'placeholder seperti "// sisanya sama".\n'
          'Jelaskan perubahan secara singkat di luar blok kode.'
      : '';

  String get _effectiveSystemPrompt {
    final settings = Get.find<SettingsController>();
    final inference = Get.find<InferenceService>();
    final modelName = settings.inferenceMode.value == 'local'
        ? inference.loadedModelName.value
        : settings.selectedCloudModelName;
    return settings.effectiveSystemPromptForModel(
      modelName,
    );
  }

  String _withCodeWorkspaceContext(String prompt) {
    if (!kIsWeb || !Get.isRegistered<CodeWorkspaceController>()) return prompt;
    final context = Get.find<CodeWorkspaceController>().promptContext();
    if (context.isEmpty) return prompt;
    return '$prompt\n\n---\n\n$context';
  }

  String _attachmentTypeForExtension(String extension) {
    const imageExtensions = {'png', 'jpg', 'jpeg', 'webp', 'gif', 'heic'};
    const audioExtensions = {'mp3', 'm4a', 'wav', 'aac', 'ogg', 'flac'};
    const textExtensions = {
      'txt',
      'md',
      'json',
      'csv',
      'log',
      'yaml',
      'yml',
      'xml',
      'dart',
      'kt',
      'java',
      'js',
      'ts',
      'py',
    };
    if (imageExtensions.contains(extension)) return 'image';
    if (audioExtensions.contains(extension)) return 'audio';
    if (extension == 'pdf') return 'pdf';
    if (extension == 'docx') return 'docx';
    if (textExtensions.contains(extension)) return 'text';
    return 'file';
  }

  String _defaultAttachmentPrompt(String? fileType) {
    switch (fileType) {
      case 'image':
        return 'Describe this image.';
      case 'pdf':
        return 'Summarize this PDF.';
      case 'docx':
        return 'Summarize this document.';
      case 'audio':
        return 'Transcribe or analyze this audio.';
      case 'text':
        return 'Review this file.';
      default:
        return 'Review this attachment.';
    }
  }
}
