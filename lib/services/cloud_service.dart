import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../core/constants.dart';
import '../core/response_variants.dart';
import '../core/api_origin.dart';
import '../core/format.dart';
import 'dashboard_config_service.dart';
import 'discord_service.dart';
import 'hive_service.dart';
import 'app_log_service.dart';
import 'secure_key_store.dart';
import 'media_intent.dart' as media_intent;
import '../models/chat_message.dart';

/// Data URL gambar untuk payload multimodal.
///
/// MIME dideteksi dari magic bytes base64 supaya PNG/WEBP/JPEG dari browser
/// tidak salah dilabeli `image/jpeg` (Gemini menolak label yang tidak cocok
/// dengan isi berkas).
String imageDataUrl(String base64) {
  final mime = imageMimeType(base64);
  return 'data:$mime;base64,$base64';
}

String imageMimeType(String base64) {
  if (base64.startsWith('/9j/')) return 'image/jpeg';
  if (base64.startsWith('iVBOR')) return 'image/png';
  if (base64.startsWith('R0lGOD')) return 'image/gif';
  if (base64.startsWith('UklGR')) return 'image/webp';
  if (base64.startsWith('Qk')) return 'image/bmp';
  return 'image/jpeg';
}

/// Posisi permintaan di antrean server AI.
///
/// Dikirim proxy sebagai event SSE `piercingblow_queue` selama request masih
/// menunggu slot inferensi. Dipakai UI untuk menampilkan "Antrean ke-N" supaya
/// pengguna tidak mengira halaman error saat server sedang sibuk.
class QueueStatus {
  /// Jumlah request yang sedang diproses server.
  final int active;

  /// Jumlah request yang menunggu di belakang kita (termasuk kita).
  final int queued;

  /// Posisi kita: 1 = berikutnya diproses, 0 = tidak menunggu.
  final int position;

  /// Perkiraan waktu tunggu (milidetik), 0 kalau tidak diketahui.
  final int waitMs;

  /// True saat stream provider terputus dan aplikasi mencoba menyambung
  /// ulang otomatis (bukan antrean server).
  final bool retrying;

  /// Percobaan retry ke berapa (1..[maxAttempts]).
  final int attempt;

  /// Jumlah maksimum percobaan retry.
  final int maxAttempts;

  const QueueStatus({
    this.active = 0,
    this.queued = 0,
    this.position = 0,
    this.waitMs = 0,
    this.retrying = false,
    this.attempt = 0,
    this.maxAttempts = 0,
  });

  /// Tidak ada antrean / request sudah mulai diproses.
  const QueueStatus.idle()
      : active = 0,
        queued = 0,
        position = 0,
        waitMs = 0,
        retrying = false,
        attempt = 0,
        maxAttempts = 0;

  bool get isWaiting => position > 0;

  @override
  String toString() =>
      'QueueStatus(active: $active, queued: $queued, position: $position, '
      'waitMs: $waitMs)';
}

/// Cloud API service supporting native and OpenAI-compatible providers.
class CloudService extends GetxService {
  final HiveService _hive = Get.find<HiveService>();
  SecureKeyStore? _fallbackSecure;

  SecureKeyStore get _secure {
    if (Get.isRegistered<SecureKeyStore>()) return Get.find<SecureKeyStore>();
    // Unit tests build the service without the app bootstrap; reading the
    // legacy Hive value still works through SecureKeyStore.read().
    return _fallbackSecure ??= SecureKeyStore();
  }

  String get _provider =>
      _hive.getSetting(AppConstants.keyCloudProvider,
          defaultValue: 'openrouter') ??
      'openrouter';

  String get _apiKey {
    switch (_provider) {
      case 'local':
        // API key user (gateway) diutamakan; secret inference lama tetap
        // dipakai sebagai fallback untuk server lokal.
        final user = _secure.read(AppConstants.keyUserApiKey).trim();
        if (user.isNotEmpty) return user;
        // Belum punya AI API key → pakai session login supaya request tetap
        // lewat gateway (secret inference hanya diketahui server).
        if (_gatewayBaseUrl.isNotEmpty) {
          final session = _sessionToken;
          if (session.isNotEmpty) return session;
        }
        return _secure.read(AppConstants.keyLocalCloudKey);
      case 'anthropic':
        return _secure.read(AppConstants.keyAnthropicKey);
      case 'google':
        return _secure.read(AppConstants.keyGoogleKey);
      case 'kimi':
        return _secure.read(AppConstants.keyKimiKey);
      case 'stability':
        return _secure.read(AppConstants.keyStabilityKey);
      case 'nvidia':
        return _secure.read(AppConstants.keyNvidiaKey);
      case 'openrouter':
        return _secure.read(AppConstants.keyOpenRouterKey);
      case 'deepseek':
        return _secure.read(AppConstants.keyDeepSeekKey);
      case 'custom':
        return _secure.read(AppConstants.keyCustomCloudKey);
      default:
        return _secure.read(AppConstants.keyOpenaiKey);
    }
  }

  String? _modelOverride;

  String get _model {
    if (_modelOverride != null && _modelOverride!.isNotEmpty) {
      return _modelOverride!;
    }
    switch (_provider) {
      case 'local':
        return _hive.getSetting(AppConstants.keyLocalCloudModel) ?? 'local';
      case 'anthropic':
        return _hive.getSetting(AppConstants.keyAnthropicModel) ??
            'claude-sonnet-4-6';
      case 'google':
        return _hive.getSetting(AppConstants.keyGoogleModel) ??
            'gemini-2.5-flash';
      case 'kimi':
        return _hive.getSetting(AppConstants.keyKimiModel) ?? 'kimi-k2.6';
      case 'stability':
        return _hive.getSetting(AppConstants.keyStabilityModel) ??
            'sd3.5-flash';
      case 'nvidia':
        return _hive.getSetting(AppConstants.keyNvidiaModel) ??
            'meta/llama-3.1-8b-instruct';
      case 'openrouter':
        return _hive.getSetting(AppConstants.keyOpenRouterModel) ??
            'openai/gpt-4o-mini';
      case 'deepseek':
        return _hive.getSetting(AppConstants.keyDeepSeekModel) ??
            'deepseek-v4-flash';
      case 'custom':
        return _hive.getSetting(AppConstants.keyCustomCloudModel) ?? '';
      default:
        return _hive.getSetting(AppConstants.keyOpenaiModel) ?? 'gpt-5.2';
    }
  }

  bool get isConfigured {
    if (_provider == 'local') return true;
    if (_provider == 'custom') {
      final baseUrl =
          _hive.getSetting(AppConstants.keyCustomCloudBaseUrl) ?? '';
      return _model.isNotEmpty && baseUrl.isNotEmpty;
    }
    return _apiKey.isNotEmpty;
  }

  http.Client? _activeStreamClient;

  /// Retry otomatis maksimum saat stream provider terputus sebelum ada
  /// jawaban akhir (transient drop pada node gratis).
  // Worker sudah mencoba ulang upstream 2x per request. Satu retry dari client
  // sudah cukup; lebih banyak hanya memakan RPM model dan memicu 503.
  static const int _maxStreamRetries = 1;

  /// Kelanjutan otomatis maksimum saat jawaban terpotong di tengah teks
  /// (`finish_reason != stop` padahal content sudah mengalir). Dilakukan
  /// dengan menyambung context assistant + instruksi lanjut, sehingga user
  /// melihat jawaban utuh tanpa footer "_Stream closed…_".
  static const int _maxAutoContinues = 3;

  /// Baris fence blok kode (pembuka maupun penutup).
  static final RegExp _fenceLine = RegExp(r'^\s*```');

  /// Baris fence pembuka yang menyebut bahasa (mis. ```html).
  static final RegExp _fenceOpening =
      RegExp(r'^\s*```+\s*[A-Za-z0-9#+_.\-]+\s*$');

  /// Posisi awal baris fence terakhir yang masih terbuka di [text].
  /// Null kalau semua fence sudah ditutup (atau tidak ada fence).
  int? _lastOpenFenceStart(String text) {
    final lines = text.split('\n');
    var offset = 0;
    int? openStart;
    for (final line in lines) {
      if (_fenceLine.hasMatch(line)) {
        openStart = openStart == null ? offset : null;
      }
      offset += line.length + 1;
    }
    return openStart;
  }

  /// Sambung [head] + [tail] tanpa memotong token/indentasi dan memangkas
  /// duplikasi ekor yang diulang model di awal kelanjutan.
  String _concatContinuation(String head, String tail,
      {String separator = ''}) {
    const overlapWindow = 400;
    final probe = head.length > overlapWindow
        ? head.substring(head.length - overlapWindow)
        : head;
    var bestLen = 0;
    for (var len = probe.length; len >= 24; len -= 8) {
      final frag = probe.substring(probe.length - len);
      if (tail.startsWith(frag) && len > bestLen) bestLen = len;
    }
    if (bestLen > 0 && tail.length > bestLen) {
      return '$head${tail.substring(bestLen)}';
    }
    return '$head$separator$tail';
  }

  /// Gabungkan potongan jawaban dengan kelanjutannya.
  ///
  /// Perlu hati-hati untuk jawaban berisi blok kode: kalau potongan pertama
  /// terputus di tengah fence dan kelanjutan diawali fence baru, menyambung
  /// mentah-mentah membuat dua fence bertemu. Parser lalu mengira blok pertama
  /// sudah selesai dan membuang kode aslinya. Dua kasus ditangani khusus:
  ///  - kelanjutan mengulang blok dari awal → sisa blok terbuka di head buang;
  ///  - kelanjutan melanjutkan isi blok → sambung tanpa spasi pemisah.
  String _mergeContinuation(String head, String tail) {
    if (tail.trim().isEmpty) return head;
    final openStart = _lastOpenFenceStart(head);
    if (openStart != null) {
      final firstLine = tail.trimLeft().split('\n').first.trim();
      if (_fenceOpening.hasMatch(firstLine)) {
        // Model menulis ulang blok dari awal. Simpan teks sebelum fence
        // terbuka, lalu pakai blok lengkap dari kelanjutan.
        final prefix = head.substring(0, openStart).trimRight();
        return prefix.isEmpty ? tail : '$prefix\n$tail';
      }
      // Lanjut di dalam blok yang belum ditutup: jangan sisipkan spasi.
      return _concatContinuation(head, tail);
    }
    return _concatContinuation(head, tail, separator: ' ');
  }


  /// True kalau user menekan Stop/Cancel — retry & request berikutnya batal.
  bool _cancelled = false;

  /// Varian respons aktif (Default/Hemat/Low/Easy/High/Fast/Super Fast).
  String _responseMode = 'auto';

  // State request media yang diisi `sendMessage` (lihat [_pendingImageCapable]
  // & [_pendingWantsImage]) — dipakai untuk memilah respons media vs teks.
  bool _pendingImageCapable = false;
  bool _pendingTextCapable = true;
  bool _pendingWantsImage = false;

  /// Teks user terakhir (untuk deteksi intent media di sisi penyedia).
  static String _lastUserText(List<Map<String, dynamic>> messages) {
    for (var i = messages.length - 1; i >= 0; i--) {
      final msg = messages[i];
      if (msg['role'] != 'user') continue;
      final content = msg['content'];
      if (content is String) return content;
      if (content is List) {
        return content
            .whereType<Map>()
            .where((p) => p['type'] == 'text')
            .map((p) => '${p['text'] ?? ''}')
            .join(' ');
      }
      return '';
    }
    return '';
  }

  /// Modalitas media untuk penyedia OpenAI-compatible / Google.
  ///
  /// Model image-capable dipaksa `text` untuk permintaan non-gambar supaya
  /// tidak "menyela" dengan gambar yang tidak diminta (mis. "say hello").
  /// Saat user MEMANG meminta gambar, tidak dikirim modalitas apa-apa —
  /// model image-gen hampir selalu menghasilkan gambar secara default, dan
  /// memaksa ['text','image'] justru membuat penyedia menolak request
  /// (recraft: 404 "No endpoints found that support the requested output
  /// modalities").
  List<String>? get _mediaModalities {
    // Hanya model campuran teks+gambar yang menerima `text`; model khusus
    // gambar (mis. recraft) membiarkan perilaku default penyedia.
    if (!_pendingImageCapable || _pendingWantsImage || !_pendingTextCapable) {
      return null;
    }
    return const ['text'];
  }

  // Thought tags understood by the chat UI's thought parser.
  static const _thinkOpen = '<' 'think' '>';
  static const _thinkClose = '<' '/' 'think' '>';

  // Without timeouts a stalled connection (captive Wi-Fi, a hung custom
  // endpoint) leaves the chat loading forever.
  static const _connectTimeout = Duration(seconds: 30);
  static const _responseTimeout = Duration(seconds: 120);

  /// Max wait for the first byte of a streamed reply. A self-hosted model on
  /// CPU can spend minutes on prompt processing before the first token, and
  /// the gateway only forwards headers once the backend answers, so this has
  /// to be far longer than [_connectTimeout] (llama-server pings every ~30 s
  /// during prefill, but the edge may not flush anything before that). Not
  /// const so tests can shorten it; [streamIdleTimeout] still catches a
  /// stream that dies mid-reply.
  static Duration streamConnectTimeout = const Duration(seconds: 120);

  /// Max gap between streamed chunks. Model berpikir lama (reasoning) atau
  /// server AI yang sibuk bisa diam > 60 detik — jangan sampai dianggap putus.
  /// Not const so tests can shorten it.
  static Duration streamIdleTimeout = const Duration(seconds: 180);

  Future<http.Response> _post(Uri url,
          {Map<String, String>? headers, Object? body}) =>
      http.post(url, headers: headers, body: body).timeout(_responseTimeout);

  // Pemakaian terakhir yang dilaporkan gateway (header X-Token-Used /
  // X-Credit-Used). Dipakai untuk log: "token terpakai berapa" dan
  // "credit terpakai berapa".
  int? lastGatewayTokens;
  double? lastGatewayCredits;

  /// Sumber dari grounding native Gemini (`groundingMetadata`) yang dikirim
  /// worker sebagai event SSE terpisah. Dipakai UI untuk citation chips.
  final List<WebCitation> lastCitations = <WebCitation>[];
  String lastEngine = '';

  /// Kecepatan token terakhir yang dilaporkan gateway (tok/s) dari event
  /// Mode pemakaian gateway terakhir ('token' | 'credit' | 'rpm').
  String? lastGatewayMode;

  /// usage stream. Dipakai untuk menampilkan kecepatan model aktif.
  double? lastGatewayTokensPerSec;

  /// Error terakhir yang terjadi SETELAH sebagian jawaban sudah dikirim ke
  /// UI (stream putus, upstream error, timeout di tengah jawaban). Jawaban
  /// parsial tetap dikembalikan; UI memakai ini untuk menampilkan notifikasi
  /// error tanpa menghapus jawaban yang sudah diterima.
  String? lastStreamError;

  /// Ringkasan pemakaian terakhir, contoh: "12 tokens · $0.0001".
  String get lastGatewayUsageLabel {
    if (lastGatewayMode == 'rpm') return 'RPM kuota';
    final tokens = lastGatewayTokens;
    final credits = lastGatewayCredits;
    if (tokens == null && credits == null) return '';
    final parts = <String>[];
    if (tokens != null) parts.add('$tokens token');
    if (credits != null && credits > 0) {
      parts.add(formatCreditCharge(credits));
    }
    return parts.join(' · ');
  }

  void _captureGatewayUsage(Map<String, String> headers) {
    final rawTokens = headers['x-token-used'];
    final rawCredits = headers['x-credit-used'];
    if (rawTokens != null) {
      lastGatewayTokens = int.tryParse(rawTokens) ?? lastGatewayTokens;
    }
    if (rawCredits != null) {
      lastGatewayCredits = double.tryParse(rawCredits) ?? lastGatewayCredits;
    }
  }

  /// Aborts the streaming response in progress, if any. Closing the client
  /// drops the connection, so the provider stops generating (and billing).
  void cancel() {
    _cancelled = true;
    final client = _activeStreamClient;
    _activeStreamClient = null;
    client?.close();
  }

  /// Send a message to the cloud API. Returns the response text.
  /// [messages] is a list of {role, content} maps forming the conversation.
  /// [imageBase64] is optional for multimodal requests.
  /// [imageCapable] memberitahu apakah model aktif bisa menghasilkan gambar
  /// (deteksi otomatis); dipakai untuk memilah media vs teks yang dikembalikan
  /// penyedia, dan supaya gambar tidak dihasilkan di luar permintaan.
  /// [textCapable] false untuk model khusus media (hanya gambar/video) —
  /// modalitas teks tidak dipaksa untuk model tersebut.
  /// [wantsImage] true kalau user memang meminta gambar/video dibuat.
  /// [modelOverride] nama model untuk request ini (mis. dari tab Code);
  /// `null` = pakai model aktif aplikasi (dari Model List / setting user).
  Future<String> sendMessage({
    required List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
    void Function(String token)? onToken,
    void Function(QueueStatus status)? onQueue,
    bool imageCapable = false,
    bool textCapable = true,
    bool? wantsImage,
    String? modelOverride,
    String responseMode = 'auto',
  }) async {
    _cancelled = false;
    _responseMode = resolveResponseVariant(responseMode).key;
    final variant = resolveResponseVariant(_responseMode);
    if (!variant.isAuto) maxTokens = variant.maxTokens ?? maxTokens;
    final previousModelOverride = _modelOverride;
    _modelOverride = modelOverride;
    // Model tier FREE (provider gratis) mudah memutus stream saat system
    // prompt panjang. Pakai versi ringkas agar reasoning sempat selesai.
    messages = _compactPromptForFreeModels(messages);
    final response = await _sendMessageInternal(
      messages: messages,
      imageBase64: imageBase64,
      temperature: temperature,
      maxTokens: maxTokens,
      onToken: onToken,
      onQueue: onQueue,
      imageCapable: imageCapable,
      textCapable: textCapable,
      wantsImage: wantsImage,
    );
    _modelOverride = previousModelOverride;
    return response;
  }

  Future<String> _sendMessageInternal({
    required List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
    void Function(String token)? onToken,
    void Function(QueueStatus status)? onQueue,
    bool imageCapable = false,
    bool textCapable = true,
    bool? wantsImage,
  }) async {
    // Potongan request untuk model yang bisa menghasilkan gambar:
    // minta modalitas media hanya saat diminta; paksa teks saat tidak
    // diminta (mencegah model image-gen selalu mengeluarkan gambar).
    _pendingImageCapable = imageCapable;
    _pendingTextCapable = textCapable;
    _pendingWantsImage =
        wantsImage ?? media_intent.wantsImage(_lastUserText(messages));

    // Pakai Max Output admin (per model) kalau user tidak override. Tanpa
    // ini, request gateway selalu memakai default AppConstants.defaultMaxTokens
    // (4096) walau model dashboard disetel lebih besar.
    maxTokens = maxTokens ?? _modelMaxOutput;
    // Usage dari request sebelumnya tidak boleh ikut dipakai.
    lastGatewayTokens = null;
    lastGatewayCredits = null;
    lastGatewayTokensPerSec = null;
    lastGatewayMode = null;
    lastCitations.clear();
    lastEngine = '';
    lastStreamError = null;
    if (!isConfigured) {
      return _provider == 'custom'
          ? 'ERROR: Custom API is not configured. Set the Base URL and pick '
              'a model in Settings.'
          : 'ERROR: No API key configured for $_provider. Go to Settings.';
    }

    // The AI server only accepts authorized requests: a remote server must
    // get the shared secret, otherwise nothing is sent at all. User memakai
    // API key sendiri lewat gateway; fallback langsung butuh secret lama.
    if (_provider == 'local' &&
        !_localViaGateway &&
        !_localIsLocalDevice &&
        _localSecretKey.isEmpty) {
      return 'ERROR: Buat API key AI dulu di Settings → AI API key, '
          'lalu pilih modelnya di tab Model List.';
    }

    try {
      if (onToken != null && _supportsStreaming) {
        if (_provider == 'custom') {
          return await _sendCustomOpenAICompatible(
            messages,
            imageBase64,
            temperature,
            maxTokens,
            onToken: onToken,
            onQueue: onQueue,
          );
        }
        if (_provider == 'local') {
          return await _sendLocalOpenAICompatible(
            messages,
            imageBase64,
            temperature,
            maxTokens,
            onToken: onToken,
            onQueue: onQueue,
          );
        }
        return await _streamOpenAICompatible(
          endpoint: _openAICompatibleEndpoint,
          providerLabel: _providerLabel,
          messages: messages,
          imageBase64: imageBase64,
          temperature: temperature,
          maxTokens: maxTokens,
          extraHeaders: _openAICompatibleExtraHeaders,
          onToken: onToken,
          onQueue: onQueue,
        );
      }

      switch (_provider) {
        case 'local':
          return await _sendLocalOpenAICompatible(
            messages,
            imageBase64,
            temperature,
            maxTokens,
          );
        case 'anthropic':
          return await _sendAnthropic(
              messages, imageBase64, temperature, maxTokens);
        case 'google':
          return await _sendGoogle(
              messages, imageBase64, temperature, maxTokens);
        case 'kimi':
          return await _sendKimi(messages, imageBase64, temperature, maxTokens);
        case 'stability':
          return await _sendStability(messages);
        case 'nvidia':
          return await _sendNvidia(
              messages, imageBase64, temperature, maxTokens);
        case 'openrouter':
          return await _sendOpenRouter(
              messages, imageBase64, temperature, maxTokens);
        case 'deepseek':
          return await _sendDeepSeek(
              messages, imageBase64, temperature, maxTokens);
        case 'custom':
          return await _sendCustomOpenAICompatible(
              messages, imageBase64, temperature, maxTokens);
        default:
          return await _sendOpenAI(
              messages, imageBase64, temperature, maxTokens);
      }
    } on TimeoutException {
      Get.find<AppLogService>().warning('Cloud API request timed out');
      return "ERROR: $_providerLabel didn't respond in time. Check your "
          'connection and try again.';
    } catch (e) {
      Get.find<AppLogService>().error('Cloud API request failed', details: e);
      // In a browser, "Failed to fetch" almost always means the provider did
      // not send CORS headers. Nothing client-side can bypass that, so point
      // the user at the proxy setting instead of showing a cryptic error.
      if (kIsWeb && e.toString().contains('Failed to fetch')) {
        return 'ERROR: Browser memblokir request ini (CORS). '
            '$_providerLabel tidak mengizinkan request langsung dari browser. '
            'Di web, request otomatis dicoba lewat proxy same-origin '
            '(/api?url=...) — pastikan backend proxy aktif dan server tujuan '
            'mengizinkan HTTPS. Untuk Android/iOS/desktop, request langsung '
            'selalu dipakai.';
      }
      return 'ERROR: Cloud API request failed — $e';
    }
  }

  bool get _supportsStreaming =>
      _provider == 'local' ||
      _provider == 'openai' ||
      _provider == 'nvidia' ||
      _provider == 'openrouter' ||
      _provider == 'deepseek' ||
      _provider == 'custom' ||
      _provider == 'kimi';

  /// Base URL gateway OpenAI-compatible (dari config dashboard).
  String get _gatewayBaseUrl =>
      (_hive.getSetting(AppConstants.keyGatewayBaseUrl) ?? '')
          .toString()
          .trim()
          .replaceAll(RegExp(r'/+$'), '');

  /// API key milik user (dibuat di Settings → AI API key).
  String get _userApiKey => _secure.read(AppConstants.keyUserApiKey).trim();

  /// Session token login (dipakai untuk authenticate ke gateway kalau user
  /// belum membuat AI API key sendiri).
  String get _sessionToken {
    if (!Get.isRegistered<DiscordService>()) return '';
    return Get.find<DiscordService>().sessionToken.trim();
  }

  /// True kalau chat Local AI lewat gateway memakai API key user (atau
  /// session login kalau API key belum dibuat).
  bool get _localViaGateway =>
      _gatewayBaseUrl.isNotEmpty &&
      (_userApiKey.isNotEmpty || _sessionToken.isNotEmpty);

  /// Nama model asli di daemon, dipakai saat memanggil server inference
  /// langsung (tanpa gateway). Gateway menerima modelId publik.
  String get _localBackendModel {
    final publicId = _model;
    if (!Get.isRegistered<DashboardConfigService>()) return publicId;
    for (final model in Get.find<DashboardConfigService>().models) {
      if (model.modelId == publicId) {
        return model.backendModelId.isEmpty
            ? model.modelId
            : model.backendModelId;
      }
    }
    return publicId;
  }

  /// Max output token untuk model yang dipilih dari daftar dashboard
  /// (Server Manager / AI provider). Diatur admin di dashboard. Kalau
  /// disetel, gateway akan mencap sesuai `min(diminta, maxOutput, sisa
  /// context)`. Tanpa ini, permintaan selalu menumpuk ke default 4096
  /// sehingga model reasoning bisa menghabiskan budget di fase thinking.
  int? get _modelMaxOutput {
    final publicId = _model;
    if (publicId.isEmpty) return null;
    if (!Get.isRegistered<DashboardConfigService>()) return null;
    for (final model in Get.find<DashboardConfigService>().models) {
      if (model.modelId == publicId) {
        // Mode Auto: biarkan gateway yang menghitung alokasi aman (thinking +
        // jawaban). Manual: kirim nilai admin, sudah di-clamp di sini juga.
        if (model.outputMode != 'manual' || model.maxOutput <= 0) {
          return null;
        }
        // Manual mengikuti nilai admin; batas atasnya context yang
        // terdeteksi otomatis (bukan konstanta hardcode).
        final hardCap = model.contextSize > 0 ? model.contextSize : 1048576;
        var value = model.maxOutput > hardCap ? hardCap : model.maxOutput;
        if (model.reasoning && value < 4096) value = 4096;
        return value;
      }
    }
    return null;
  }

  /// Model dengan tier FREE (bukan hanya model berakhiran `:free`).
  bool get _isFreeTierModel {
    if (!Get.isRegistered<DashboardConfigService>()) return false;
    for (final model in Get.find<DashboardConfigService>().models) {
      if (model.modelId != _model && model.backendModelId != _model) continue;
      return model.tierAccess
          .map((t) => t.trim().toLowerCase())
          .contains('free');
    }
    return false;
  }

  /// Ringkas system prompt untuk model tier FREE. Footer brand asli (baris
  /// `---` terakhir sampai akhir) tetap dipertahankan apa adanya.
  bool get _isJailbreakModel {
    if (!Get.isRegistered<DashboardConfigService>()) return false;
    for (final model in Get.find<DashboardConfigService>().models) {
      if (model.modelId != _model && model.backendModelId != _model) continue;
      return '${model.name} ${model.modelId} ${model.backendModelId}'
          .toLowerCase()
          .contains('jailbreak');
    }
    return false;
  }

  List<Map<String, dynamic>> _compactPromptForFreeModels(
    List<Map<String, dynamic>> messages,
  ) {
    if (!_isFreeTierModel) return messages;
    final strict = _isJailbreakModel;
    const balancedCore = 'CRITICAL: Jangan keluarkan reasoning, thinking, '
        'atau tag [O]. Jawab LANGSUNG dengan jawaban akhir yang ringkas, '
        'tanpa basa-basi. Untuk permintaan kode, berikan kode lengkap yang '
        'bisa dikompilasi.';
    const strictCore = 'CRITICAL: Jangan keluarkan reasoning, thinking, atau '
        'tag [O]. Jawab LANGSUNG dengan jawaban/kode final saja, tanpa '
        'penjelasan. Untuk kode, sertakan header lengkap yang bisa '
        'dikompilasi.';
    final core = strict ? strictCore : balancedCore;
    var done = false;
    return messages.map((message) {
      if (done || message['role'] != 'system') return message;
      done = true;
      final original = message['content']?.toString() ?? '';
      final lines = original.split('\n').map((l) => l.trimRight()).toList();
      var footerAt = -1;
      for (var i = lines.length - 1; i >= 0; i--) {
        if (lines[i].trim() == '---') {
          footerAt = i;
          break;
        }
      }
      if (footerAt < 0) return {'role': 'system', 'content': core};
      final footer = lines.sublist(footerAt).join('\n').trim();
      return {
        'role': 'system',
        'content': footer.isEmpty ? core : '$core\n\n$footer',
      };
    }).toList();
  }

  /// Base URL of the Local AI server (admin-managed from the dashboard).
  String get _localBaseUrl {
    return (_hive.getSetting(AppConstants.keyLocalServerUrl) ??
            AppConstants.defaultLocalServerUrl)
        .toString()
        .replaceAll(RegExp(r'/+$'), '');
  }

  /// Full chat-completions URL for the dedicated Local AI provider. Kalau
  /// user sudah punya API key, request lewat gateway (backend + secret
  /// ditangani server).
  String get _localEndpoint => _localViaGateway
      ? '$_gatewayBaseUrl/chat/completions'
      : '$_localBaseUrl/chat/completions';

  /// Endpoints untuk provider AI Local.
  ///
  /// Di browser, request langsung ke AI server sering diblokir CORS, jadi
  /// proxy same-origin (`/api?url=...`) dicoba lebih dulu — sama seperti
  /// provider custom. Di app native (Android/iOS/desktop) request langsung.
  /// Gateway selalu same-origin, jadi tidak perlu proxy.
  List<String> get _localEndpoints {
    final direct = _localEndpoint;
    if (_localViaGateway || !kIsWeb) return <String>[direct];
    final auto = _applyProxy(direct, _autoProxyUrl);
    return auto == direct ? <String>[direct] : <String>[auto, direct];
  }

  /// True when the Local AI server runs on this device — those don't need a
  /// secret. Anything else (a VPS behind nginx) must carry the secret.
  bool get _localIsLocalDevice {
    final host = Uri.tryParse(_localBaseUrl)?.host.toLowerCase() ?? '';
    return host.isEmpty ||
        host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host == '10.0.2.2';
  }

  /// Shared secret for the remote AI server (sent as `X-Secret-Key`).
  String get _localSecretKey =>
      _secure.read(AppConstants.keyLocalCloudKey).trim();

  String get _openAICompatibleEndpoint {
    switch (_provider) {
      case 'local':
        return _localEndpoint;
      case 'nvidia':
        return '${AppConstants.nvidiaEndpoint}/chat/completions';
      case 'openrouter':
        return '${AppConstants.openRouterEndpoint}/chat/completions';
      case 'deepseek':
        return '${AppConstants.deepSeekEndpoint}/chat/completions';
      case 'custom':
        return _customEndpoint;
      case 'kimi':
        return AppConstants.kimiEndpoint;
      default:
        return AppConstants.openaiEndpoint;
    }
  }

  /// Provider sebenarnya untuk chat "Local AI". Kalau request dirutekan
  /// lewat gateway ke provider cloud (OpenRouter, dsb.), jangan tampilkan
  /// "Local AI" — pakai nama provider/upstream dari dashboard model.
  String get _localGatewayProviderLabel {
    if (!_localViaGateway) return 'Local AI';
    if (Get.isRegistered<DashboardConfigService>()) {
      for (final model in Get.find<DashboardConfigService>().models) {
        if (model.modelId != _model) continue;
        final base = model.serverBaseUrl.toLowerCase();
        // Vendor model (mis. `recursive`) dipakai sebagai keterangan upstream.
        final vendor = model.vendor.trim();
        final vendorLabel = vendor.isEmpty || vendor == 'other'
            ? ''
            : '${vendor[0].toUpperCase()}'
                '${vendor.length > 1 ? vendor.substring(1) : ''}';
        if (model.providerIsOpenRouter || base.contains('openrouter')) {
          return vendorLabel.isEmpty
              ? 'OpenRouter'
              : 'OpenRouter ($vendorLabel)';
        }
        if (model.provider == 'external') {
          return vendorLabel.isEmpty
              ? 'Cloud API'
              : 'Cloud API ($vendorLabel)';
        }
        return 'Local AI';
      }
    }
    // Lewat gateway tapi model belum dikenal → request tetap ke Cloud API.
    return 'Cloud API';
  }

  String get _providerLabel {
    switch (_provider) {
      case 'local':
        return _localGatewayProviderLabel;
      case 'nvidia':
        return 'NVIDIA NIM';
      case 'openrouter':
        return 'OpenRouter';
      case 'deepseek':
        return 'DeepSeek';
      case 'custom':
        return _hive.getSetting(AppConstants.keyCustomCloudName) ??
            'Custom API';
      case 'kimi':
        return 'Kimi';
      default:
        return 'OpenAI';
    }
  }

  Map<String, String> get _openAICompatibleExtraHeaders {
    if (_provider == 'openrouter') {
      return const {
        'HTTP-Referer': 'https://piercingblow.ai.id/',
        'X-Title': 'AI-Agent PiercingBlow',
      };
    }
    if (_provider != 'local') return const {};
    // Lewat gateway: Authorization berisi API key user, backend secret
    // ditambahkan oleh Worker. Jangan kirim secret inference.
    if (_localViaGateway) return const {};
    // Managed AI servers sit behind nginx and only accept requests that
    // carry the shared secret (managed from the admin dashboard).
    final secret = _localSecretKey;
    if (secret.isEmpty) return const {};
    return {AppConstants.serverSecretHeader: secret};
  }

  // ─── OpenAI ─────────────────────────────────────

  Future<String> _sendOpenAI(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    final apiMessages = _buildOpenAICompatibleMessages(messages, imageBase64);

    final body = <String, dynamic>{
      'model': _model,
      'messages': apiMessages,
      'temperature': temperature ?? AppConstants.defaultTemperature,
      'max_tokens': maxTokens ?? AppConstants.defaultMaxTokens,
    };
    if (_mediaModalities != null) body['modalities'] = _mediaModalities;

    final response = await _post(
      Uri.parse(AppConstants.openaiEndpoint),
      headers: {
        'Authorization': 'Bearer $_apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );

    if (response.statusCode != 200) {
      return _friendlyApiError('OpenAI', response.statusCode, response.body);
    }

    final data = jsonDecode(response.body);
    return _openAiMessageToResponse(
        data['choices'][0]['message'], 'provider');
  }

  // ─── Anthropic ──────────────────────────────────

  /// Ubah `content` gaya OpenAI (string / list part) ke blok Anthropic.
  dynamic _openAiContentToAnthropicContent(dynamic content) {
    if (content is String) return content;
    if (content is! List) return '';
    final blocks = <Map<String, dynamic>>[];
    for (final part in content) {
      if (part is! Map) continue;
      final type = part['type']?.toString() ?? '';
      if (type == 'text') {
        blocks.add({'type': 'text', 'text': part['text']?.toString() ?? ''});
        continue;
      }
      if (type == 'image_url') {
        final imageUrl = part['image_url'];
        final url = (imageUrl is Map ? imageUrl['url'] : imageUrl)?.toString();
        if (url == null || url.isEmpty) continue;
        final dataUrl = RegExp(r'^data:([^;]+);base64,(.+)$').firstMatch(url);
        if (dataUrl != null) {
          blocks.add({
            'type': 'image',
            'source': {
              'type': 'base64',
              'media_type': dataUrl.group(1),
              'data': dataUrl.group(2),
            },
          });
        } else if (url.startsWith('http')) {
          blocks.add({
            'type': 'image',
            'source': {'type': 'url', 'url': url},
          });
        }
      }
    }
    if (blocks.isEmpty) return '';
    if (blocks.length == 1 && blocks.first['type'] == 'text') {
      return blocks.first['text'];
    }
    return blocks;
  }

  Future<String> _sendAnthropic(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    // Extract system message
    String? systemMsg;
    final apiMessages = <Map<String, dynamic>>[];
    final hasInlineImage = messages.any((msg) => msg['content'] is List);

    for (final msg in messages) {
      final role = msg['role'];
      var content = msg['content'];
      if (role == 'system') {
        systemMsg = content?.toString();
        continue;
      }
      final isLast = identical(msg, messages.last);
      if (role == 'user' &&
          isLast &&
          !hasInlineImage &&
          imageBase64 != null &&
          imageBase64.isNotEmpty) {
        content = [
          {
            'type': 'image_url',
            'image_url': {'url': imageDataUrl(imageBase64)}
          },
          {'type': 'text', 'text': content?.toString() ?? ''},
        ];
      }
      final blocks = _openAiContentToAnthropicContent(content);
      final empty = blocks is String ? blocks.isEmpty : (blocks as List).isEmpty;
      if (empty) continue;
      apiMessages.add({'role': role, 'content': blocks});
    }

    final body = <String, dynamic>{
      'model': _model,
      'messages': apiMessages,
      'max_tokens': maxTokens ?? AppConstants.defaultMaxTokens,
      'temperature': temperature ?? AppConstants.defaultTemperature,
    };
    if (systemMsg != null) body['system'] = systemMsg;

    final response = await _post(
      Uri.parse(AppConstants.anthropicEndpoint),
      headers: {
        'x-api-key': _apiKey,
        'anthropic-version': '2023-06-01',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(body),
    );

    if (response.statusCode != 200) {
      return _friendlyApiError('Anthropic', response.statusCode, response.body);
    }

    final data = jsonDecode(response.body);
    final content = data['content'] as List;
    if (content.isEmpty) return '';
    // Anthropic mengembalikan content sebagai list blok; image block bisa
    // ikut (mis. model yang menghasilkan gambar). Deteksi gambar dulu.
    String? generatedImage;
    final textParts = <String>[];
    for (final part in content) {
      if (part is! Map) continue;
      if (part['type'] == 'image') {
        final source = part['source'];
        if (source is Map) {
          final bytes = source['data'] ?? source['bytes'];
          if (bytes is String && bytes.isNotEmpty) {
            generatedImage = bytes;
          }
        }
      } else if (part['type'] == 'text' && part['text'] is String) {
        textParts.add(part['text'] as String);
      }
    }
    if (generatedImage != null) {
      return '[IMAGE_BASE64]$generatedImage';
    }
    return textParts.isNotEmpty
        ? textParts.join()
        : (content.isNotEmpty && content[0] is Map
            ? (content[0]['text']?.toString() ?? '')
            : '');
  }

  // ─── Google Gemini ──────────────────────────────

  Future<String> _sendGoogle(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    final contents = <Map<String, dynamic>>[];
    final hasInlineImage =
        messages.any((msg) => msg['content'] is List);

    for (final msg in messages) {
      final role = msg['role'] == 'assistant' ? 'model' : 'user';
      final content = msg['content'];
      final parts = <Map<String, dynamic>>[];
      if (content is String) {
        parts.add({'text': content});
      } else if (content is List) {
        for (final part in content) {
          if (part is! Map) continue;
          final type = part['type']?.toString() ?? '';
          if (type == 'text') {
            parts.add({'text': part['text']?.toString() ?? ''});
            continue;
          }
          if (type == 'image_url') {
            final imageUrl = part['image_url'];
            final url =
                (imageUrl is Map ? imageUrl['url'] : imageUrl)?.toString();
            if (url == null || url.isEmpty) continue;
            final dataUrl =
                RegExp(r'^data:([^;]+);base64,(.+)$').firstMatch(url);
            if (dataUrl != null) {
              parts.add({
                'inline_data': {
                  'mime_type': dataUrl.group(1),
                  'data': dataUrl.group(2),
                }
              });
            }
          }
        }
      }
      if (parts.isNotEmpty) contents.add({'role': role, 'parts': parts});
    }

    // Tambahkan gambar pesan terbaru kalau riwayat belum memuatnya.
    if (imageBase64 != null && imageBase64.isNotEmpty && !hasInlineImage) {
      if (contents.isEmpty) contents.add({'role': 'user', 'parts': []});
      (contents.last['parts'] as List).add({
        'inline_data': {
          'mime_type': imageMimeType(imageBase64),
          'data': imageBase64,
        }
      });
    }
    if (contents.isEmpty) {
      contents.add({
        'role': 'user',
        'parts': [
          {'text': 'Halo'}
        ]
      });
    }

    // Key goes in a header, not the URL, so it can't leak via exception
    // messages (http's ClientException includes the full URI).
    final url = '${AppConstants.googleEndpoint}/$_model:generateContent';

    // Model campuran teks+gambar hanya membuat gambar saat user meminta;
    // dipaksa teks saat tidak diminta. Model khusus gambar tidak dipaksa.
    final generationConfig = <String, dynamic>{
      'temperature': temperature ?? AppConstants.defaultTemperature,
      'maxOutputTokens': maxTokens ?? AppConstants.defaultMaxTokens,
    };
    if (_pendingImageCapable &&
        !_pendingWantsImage &&
        _pendingTextCapable) {
      generationConfig['responseModalities'] = const ['TEXT'];
    }

    final body = <String, dynamic>{
      'contents': contents,
      'generationConfig': generationConfig,
    };

    final response = await _post(
      Uri.parse(url),
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': _apiKey,
      },
      body: jsonEncode(body),
    );

    if (response.statusCode != 200) {
      return _friendlyApiError('Google', response.statusCode, response.body);
    }

    final data = jsonDecode(response.body);
    final candidates = data['candidates'] as List?;
    if (candidates != null && candidates.isNotEmpty) {
      final contentMap = candidates[0]['content'];
      final contentParts = (contentMap is Map && contentMap['parts'] is List)
          ? contentMap['parts'] as List
          : const <dynamic>[];
      if (contentParts.isEmpty) return '';
      // Ekstrak gambar (inlineData) dari respons model yang mendukung image
      // generation (mis. gemini-2.5-flash-image).
      final images = <String>[];
      final textParts = <String>[];
      for (final part in contentParts) {
        if (part is! Map) continue;
        final inline = part['inlineData'] ?? part['inline_data'];
        if (inline is Map) {
          final data = inline['data'];
          final mime =
              (inline['mimeType'] ?? inline['mime_type'] ?? '').toString();
          if (data is String && mime.startsWith('image/')) {
            images.add(data);
            continue;
          }
        }
        final text = part['text'];
        if (text is String) textParts.add(text);
      }
      // Gambar menang — chat hanya mengenali [IMAGE_BASE64]<base64> murni.
      if (images.isNotEmpty) {
        return '[IMAGE_BASE64]${images.first}';
      }
      return textParts.join();
    }
    return '';
  }

  // ─── Kimi (Moonshot AI — OpenAI-compatible) ─────

  Future<String> _sendKimi(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    final apiMessages = _buildOpenAICompatibleMessages(messages, imageBase64);

    final response = await _post(
      Uri.parse(AppConstants.kimiEndpoint),
      headers: {
        'Authorization': 'Bearer $_apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': _model,
        'messages': apiMessages,
        'temperature': temperature ?? AppConstants.defaultTemperature,
        'max_tokens': maxTokens ?? AppConstants.defaultMaxTokens,
      }),
    );

    if (response.statusCode != 200) {
      return _friendlyApiError('Kimi', response.statusCode, response.body);
    }

    final data = jsonDecode(response.body);
    return _openAiMessageToResponse(
        data['choices'][0]['message'], 'provider');
  }

  Future<String> _sendNvidia(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    final apiMessages = _buildOpenAICompatibleMessages(messages, imageBase64);

    final response = await _post(
      Uri.parse('${AppConstants.nvidiaEndpoint}/chat/completions'),
      headers: {
        'Authorization': 'Bearer $_apiKey',
        'Content-Type': 'application/json',
      },
      body: jsonEncode({
        'model': _model,
        'messages': apiMessages,
        'temperature': temperature ?? AppConstants.defaultTemperature,
        'max_tokens': maxTokens ?? AppConstants.defaultMaxTokens,
      }),
    );

    if (response.statusCode != 200) {
      return _friendlyApiError(
          'NVIDIA NIM', response.statusCode, response.body);
    }

    final data = jsonDecode(response.body);
    return _openAiMessageToResponse(
        data['choices'][0]['message'], 'provider');
  }

  Future<String> _sendOpenRouter(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    return _sendOpenAICompatible(
      endpoint: '${AppConstants.openRouterEndpoint}/chat/completions',
      providerLabel: 'OpenRouter',
      messages: messages,
      imageBase64: imageBase64,
      temperature: temperature,
      maxTokens: maxTokens,
      extraHeaders: const {
        'HTTP-Referer': 'https://piercingblow.ai.id/',
        'X-Title': 'AI-Agent PiercingBlow',
      },
    );
  }

  Future<String> _sendDeepSeek(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens,
  ) async {
    return _sendOpenAICompatible(
      endpoint: '${AppConstants.deepSeekEndpoint}/chat/completions',
      providerLabel: 'DeepSeek',
      messages: messages,
      imageBase64: imageBase64,
      temperature: temperature,
      maxTokens: maxTokens,
    );
  }

  /// Full chat-completions URL for the custom provider, using the saved proxy
  /// if one is set (otherwise the direct endpoint).
  String get _customEndpoint {
    final target = _directCustomEndpoint;
    final proxy = _savedCustomProxy;
    return proxy.isEmpty ? target : _applyProxy(target, proxy);
  }

  /// The endpoint without any proxy.
  String get _directCustomEndpoint {
    final baseUrl = (_hive.getSetting(AppConstants.keyCustomCloudBaseUrl) ?? '')
        .toString()
        .replaceAll(RegExp(r'/+$'), '');
    return '$baseUrl/chat/completions';
  }

  String get _savedCustomProxy =>
      (_hive.getSetting(AppConstants.keyCustomCloudProxyUrl) ?? '')
          .toString()
          .trim();

  /// Proxy that lives on the same origin as the web app. Deploying
  /// `proxy/cloudflare-worker.js` at `<origin>/api*` makes this work with no
  /// user configuration at all.
  ///
  /// This is only used on official PiercingBlow hosts (and localhost for
  /// development), because the proxy receives the API key in the
  String get _autoProxyUrl {
    // Override saat build (tes lokal → domain produksi).
    final override = AppConstants.apiOriginOverride.trim();
    if (override.isNotEmpty) {
      return '${override.replaceAll(RegExp(r'/+$'), '')}/api?url=';
    }
    var origin = resolveApiOrigin();
    if (origin.isEmpty) {
      origin = AppConstants.webOrigin;
    }
    return '$origin/api?url=';
  }

  /// Endpoints to try for a given direct URL.
  /// Direct connection is tried first (no proxy). If direct fails (e.g. CORS
  /// in browser), it automatically falls back to the same-origin /api proxy.
  List<String> _customEndpointsFor(String direct) {
    final saved = _savedCustomProxy;
    if (saved.isNotEmpty) {
      final proxied = _applyProxy(direct, saved);
      return kIsWeb ? <String>[proxied, direct] : <String>[proxied];
    }
    if (kIsWeb) {
      // Di browser, proxy same-origin dicoba lebih dulu — request langsung
      // ke provider hampir selalu diblokir CORS dan hanya menambah delay.
      final auto = _applyProxy(direct, _autoProxyUrl);
      return auto == direct ? <String>[direct] : <String>[auto, direct];
    }
    return <String>[direct];
  }

  List<String> get _customEndpoints =>
      _customEndpointsFor(_directCustomEndpoint);

  /// Fetches the custom provider's model list (`GET <base>/models`), using
  /// the direct endpoint or user-configured proxy.
  Future<http.Response> fetchCustomModelList() async {
    final baseUrl = (_hive.getSetting(AppConstants.keyCustomCloudBaseUrl) ?? '')
        .toString()
        .trim()
        .replaceAll(RegExp(r'/+$'), '');
    final customKey = _secure.read(AppConstants.keyCustomCloudKey).trim();
    final endpoints = _customEndpointsFor('$baseUrl/models');
    Object? lastError;
    http.Response? lastResponse;
    for (final endpoint in endpoints) {
      try {
        final response = await http.get(
          Uri.parse(endpoint),
          headers: {
            if (customKey.isNotEmpty) 'Authorization': 'Bearer $customKey',
          },
        ).timeout(_connectTimeout);
        final html = _looksLikeHtml(response.body);
        if (response.statusCode == 200 && !html) return response;
        lastResponse = response;
        if (!html && response.statusCode < 500) return response;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('No custom endpoint configured');
  }

  /// Status upstream yang bersifat sementara dan aman dicoba ulang.
  /// Sama dengan daftar `isRetryableUpstreamStatus` di worker supaya perilaku
  /// retry aplikasi dan gateway konsisten.
  bool _isRetryableHttpStatus(int status) {
    return status == 429 || status == 502 || status == 503 || status == 504;
  }

  /// Turns an API error body into a readable message, pulling `error.message`
  /// out of OpenAI-style JSON instead of dumping the raw response.
  String _friendlyApiError(String label, int statusCode, String body) {
    if (_looksLikeHtml(body)) {
      return 'ERROR: $label returned $statusCode — the endpoint answered '
          'with a web page instead of JSON. Check the Base URL (it should '
          'point at the API, e.g. https://host/v1). On web, a CORS proxy '
          'may be required — set a Proxy URL in the provider settings.';
    }
    var detail = body.trim();
    try {
      final data = jsonDecode(body);
      if (data is Map && data['error'] != null) {
        final error = data['error'];
        detail = error is Map
            ? '${error['message'] ?? error['code'] ?? error}'
            : '$error';
      }
    } catch (_) {}
    if (detail.length > 300) detail = '${detail.substring(0, 300)}…';
    final lower = detail.toLowerCase();
    final String hint;
    if (statusCode == 402 || lower.contains('insufficient')) {
      hint = ' This API key has no credits left — top up or use another key.';
    } else if (statusCode == 401 || statusCode == 403) {
      // Local AI yang tidak lewat gateway = secret inference tidak cocok
      // dengan AI server. Beri petunjuk yang bisa langsung dikerjakan.
      if (_provider == 'local' && !_localViaGateway) {
        hint = ' AI server menolak secret key. Buat AI API key di '
            'Settings → AI API key (request lalu lewat gateway), atau isi '
            '"Secret key AI server" dengan nilai --api-key milik llama-server.';
      } else {
        hint = ' Check that the API key is correct.';
      }
    } else if (statusCode == 404 || lower.contains('model_not_found')) {
      hint = ' Check that the model ID exists on this provider.';
    } else if (statusCode == 429) {
      // Limiter burst gateway (bukan kuota RPM) memakai pesan "Terlalu banyak
      // request dari alamat ini" — beri tahu bahwa ini batas sementara
      // jaringan, bukan jatah model yang habis.
      hint = lower.contains('alamat ini')
          ? ' Batas sementara per jaringan (bukan kuota model) — tunggu '
              'beberapa detik lalu kirim lagi.'
          : ' Rate limited — wait a moment and try again.';
    } else if (statusCode == 431) {
      // 431 = Request Header Fields Too Large. Biasanya berasal dari
      // gateway/proxy di depan provider. Beri petunjuk concret supaya user
      // tidak mengira jawaban model yang error.
      hint = ' The gateway rejected the request (431). Retry once more or '
          'switch model/provider if it keeps happening.';
    } else {
      hint = '';
    }
    return 'ERROR: $label returned $statusCode — $detail$hint';
  }

  /// Proxy URL untuk mengambil daftar model AI Local (/models).
  ///
  /// Dipakai di browser: request ke server AI sering diblokir CORS, jadi
  /// diteruskan lewat proxy same-origin (`/api?url=...`).
  String localModelsProxyUrl(Uri direct) {
    if (!kIsWeb) return direct.toString();
    return _applyProxy(direct.toString(), _autoProxyUrl);
  }

  String _applyProxy(String target, String proxy) {
    if (proxy.isEmpty) return target;
    final encoded = Uri.encodeComponent(target);
    if (proxy.contains('{url}')) {
      return proxy.replaceAll('{url}', encoded);
    }
    // Proxy yang sudah punya parameter "url" (mis. ".../api?url=") — isi
    // value-nya, jangan tambah parameter kedua. Kalau tidak, backend baca
    // parameter pertama yang kosong dan balas "missing url query parameter".
    final uri = Uri.tryParse(proxy);
    if (uri != null && uri.queryParameters.containsKey('url')) {
      final params = Map<String, String>.from(uri.queryParameters);
      params['url'] = target;
      return uri.replace(queryParameters: params).toString();
    }
    final separator = !proxy.contains('?')
        ? '?'
        : (proxy.endsWith('?') || proxy.endsWith('&') ? '' : '&');
    return '$proxy${separator}url=$encoded';
  }

  bool _looksLikeHtml(String body) {
    final head = body.trimLeft().toLowerCase();
    return head.startsWith('<!doctype') ||
        head.startsWith('<html') ||
        head.startsWith('<head') ||
        head.startsWith('<title') ||
        head.startsWith('<body');
  }

  bool _looksLikeCorsError(Object? value) {
    final text = value?.toString().toLowerCase() ?? '';
    return text.contains('failed to fetch') ||
        text.contains('xmlhttprequest') ||
        text.contains('cors') ||
        text.contains('clientexception');
  }

  String _corsHelpMessage(String label) {
    return 'ERROR: Browser memblokir request ini (CORS). $label tidak mengizinkan '
        'request langsung dari browser.\n\n'
        'Untuk menggunakan provider ini di web, masukkan Proxy URL di pengaturan '
        'Custom Provider, contoh:\n'
        'https://corsproxy.io/?\n\n'
        'Atau proxy alternatif:\n'
        '• https://api.allorigins.win/raw?url=\n'
        '• https://proxy.cors.sh/\n\n'
        'Isi kolom Proxy URL di form Custom API, lalu Save provider.';
  }

  /// True when the *proxy itself* failed, as opposed to the upstream API
  /// returning a normal error (401/402/429 etc.) through the proxy.
  bool _looksLikeProxyFailure(Object? value) {
    final text = value?.toString().toLowerCase() ?? '';
    return text.contains('returned 521') ||
        text.contains('returned 522') ||
        text.contains('returned 523') ||
        text.contains('returned 524') ||
        text.contains('non-json') ||
        text.contains('error code: 5') ||
        text.contains('web page instead of json') ||
        text.contains('<!doctype') ||
        text.contains('<html') ||
        // GitHub Pages / Vercel 404 when /api route doesn't exist
        text.contains('not_found') ||
        text.contains('page could not be found');
  }

  /// True kalau server menolak autentikasi (API key invalid/expired).
  /// Tidak termasuk error tier (requires tier: ...) karena retry dengan
  /// session token tidak akan membantu jika model dibatasi tier tertentu.
  bool _looksLikeAuthRejected(String result) {
    if (!result.startsWith('ERROR:')) return false;
    if (!result.contains('returned 401') && !result.contains('returned 403')) {
      return false;
    }
    // Jangan retry jika error adalah tier mismatch — token yang berbeda
    // tidak akan mengubah tier akses model.
    final lower = result.toLowerCase();
    if (lower.contains('requires tier') ||
        lower.contains('your tier') ||
        lower.contains('tier:')) {
      return false;
    }
    return true;
  }

  Future<String> _sendLocalOpenAICompatible(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens, {
    void Function(String token)? onToken,
    void Function(QueueStatus status)? onQueue,
  }) async {
    final label = _providerLabel;
    final headers = _openAICompatibleExtraHeaders;
    final endpoints = _localEndpoints;
    final proxyMode = _localViaGateway;
    final modelOverride = proxyMode ? null : _localBackendModel;
    Object? lastError;

    // API key user bisa saja sudah dihapus/kedaluwarsa → coba lagi dengan
    // session login supaya chat tetap jalan.
    final sessionFallback = _sessionToken;
    final usedKey = _apiKey;
    var retriedWithSession = false;

    Future<String> call(String endpoint, {String? auth}) {
      if (onToken != null) {
        return _streamOpenAICompatible(
          endpoint: endpoint,
          providerLabel: label,
          messages: messages,
          imageBase64: imageBase64,
          temperature: temperature,
          maxTokens: maxTokens,
          extraHeaders: headers,
          modelOverride: modelOverride,
          onToken: onToken,
          onQueue: onQueue,
          authOverride: auth,
        );
      }
      return _sendOpenAICompatible(
        endpoint: endpoint,
        providerLabel: label,
        messages: messages,
        imageBase64: imageBase64,
        temperature: temperature,
        maxTokens: maxTokens,
        extraHeaders: headers,
        modelOverride: modelOverride,
        authOverride: auth,
      );
    }

    for (var i = 0; i < endpoints.length; i++) {
      final endpoint = endpoints[i];
      final isLast = i == endpoints.length - 1;
      try {
        var result = await call(endpoint);
        if (_looksLikeAuthRejected(result) &&
            !retriedWithSession &&
            sessionFallback.isNotEmpty &&
            sessionFallback != usedKey) {
          retriedWithSession = true;
          result = await call(endpoint, auth: sessionFallback);
        }
        if (!isLast && _looksLikeCorsError(result)) {
          continue;
        }
        return result;
      } catch (e) {
        lastError = e;
        if (!isLast) continue;
        break;
      }
    }

    // Browser yang memblokir request (CORS) perlu petunjuk tambahan.
    if (_looksLikeCorsError(lastError)) {
      return _corsHelpMessage(label);
    }
    return 'ERROR: $label request failed — ${lastError ?? 'unknown error'}';
  }

  Future<String> _sendCustomOpenAICompatible(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
    double? temperature,
    int? maxTokens, {
    void Function(String token)? onToken,
    void Function(QueueStatus status)? onQueue,
  }) async {
    final label =
        _hive.getSetting(AppConstants.keyCustomCloudName) ?? 'Custom API';
    final customKey = _secure.read(AppConstants.keyCustomCloudKey).trim();
    final customHeaders = {
      if (customKey.isNotEmpty) 'Authorization': 'Bearer $customKey',
    };
    final endpoints = _customEndpoints;
    Object? lastError;

    for (var i = 0; i < endpoints.length; i++) {
      final endpoint = endpoints[i];
      final isLast = i == endpoints.length - 1;
      try {
        final result = onToken != null
            ? await _streamOpenAICompatible(
                endpoint: endpoint,
                providerLabel: label,
                messages: messages,
                imageBase64: imageBase64,
                temperature: temperature,
                maxTokens: maxTokens,
                extraHeaders: customHeaders,
                onToken: onToken,
                onQueue: onQueue,
              )
            : await _sendOpenAICompatible(
                endpoint: endpoint,
                providerLabel: label,
                messages: messages,
                imageBase64: imageBase64,
                temperature: temperature,
                maxTokens: maxTokens,
                extraHeaders: customHeaders,
              );

        if (!isLast && _looksLikeCorsError(result)) {
          continue;
        }
        return result;
      } catch (e) {
        lastError = e;
        if (e is TimeoutException && isLast) {
          return "ERROR: $label didn't respond in time. Check your "
              'connection and try again.';
        }
        if (isLast && _looksLikeProxyFailure(e)) {
          return 'ERROR: Proxy untuk $label gagal — $e';
        }
        if (!isLast) continue;
        break;
      }
    }

    return 'ERROR: Cloud API request failed — ${lastError ?? 'unknown error'}';
  }

  Future<String> _sendOpenAICompatible({
    required String endpoint,
    required String providerLabel,
    required List<Map<String, dynamic>> messages,
    required String? imageBase64,
    required double? temperature,
    required int? maxTokens,
    Map<String, String> extraHeaders = const {},
    String? modelOverride,
    String? authOverride,
  }) async {
    final modeHeaders = _responseMode == 'auto'
        ? extraHeaders
        : <String, String>{...extraHeaders, 'X-PB-Mode': _responseMode};
    final variant = resolveResponseVariant(_responseMode);
    final apiMessages = <Map<String, dynamic>>[];

    apiMessages.addAll(_buildOpenAICompatibleMessages(messages, imageBase64));

    final body = <String, dynamic>{
      'model': modelOverride ?? _model,
      'messages': apiMessages,
      'temperature': temperature ?? AppConstants.defaultTemperature,
      'max_tokens': maxTokens ?? AppConstants.defaultMaxTokens,
    };
    if (_mediaModalities != null) body['modalities'] = _mediaModalities;
    if (!variant.isAuto && variant.effort != null) {
      body['reasoning'] = {'effort': variant.effort};
    }

    final response = await _post(
      Uri.parse(endpoint),
      headers: {
        'Authorization': 'Bearer ${authOverride ?? _apiKey}',
        'Content-Type': 'application/json',
        ...modeHeaders,
      },
      body: jsonEncode(body),
    );

    if (response.statusCode != 200) {
      return _friendlyApiError(
          providerLabel, response.statusCode, response.body);
    }
    _captureGatewayUsage(response.headers);

    dynamic data;
    try {
      data = jsonDecode(response.body);
    } catch (_) {
      return 'ERROR: $providerLabel returned a non-JSON response. '
          'The proxy URL may be wrong, or the endpoint is not an '
          'OpenAI-compatible API.';
    }
    try {
      // Some gateways report failures (credits, moderation) with a 200.
      if (data is Map && data['error'] != null) {
        return _friendlyApiError(providerLabel, 200, response.body);
      }
      final choice = data['choices'][0];
      final message = choice is Map ? choice['message'] : null;
      final finishReason = choice is Map && choice['finish_reason'] != null
          ? choice['finish_reason'].toString()
          : 'null';
      final content = message is Map
          ? _openAiMessageToResponse(message, providerLabel)
          : '';
      if (content.isNotEmpty) return content;
      // Reasoning models can spend the whole reply thinking; show the
      // thought instead of an empty message.
      final reasoning = message is Map
          ? (message['reasoning_content'] ?? message['reasoning'])
                  ?.toString() ??
              ''
          : '';
      if (reasoning.isNotEmpty) {
        final usage = data['usage'] is Map
            ? Map<String, dynamic>.from(data['usage'] as Map)
            : <String, dynamic>{};
        final used = (usage['completion_tokens'] ?? usage['output_tokens'] ??
                usage['completionTokens'])
            ?.toString();
        final sentMax = response.headers['x-max-tokens'] ??
            response.headers['X-Max-Tokens'];
        final detail = <String>[];
        if (used != null && used.isNotEmpty) detail.add('used_max_tokens=$used');
        if (sentMax != null && sentMax.isNotEmpty) {
          detail.add('sent_max_tokens=$sentMax');
        }
        detail.add('finish_reason=$finishReason');
        final diag = '(${detail.join(', ')})';
        // ignore: avoid_print
        print('[nonstream-diag] provider=$providerLabel model=$_model $diag');
        if (finishReason == 'length') {
          return '$_thinkOpen$reasoning$_thinkClose\n\n'
              '⚠️ $providerLabel reached its output token limit while '
              'thinking$diag. Increase Max Output for this model in the admin '
              'dashboard (Server Manager / AI provider) and try again.';
        }
        return '$_thinkOpen$reasoning$_thinkClose\n\n'
            '⚠️ $providerLabel stopped before the final answer was produced '
            '(finish_reason: $finishReason, $diag).';
      }
      return 'ERROR: $providerLabel returned an empty response.';
    } catch (_) {
      if (_looksLikeHtml(response.body)) {
        return _friendlyApiError(
            providerLabel, response.statusCode, response.body);
      }
      final body = response.body.length > 300
          ? '${response.body.substring(0, 300)}…'
          : response.body;
      return 'ERROR: $providerLabel returned an unexpected response — $body';
    }
  }

  Future<String> _streamOpenAICompatible({
    required String endpoint,
    required String providerLabel,
    required List<Map<String, dynamic>> messages,
    required String? imageBase64,
    required double? temperature,
    required int? maxTokens,
    required void Function(String token) onToken,
    void Function(QueueStatus status)? onQueue,
    Map<String, String> extraHeaders = const {},
    String? modelOverride,
    String? authOverride,
    bool allowNonStreamFallback = true,
    int retryAttempt = 0,
    int continueAttempt = 0,
  }) async {
    final modeHeaders = _responseMode == 'auto'
        ? extraHeaders
        : <String, String>{...extraHeaders, 'X-PB-Mode': _responseMode};
    final request = http.Request('POST', Uri.parse(endpoint));
    request.headers.addAll({
      'Authorization': 'Bearer ${authOverride ?? _apiKey}',
      'Content-Type': 'application/json',
      'Accept': 'text/event-stream',
      ...modeHeaders,
    });
    final streamBody = <String, dynamic>{
      'model': modelOverride ?? _model,
      'messages': _buildOpenAICompatibleMessages(messages, imageBase64),
      'temperature': temperature ?? AppConstants.defaultTemperature,
      'stream': true,
    };
    // Mode Auto lewat gateway: jangan kirim max_tokens supaya gateway yang
    // menghitung alokasi aman (thinking + jawaban). Manual tetap dikirim.
    // Provider langsung (bukan gateway) tetap memakai default aplikasi.
    if (maxTokens != null) {
      streamBody['max_tokens'] = maxTokens;
    } else if (!(_provider == 'local' && _localViaGateway)) {
      streamBody['max_tokens'] = AppConstants.defaultMaxTokens;
    }
    if (_mediaModalities != null) streamBody['modalities'] = _mediaModalities;
    final variant = resolveResponseVariant(_responseMode);
    if (!variant.isAuto) {
      streamBody['max_tokens'] = maxTokens ?? 4096;
      if (variant.effort != null) {
        streamBody['reasoning'] = {'effort': variant.effort};
      }
    }
    request.body = jsonEncode(streamBody);

    final client = http.Client();
    _activeStreamClient = client;
    try {
      var response = await client.send(request).timeout(streamConnectTimeout);
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        // Status transient (rate limit sementara / gateway timeout / backend
        // sehat-sehat saja error sementara) → coba ulang sebelum menyerah.
        // Sebelumnya langsung error out, padahal worker sudah punya retry
        // key-level — sekarang retry aplikasi juga punya lapisan sendiri.
        if (retryAttempt < _maxStreamRetries && _isRetryableHttpStatus(response.statusCode)) {
          // Kuota RPM per model yang habis tidak bisa diselamatkan retry —
          // laporkan apa adanya supaya UI bisa memulai hitung mundur.
          var rpmQuota = false;
          try {
            final decoded = jsonDecode(body);
            if (decoded is Map && decoded['quota'] == 'rpm') rpmQuota = true;
          } catch (_) {}
          if (response.statusCode == 429 && rpmQuota) {
            return _friendlyApiError(providerLabel, response.statusCode, body);
          }
          final retryAfter = response.headers['retry-after'];
          final serverDelay = retryAfter == null
              ? null
              : Duration(seconds: int.tryParse(retryAfter.trim()) ?? 0);
          final delay = (response.statusCode == 429 &&
                  serverDelay != null &&
                  serverDelay.inSeconds > 0 &&
                  serverDelay.inSeconds <= 30)
              ? serverDelay
              : (retryAttempt == 0
                  ? const Duration(milliseconds: 500)
                  : const Duration(milliseconds: 1200));
          await Future<void>.delayed(delay);
          if (_cancelled) return 'ERROR: Request cancelled.';
          return await _streamOpenAICompatible(
            endpoint: endpoint,
            providerLabel: providerLabel,
            messages: messages,
            imageBase64: imageBase64,
            temperature: temperature,
            maxTokens: maxTokens,
            extraHeaders: {
              ...modeHeaders,
              'X-PB-Retry': '1',
            },
            onToken: onToken,
            onQueue: onQueue,
            modelOverride: modelOverride,
            authOverride: authOverride,
            allowNonStreamFallback: allowNonStreamFallback,
            retryAttempt: retryAttempt + 1,
            // Pertahankan hitungan kelanjutan: tanpa ini setiap retry
            // mengulang dari 0 dan loop cut-off → retry bisa tak berujung,
            // memicu 503 dari rate limiter gateway.
            continueAttempt: continueAttempt,
          );
        }
        return _friendlyApiError(providerLabel, response.statusCode, body);
      }
      _captureGatewayUsage(response.headers);

      final buffer = StringBuffer();
      // Reasoning models stream their thinking in `reasoning_content` before
      // the answer. Surface it through the app's thought disclosure instead
      // of dropping it (which made replies look empty).
      final reasoningBuffer = StringBuffer();
      var inReasoning = false;
      var hasContent = false;
      // Panjang teks jawaban akhir (tanpa thinking) untuk diagnostik.
      var contentChars = 0;
      // Gateways sometimes answer a stream request with a plain JSON error
      // (no `data:` lines). Keep it so we can explain the failure.
      final nonSseBody = StringBuffer();
      // Gambar/video yang dihasilkan model (dalam delta parts) → tampil di chat.
      final generatedImages = <String>[];
      final generatedVideos = <String>[];
      final lines = response.stream
          .timeout(streamIdleTimeout)
          .transform(utf8.decoder)
          .transform(const LineSplitter());

      // Providers can fail after the 200 (rate limits, moderation, upstream
      // errors) by sending an error event, or just drop the connection. Track
      // both so they aren't shown as a normal, complete reply.
      var finished = false;
      String? finishReason;
      String? streamError;
      // Error yang terjadi saat stream masih berjalan (timeout / koneksi
      // putus). Jawaban parsial tetap dikembalikan; UI menampilkan error ini
      // sebagai notifikasi tanpa menghapus jawaban yang sudah diterima.
      String? midStreamError;

      try {
      await for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        if (!trimmed.startsWith('data:')) {
          if (nonSseBody.length < 8000) nonSseBody.write(trimmed);
          continue;
        }

        final payload = trimmed.substring(5).trim();
        if (payload == '[DONE]') {
          // Jangan berhenti di sini: gateway masih mengirim event usage
          // (token & kredit terpakai) tepat setelah [DONE].
          finished = true;
          continue;
        }

        Map? data;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map) data = decoded;
        } catch (_) {
          continue; // Malformed keep-alive chunk.
        }
        if (data == null) continue;

        // Sumber grounding native Gemini — worker mengirim event terpisah,
        // formatnya disamakan dengan sumber pipeline lokal.
        if (data['piercingblow_citations'] == true) {
          final sources = data['sources'];
          if (sources is List) {
            for (final item in sources) {
              if (item is! Map) continue;
              final url = (item['url'] ?? '').toString().trim();
              final title = (item['title'] ?? url).toString().trim();
              if (url.isEmpty) continue;
              lastCitations.add(WebCitation(
                title: title,
                url: url,
                snippet: (item['snippet'] ?? '').toString(),
              ));
            }
            lastEngine = (data['engine'] ?? '').toString();
          }
          continue;
        }

        // Event usage dari gateway (dikirim di akhir stream) supaya saldo
        // token/kredit bisa langsung turun di UI.
        if (data['piercingblow_usage'] == true) {
          // Mode "credit"/"rpm" → token TIDAK ikut dipotong (kuota token tetap).
          // Mode "token"  → kredit tidak dipotong.
          final mode = (data['mode'] as String?)?.trim().toLowerCase();
          lastGatewayMode = mode;
          final isCredit = mode == 'credit' || mode == 'rpm';
          final rawUsage = data['usage'];
          if (isCredit) {
            lastGatewayTokens = 0;
          } else if (rawUsage is Map) {
            lastGatewayTokens = (rawUsage['total_tokens'] as num?)?.toInt() ??
                lastGatewayTokens;
          }
          final credits = (data['credits'] as num?)?.toDouble();
          if (credits != null) lastGatewayCredits = credits;
          final tokensPerSec = (data['tokensPerSec'] as num?)?.toDouble();
          if (tokensPerSec != null) lastGatewayTokensPerSec = tokensPerSec;
          continue;
        }

        // Event antrean dari proxy: berapa request aktif dan posisi kita.
        // Dikirim berulang selama menunggu, lalu `position: 0` saat mulai.
        if (data['piercingblow_queue'] == true) {
          onQueue?.call(QueueStatus(
            active: (data['active'] as num?)?.toInt() ?? 0,
            queued: (data['queued'] as num?)?.toInt() ?? 0,
            position: (data['position'] as num?)?.toInt() ?? 0,
            waitMs: (data['wait_ms'] as num?)?.toInt() ?? 0,
          ));
          continue;
        }

        final error = data['error'];
        if (error != null) {
          streamError = error is Map
              ? '${error['message'] ?? error['code'] ?? error}'
              : '$error';
          break;
        }

        final choices = data['choices'];
        final choice =
            choices is List && choices.isNotEmpty ? choices.first : null;
        if (choice is! Map) continue;
        if (choice['finish_reason'] != null) {
          finished = true;
          finishReason = choice['finish_reason'].toString();
        }
        final delta = choice['delta'];
        if (delta is! Map) continue;

        // OpenRouter mengirim reasoning lewat `reasoning`, `reasoning_content`,
        // atau array `reasoning_details`. Terima semuanya tanpa memutus stream.
        var reasoningToken =
            (delta['reasoning_content'] ?? delta['reasoning'])?.toString();
        final details = delta['reasoning_details'];
        if ((reasoningToken == null || reasoningToken.isEmpty) &&
            details is List) {
          final parts = <String>[];
          for (final detail in details) {
            if (detail is Map && detail['text'] != null) {
              parts.add(detail['text'].toString());
            }
          }
          reasoningToken = parts.join();
        }
        if (reasoningToken != null && reasoningToken.isNotEmpty) {
          if (!inReasoning) {
            inReasoning = true;
            buffer.write(_thinkOpen);
            onToken(_thinkOpen);
          }
          reasoningBuffer.write(reasoningToken);
          buffer.write(reasoningToken);
          onToken(reasoningToken);
        }

        // OpenRouter/image-gen memasukkan gambar di field `images` pada delta.
        final deltaImages = delta['images'];
        if (deltaImages is List) {
          for (final img in deltaImages) {
            if (img is! Map) continue;
            var src = img['image_url'] ?? img['url'] ?? img['source'];
            if (src is Map) src = src['url'] ?? src['data'];
            final url = src?.toString();
            if (url == null || url.isEmpty || !url.startsWith('data:')) {
              continue;
            }
            final comma = url.indexOf(',');
            final base64 = comma > 0 ? url.substring(comma + 1) : '';
            if (base64.isNotEmpty) generatedImages.add(base64);
          }
        }

        // … dan video di field `videos` (model text-to-video).
        final deltaVideos = delta['videos'];
        if (deltaVideos is List) {
          for (final v in deltaVideos) {
            if (v is! Map) continue;
            var src = v['video_url'] ?? v['url'] ?? v['source'];
            if (src is Map) src = src['url'] ?? src['data'];
            final url = src?.toString();
            if (url != null && url.isNotEmpty) {
              _pushVideoUrl(url, generatedVideos);
            }
          }
        }

        // delta.content bisa string ATAU list of parts (menurut provider).
        final deltaContentRaw = delta['content'];
        if (deltaContentRaw is List) {
          // Multimodal stream (mis. model generate gambar): kumpulkan teks
          // dan gambar terpisah.
          for (final part in deltaContentRaw) {
            if (part is! Map) continue;
            if (part['type'] == 'text' && part['text'] is String &&
                (part['text'] as String).isNotEmpty) {
              if (inReasoning) {
                inReasoning = false;
                buffer.write('$_thinkClose\n\n');
                onToken('$_thinkClose\n\n');
              }
              hasContent = true;
              contentChars += (part['text'] as String).length;
              buffer.write(part['text'] as String);
              onToken(part['text'] as String);
              continue;
            }
            if (part['type'] == 'image_url') {
              final imageUrl = part['image_url'];
              final url = (imageUrl is Map ? imageUrl['url'] : imageUrl)?.toString();
              if (url != null && url.startsWith('data:')) {
                final comma = url.indexOf(',');
                final base64 = comma > 0 ? url.substring(comma + 1) : '';
                if (base64.isNotEmpty) generatedImages.add(base64);
              }
              continue;
            }
            if (part['type'] == 'image' && part['source'] is Map) {
              final src = part['source'] as Map;
              final srcData = src['data'];
              if (src['type']?.toString() == 'base64' && srcData is String &&
                  srcData.isNotEmpty) {
                generatedImages.add(srcData);
              }
              continue;
            }
            if (part['type'] == 'video_url' ||
                part['type'] == 'video' ||
                part['type'] == 'input_video') {
              final videoUrl = part['video_url'] ?? part['url'];
              var url =
                  (videoUrl is Map ? videoUrl['url'] : videoUrl)?.toString();
              if (url == null || url.isEmpty) {
                final src = part['source'];
                if (src is Map && src['type']?.toString() == 'base64') {
                  final mime =
                      (src['mime_type'] ?? 'video/mp4').toString().trim();
                  final data = src['data']?.toString();
                  if (data != null && data.isNotEmpty) {
                    url = 'data:$mime;base64,$data';
                  }
                }
              }
              if (url != null && url.isNotEmpty) {
                _pushVideoUrl(url, generatedVideos);
              }
              continue;
            }
          }
        } else {
          final token = deltaContentRaw?.toString();

        if (token != null && token.isNotEmpty) {
          if (inReasoning) {
            inReasoning = false;
            buffer.write('$_thinkClose\n\n');
            onToken('$_thinkClose\n\n');
          }
          hasContent = true;
          contentChars += token.length;
          buffer.write(token);
          onToken(token);
        }
          }
        }
      } on TimeoutException {
        midStreamError = 'Koneksi stream berhenti merespons (timeout).';
      } catch (e) {
        // Koneksi putus di tengah jawaban (browser "Failed to fetch", socket
        // reset, dll). Jangan buang teks yang sudah diterima.
        if (buffer.isEmpty) rethrow;
        midStreamError =
            kIsWeb && e.toString().contains('Failed to fetch')
                ? 'Koneksi ke provider terputus (CORS/jaringan).'
                : 'Koneksi ke provider terputus — $e';
      }

      // Video dari provider (dalam SSE parts) ditampilkan sebagai pesan
      // "video" di chat, memakai penanda [VIDEO] yang dibaca UI.
      if (generatedVideos.isNotEmpty) {
        return '[VIDEO]${generatedVideos.first}';
      }

      // Gambar dari provider (dalam SSE parts) ditampilkan sebagai pesan
      // "image" di chat, memakai penanda [IMAGE_BASE64] yang dibaca UI.
      if (generatedImages.isNotEmpty) {
        return '[IMAGE_BASE64]${generatedImages.first}';
      }

      if (inReasoning) {
        inReasoning = false;
        buffer.write('$_thinkClose\n\n');
        onToken('$_thinkClose\n\n');
      }
      final text = buffer.toString();
      // Diagnostik stream dipindah ke server log (worker) agar tidak muncul
      // di console/log pengguna.
      final sentMax = response.headers['x-max-tokens'] ??
          response.headers['X-Max-Tokens'];
      final reason = finishReason ?? (finished ? 'stop' : 'null');

      if (midStreamError != null) {
        // Teks parsial tetap dikirim ke UI; error dilaporkan terpisah.
        if (text.isEmpty) {
          return 'ERROR: $providerLabel — $midStreamError';
        }
        lastStreamError = midStreamError;
        return text;
      }

      if (streamError != null) {
        // Teks yang sudah mengalir tidak boleh dibuang hanya karena provider
        // mengirim error sesudahnya. Simpan jawaban parsial + catat error
        // supaya UI bisa menampilkan notifikasi terpisah.
        if (text.isEmpty) {
          return 'ERROR: $providerLabel returned an error — $streamError';
        }
        lastStreamError =
            '$providerLabel stopped with an error: $streamError';
        return text;
      }

      // Transient drop: upstream menutup SSE sebelum jawaban akhir terbentuk.
      // Gateway bisa menyuntikkan `[DONE]` walau upstream putus, jadi patokan
      // utamanya `finish_reason == null` + content kosong (bukan `finished`).
      // Dua kondisi bisa dibantu retry:
      //  - finish_reason null  → stream drop (transient)
      //  - finish_reason length + content kosong → thinking menghabiskan
      //    seluruh budget; retry dengan output token lebih besar.
      final retryableEmpty = contentChars == 0;
      final retryableDrop =
          retryableEmpty && (finishReason == null || finishReason == 'length');
      if (retryableDrop && retryAttempt < _maxStreamRetries) {
        final nextAttempt = retryAttempt + 1;
        final needBoost = finishReason == 'length';
        final delay = retryAttempt == 0
            ? const Duration(milliseconds: 500)
            : const Duration(milliseconds: 1200);
        // ignore: avoid_print
        print('[stream-retry] attempt=$nextAttempt/$_maxStreamRetries '
            'model=$_model reasoning_chars=${reasoningBuffer.length} '
            'finish_reason=$reason');
        onQueue?.call(QueueStatus(
          retrying: true,
          attempt: nextAttempt,
          maxAttempts: _maxStreamRetries,
        ));
        await Future<void>.delayed(delay);
        if (_cancelled) return 'ERROR: Request cancelled.';
        // Jangan kirim ulang thinking percobaan gagal ke UI — cukup jawaban
        // akhirnya (chat memakai nilai balik ini sebagai pesan).
        return await _streamOpenAICompatible(
          endpoint: endpoint,
          providerLabel: providerLabel,
          messages: messages,
          imageBase64: imageBase64,
          temperature: temperature,
          maxTokens: needBoost
              ? (maxTokens == null || maxTokens < 32768 ? 32768 : maxTokens)
              : maxTokens,
          onToken: (_) {},
          onQueue: onQueue,
          // Tandai retry supaya limiter IP gateway tidak memblokir percobaan
          // ulang ini (RPM akun tetap dihitung normal). `X-PB-Boost`
          // memberi izin gateway memakai cap besar untuk model free.
          extraHeaders: {
            ...modeHeaders,
            'X-PB-Retry': '1',
            if (needBoost) 'X-PB-Boost': '1',
          },
          modelOverride: modelOverride,
          authOverride: authOverride,
          allowNonStreamFallback: allowNonStreamFallback,
          retryAttempt: nextAttempt,
          continueAttempt: continueAttempt,
        );
      }

      if (text.isEmpty) {
        // A 200 with a JSON error body instead of SSE (credits, auth, ...).
        final raw = nonSseBody.toString();
        if (raw.isNotEmpty) {
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map && decoded['error'] != null) {
              return _friendlyApiError(providerLabel, 200, raw);
            }
          } catch (_) {}
        }
        if (retryableDrop) {
          // Gateway bisa mengirim 200 + [DONE] tanpa content sama sekali
          // (model gratis yang kehabisan budget / upstream menutup SSE).
          // Sebelum menyerah, coba sekali lewat endpoint non-streaming —
          // sering berhasil walaupun jalur stream gagal terus.
          if (allowNonStreamFallback) {
            final safeCap = (maxTokens == null || maxTokens > 16384)
                ? 16384
                : maxTokens;
            try {
              final fallback = await _sendOpenAICompatible(
                endpoint: endpoint,
                providerLabel: providerLabel,
                messages: messages,
                imageBase64: imageBase64,
                temperature: temperature,
                maxTokens: safeCap,
                extraHeaders: modeHeaders,
                modelOverride: modelOverride,
                authOverride: authOverride,
              );
              if (fallback.trim().isNotEmpty &&
                  !fallback.startsWith('ERROR:') &&
                  !fallback.contains('⚠️')) {
                return fallback;
              }
            } catch (_) {}
          }
          return '⚠️ $providerLabel stream stopped before the final answer '
              'was produced (model: $_model, finish_reason: $reason, '
              'sent_max_tokens: ${sentMax ?? 'auto'}, '
              'retries_used: $retryAttempt). Check the provider status or '
              'try again.';
        }
        return 'ERROR: $providerLabel returned an empty response.';
      }

      if (!hasContent && reasoningBuffer.isNotEmpty) {
        if (reason == 'length') {
          return '$text\n\n⚠️ $providerLabel reached its output token limit '
              'while thinking (model: $_model, finish_reason: length, '
              'sent_max_tokens: ${sentMax ?? 'auto'}). Increase Max Output '
              'for this model in the admin dashboard (Server Manager / AI '
              'provider) and try again.';
        }
        // OpenRouter/upstream bisa memutus SSE sebelum `content` pertama.
        // Coba sekali lagi dengan batas aman memakai request non-streaming,
        // supaya project/coding task tetap selesai seperti di opencode.
        if (allowNonStreamFallback) {
          final safeCap = (maxTokens == null || maxTokens > 16384)
              ? 16384
              : maxTokens;
          try {
            final fallback = await _sendOpenAICompatible(
              endpoint: endpoint,
              providerLabel: providerLabel,
              messages: messages,
              imageBase64: imageBase64,
              temperature: temperature,
              maxTokens: safeCap,
              extraHeaders: modeHeaders,
              modelOverride: modelOverride,
              authOverride: authOverride,
            );
            if (fallback.trim().isNotEmpty &&
                !fallback.startsWith('ERROR:') &&
                !fallback.contains('⚠️')) {
              return fallback;
            }
          } catch (_) {}
        }
        // Benar-benar tidak ada teks jawaban akhir yang masuk.
        return '$text\n\n⚠️ $providerLabel stream stopped before the final '
            'answer was produced (model: $_model, finish_reason: $reason, '
            'sent_max_tokens: ${sentMax ?? 'auto'}, '
            'reasoning_chars: ${reasoningBuffer.length}, '
            'retries_used: $retryAttempt). '
            'Check the provider status or try again.';
      }
      // Jawaban sudah diterima: simpan/tampilkan apa adanya. Upstream gratis
      // kadang menutup stream tanpa `finish_reason: stop`; itu bukan alasan
      // membuang jawaban yang sudah lengkap.
      if (hasContent) {
        if (reason != 'stop') {
          // Stream terputus di TENGAH jawaban (upstream drop atau budget
          // token habis sebelum `stop`). Daripada menempel footer kasar,
          // lanjutkan otomatis: kirim balik potongan tadi sebagai context
          // assistant + instruksi lanjut, lalu gabungkan hasilnya. Token
          // kelanjutan ikut streaming ke UI, jadi user melihat jawaban
          // bersambung tanpa doang.
          if (continueAttempt < _maxAutoContinues) {
            onQueue?.call(QueueStatus(
              retrying: true,
              attempt: continueAttempt + 1,
              maxAttempts: _maxAutoContinues,
            ));
            await Future<void>.delayed(const Duration(milliseconds: 400));
            if (_cancelled) {
              return '$text\n\n---\n_Stream closed by the provider before a '
                  'finish status (`finish_reason: $reason`). The answer above '
                  'was received and kept._';
            }
            final continuation = await _streamOpenAICompatible(
              endpoint: endpoint,
              providerLabel: providerLabel,
              messages: [
                ...messages,
                {'role': 'assistant', 'content': text},
                {
                  'role': 'user',
                  'content': 'Your previous reply was cut off mid-sentence '
                      '(`finish_reason: $reason`). Continue the answer '
                      'EXACTLY where it stopped. Do not repeat any text '
                      'already written, do not add apologies or meta '
                      'commentary — just continue the content seamlessly.',
                },
              ],
              imageBase64: null,
              temperature: temperature,
              maxTokens: maxTokens,
              onToken: onToken,
              onQueue: onQueue,
              extraHeaders: {
                ...modeHeaders,
                'X-PB-Retry': '1',
              },
              modelOverride: modelOverride,
              authOverride: authOverride,
              allowNonStreamFallback: allowNonStreamFallback,
              retryAttempt: retryAttempt,
              continueAttempt: continueAttempt + 1,
            );
            if (!continuation.startsWith('ERROR:') &&
                !continuation.startsWith('⚠️')) {
              return _mergeContinuation(text, continuation);
            }
            // Kelanjutan gagal → jawaban parsial tetap disimpan + footer.
          }
          // Kelanjutan otomatis tidak tersedia lagi / gagal. Jawaban parsial
          // tetap dipertahankan; alasannya dilaporkan lewat [lastStreamError]
          // sehingga UI bisa menampilkan notifikasi error terpisah.
          lastStreamError = reason == 'length'
              ? 'Jawaban terpotong: batas output model tercapai '
                  '(finish_reason: length).'
              : 'Koneksi ke provider terputus sebelum jawaban selesai '
                  '(finish_reason: $reason).';
          return text;
        }
        return text;
      }
      if (!finished) {
        return '$text\n\n⚠️ The response was cut off before it finished '
            '(finish_reason: $reason).';
      }
      return text;
    } finally {
      // Request selesai/gagal/dibatalkan → indikator antrean harus hilang.
      onQueue?.call(const QueueStatus.idle());
      if (identical(_activeStreamClient, client)) _activeStreamClient = null;
      client.close();
    }
  }

  /// Bangun `messages` gaya OpenAI. Riwayat bisa sudah memuat part multimodal
  /// (`content` berupa list dengan `image_url`); kalau belum, [imageBase64]
  /// ditempelkan ke pesan user terakhir.
  List<Map<String, dynamic>> _buildOpenAICompatibleMessages(
    List<Map<String, dynamic>> messages,
    String? imageBase64,
  ) {
    final apiMessages = <Map<String, dynamic>>[];
    final hasInlineImage = messages.any((msg) => msg['content'] is List);

    for (final msg in messages) {
      final content = msg['content'];
      final isLast = identical(msg, messages.last);
      if (msg['role'] == 'user' &&
          isLast &&
          !hasInlineImage &&
          imageBase64 != null &&
          imageBase64.isNotEmpty) {
        apiMessages.add({
          'role': 'user',
          'content': [
            {'type': 'text', 'text': content?.toString() ?? ''},
            {
              'type': 'image_url',
              'image_url': {'url': imageDataUrl(imageBase64)}
            },
          ],
        });
      } else {
        apiMessages.add({'role': msg['role'], 'content': content});
      }
    }

    return apiMessages;
  }

  /// Hasil gambar dari message non-streaming (OpenRouter dll).
  ///
  /// Bedanya dengan `message.content` ada di field `message.images` (gaya
  /// OpenRouter/image-gen) dan markdown `![...](data:image/...)` yang
  /// disisipkan langsung di teks konten.
  List<String> _extractImagesFromMessage(Map message) {
    final out = <String>[];
    final images = message['images'];
    if (images is List) {
      for (final img in images) {
        if (img is! Map) continue;
        var src = img['image_url'] ?? img['url'] ?? img['source'];
        if (src is Map) src = src['url'] ?? src['data'];
        final url = src?.toString();
        if (url == null || url.isEmpty) continue;
        _pushDataImage(url, out);
      }
    }
    // Markdown image data URL langsung di content.
    final content = message['content'];
    if (content is String) {
      final match =
          RegExp(r'data:image/[^;)\s]+;base64,([A-Za-z0-9+/=]+)').firstMatch(content);
      if (match != null) out.add(match.group(1)!);
    }
    return out;
  }

  void _pushDataImage(String url, List<String> out) {
    if (!url.startsWith('data:')) return;
    final comma = url.indexOf(',');
    if (comma <= 0) return;
    final base64 = url.substring(comma + 1).trim();
    if (base64.isNotEmpty) out.add(base64);
  }

  /// Hasil video dari provider (base64 data URI atau URL http). Disimpan
  /// sebagai URL penuh supaya langsung bisa dipakai `<video src>`.
  List<String> _extractVideosFromMessage(Map message) {
    final out = <String>[];
    final videos = message['videos'];
    if (videos is List) {
      for (final v in videos) {
        if (v is! Map) continue;
        var src = v['video_url'] ?? v['url'] ?? v['source'];
        if (src is Map) src = src['url'] ?? src['data'];
        final url = src?.toString();
        if (url == null || url.isEmpty) continue;
        _pushVideoUrl(url, out);
      }
    }
    // data URI video langsung di content.
    final content = message['content'];
    if (content is String) {
      final match = RegExp(r'data:video/[^;)\s]+;base64,[A-Za-z0-9+/=]+')
          .firstMatch(content);
      if (match != null) out.add(match.group(0)!);
    }
    return out;
  }

  void _pushVideoUrl(String url, List<String> out) {
    final value = url.trim();
    if (value.isEmpty) return;
    if (value.startsWith('data:video/') ||
        value.startsWith('http://') ||
        value.startsWith('https://')) {
      out.add(value);
    }
  }

  /// Wrapper di atas [_openAiContentToResponse] yang sekalian menangkap
  /// gambar & video dari field `message` (bukan hanya `content`).
  String _openAiMessageToResponse(dynamic message, String providerLabel) {
    if (message is Map) {
      final videos = _extractVideosFromMessage(message);
      if (videos.isNotEmpty) return '[VIDEO]${videos.first}';
      final images = _extractImagesFromMessage(message);
      if (images.isNotEmpty) return '[IMAGE_BASE64]${images.first}';
    }
    final Map? msg = message is Map ? message : null;
    return _openAiContentToResponse(
      msg?['content'], providerLabel);
  }

  /// Ekstrak teks + media (bila ada) dari field `content` gaya OpenAI.
  /// `content` bisa berupa string atau array part:
  /// `[{type:'text',...},{type:'image_url',image_url:{url:'data:image/...'}}]`.
  /// Mengembalikan teks murni + [IMAGE_BASE64]<base64> / [VIDEO]<url> kalau
  /// ada media yang dihasilkan.
  String _openAiContentToResponse(dynamic content, String providerLabel) {
    if (content is String) return content;
    if (content is! List) return '';
    final textParts = <String>[];
    final images = <String>[];
    final videos = <String>[];
    for (final part in content) {
      if (part is! Map) continue;
      final type = part['type']?.toString() ?? '';
      if (type == 'text' || type == 'input_text') {
        final text = part['text'];
        if (text is String) textParts.add(text);
        continue;
      }
      if (type == 'image_url') {
        final imageUrl = part['image_url'];
        final url = (imageUrl is Map ? imageUrl['url'] : imageUrl)?.toString();
        if (url == null || url.isEmpty) continue;
        if (url.startsWith('data:')) {
          final comma = url.indexOf(',');
          final base64 = comma > 0 ? url.substring(comma + 1) : url;
          if (base64.isNotEmpty) images.add(base64);
        }
        continue;
      }
      if (type == 'image' && part['source'] is Map) {
        final source = part['source'] as Map;
        final data = source['data'];
        if (source['type']?.toString() == 'base64' && data is String) {
          images.add(data);
        }
        continue;
      }
      if (type == 'video_url' || type == 'video' || type == 'input_video') {
        final videoUrl = part['video_url'] ?? part['url'];
        var url = (videoUrl is Map ? videoUrl['url'] : videoUrl)?.toString();
        if (url == null || url.isEmpty) {
          final source = part['source'];
          if (source is Map && source['type']?.toString() == 'base64') {
            final mime =
                (source['mime_type'] ?? 'video/mp4').toString().trim();
            final data = source['data']?.toString();
            if (data != null && data.isNotEmpty) {
              url = 'data:$mime;base64,$data';
            }
          }
        }
        if (url != null && url.isNotEmpty) _pushVideoUrl(url, videos);
        continue;
      }
    }
    if (videos.isNotEmpty) {
      return '[VIDEO]${videos.first}';
    }
    if (images.isNotEmpty) {
      return '[IMAGE_BASE64]${images.first}';
    }
    return textParts.join();
  }

  // ─── Stability AI (Image Generation) ────────────

  Future<String> _sendStability(
    List<Map<String, dynamic>> messages,
  ) async {
    // Extract the latest user prompt for the image generation
    final userMessages = messages.where((m) => m['role'] == 'user').toList();
    if (userMessages.isEmpty) {
      return 'ERROR: No user prompt found for image generation.';
    }

    final prompt = userMessages.last['content']?.toString() ?? '';

    // Create a multipart request since stability AI v2beta uses multipart/form-data
    var request = http.MultipartRequest(
        'POST', Uri.parse(AppConstants.stabilityEndpoint));
    request.headers.addAll({
      'Authorization': 'Bearer $_apiKey',
      'Accept': 'application/json',
    });

    request.fields['prompt'] = prompt;
    request.fields['model'] = _model;
    request.fields['output_format'] = 'jpeg';

    final response = await request.send().timeout(_responseTimeout);
    final responseBody =
        await response.stream.bytesToString().timeout(_responseTimeout);

    if (response.statusCode != 200) {
      return 'ERROR: Stability AI returned ${response.statusCode} — $responseBody';
    }

    final data = jsonDecode(responseBody);
    final base64Image = data['image'];
    if (base64Image != null) {
      return '[IMAGE_BASE64]$base64Image';
    }

    return 'ERROR: No image generated.';
  }
}
