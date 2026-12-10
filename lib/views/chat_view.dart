import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_fonts/google_fonts.dart';
import '../controllers/chat_controller.dart';
import '../controllers/code_workspace_controller.dart';
import '../controllers/settings_controller.dart';
import '../controllers/model_controller.dart';
import '../core/response_variants.dart';
import '../controllers/home_controller.dart';
import '../controllers/workspace_controller.dart';
import '../services/cluster_service.dart';
import '../services/context_window.dart';
import '../services/inference_service.dart';
import '../services/local_image_service.dart';
import '../ffi/sd_ffi_bindings.dart'
    if (dart.library.html) '../ffi/sd_ffi_bindings_web.dart';
import '../services/discord_service.dart';
import '../widgets/account_info_sheet.dart';
import '../utils/thought_parser.dart';
import '../utils/assistant_text_cleanup.dart';
import '../utils/math_syntax.dart';
import '../utils/chat_links.dart';
import '../utils/ai_code_parser.dart';
import '../widgets/math_builder.dart';
import '../widgets/code_block.dart';
import '../widgets/web/ai_code_card.dart';
import '../widgets/attachment_preview.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_drawer.dart';
import '../widgets/thought_disclosure.dart';
import '../widgets/home_empty_state.dart';
import '../widgets/workspace_side_panel.dart';
import '../core/ui.dart';
import '../core/haptics.dart';

// ── Apple-style color helpers ──
Color _appleBlue(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? const Color(0xFF0A84FF)
    : const Color(0xFF007AFF);

Color _aiBubble(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? const Color(0xFF1C1C1E)
    : const Color(0xFFF2F2F7);

Color _sep(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? Colors.white.withValues(alpha: 0.08)
    : Colors.black.withValues(alpha: 0.08);

class ChatView extends GetView<ChatController> {
  const ChatView({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget scaffold = Scaffold(
      backgroundColor: isDark ? Colors.black : Colors.white,
      appBar: _appBar(context, isDark),
      body: Column(
        children: [
          _modelLoadingBar(context, isDark),
          Expanded(child: Obx(() {
            if (controller.currentSessionId.value.isEmpty ||
                controller.messages.isEmpty) {
              return _emptyState(context, isDark);
            }
            final streaming = controller.isStreaming.value;
            final searching = controller.isSearching.value;
            final text = controller.streamingResponse.value;
            final n = controller.messages.length;
            return NotificationListener<ScrollUpdateNotification>(
              onNotification: (note) {
                if (note.dragDetails != null && streaming) {
                  if ((note.scrollDelta ?? 0) < 0) {
                    controller.pauseStreamingFollow();
                  } else {
                    controller.resumeStreamingFollowIfNearBottom();
                  }
                }
                return false;
              },
              child: ListView.builder(
                controller: controller.scrollController,
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                itemCount: n + (streaming || searching ? 1 : 0),
                itemBuilder: (_, i) {
                  if (i == n) {
                    // Searching didahulukan: saat request kedua (baca sumber)
                    // berjalan, `streaming` juga true — jangan tampilkan
                    // "Memproses prompt…" yang menutupi status pencarian.
                    if (searching) {
                      return _searchingWebBubble(context, isDark);
                    }
                    if (streaming) {
                      return _streamBubble(context, text, isDark);
                    }
                  }
                  return ChatBubble(message: controller.messages[i]);
                },
              ),
            );
          })),
          _inputBar(context, isDark),
        ],
      ),
    );

    if (!kIsWeb && Platform.isIOS) {
      return GestureDetector(
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        behavior: HitTestBehavior.translucent,
        child: scaffold,
      );
    }
    // Desktop saja: panel kode live di samping chat (kiri), chat di kanan.
    // Di web blok ini tidak pernah dieksekusi, jadi tree widget web sama.
    if (!kIsWeb) {
      return Obx(() {
        final wc = Get.isRegistered<WorkspaceController>()
            ? Get.find<WorkspaceController>()
            : null;
        if (wc == null || !wc.chatPanelOpen.value) return scaffold;
        final width =
            (MediaQuery.sizeOf(context).width * 0.4).clamp(340.0, 560.0);
        final t = AppTokens.of(context);
        return Row(
          children: [
            SizedBox(width: width, child: const WorkspaceSidePanel()),
            Container(width: 0.5, color: t.hairline),
            Expanded(child: scaffold),
          ],
        );
      });
    }
    return scaffold;
  }

  // ── AppBar ──
  PreferredSizeWidget _appBar(BuildContext context, bool isDark) {
    return AppBar(
      backgroundColor: isDark ? Colors.black : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(0.5),
        child: Obx(() => Container(
            height: 0.5,
            color: controller.messages.isEmpty
                ? Colors.transparent
                : _sep(context))),
      ),
      titleSpacing: 0,
      leadingWidth: 52,
      leading: IconButton(
        tooltip: 'nav.chats'.tr,
        onPressed: () {
          FocusManager.instance.primaryFocus?.unfocus();
          Get.find<HomeController>().openSidebar();
        },
        icon: SidebarGlyph(color: isDark ? Colors.white : Colors.black),
      ),
      title: Obx(() {
        final text = isDark ? Colors.white : Colors.black;
        // Home: a quiet wordmark — the model card below carries the status.
        if (controller.messages.isEmpty) {
          return Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Text('AI-Agent PiercingBlow',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    letterSpacing: -0.5,
                    color: text)),
          );
        }
        final sid = controller.currentSessionId.value;
        final info = _modelInfo(context);
        final title =
            controller.sessions.firstWhereOrNull((s) => s.id == sid)?.title ??
                'Chat';
        // Title + model line; tapping opens the model sheet.
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _showModelSheet(context),
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          letterSpacing: -0.3,
                          color: text)),
                  const SizedBox(height: 1),
                  Row(children: [
                    Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                            shape: BoxShape.circle, color: info.dot)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(info.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: Theme.of(context).hintColor)),
                    ),
                    Icon(Icons.expand_more_rounded,
                        size: 16, color: Theme.of(context).hintColor),
                  ]),
                ]),
          ),
        );
      }),
      actions: [
        Obx(() {
          final v = resolveResponseVariant(controller.responseVariant.value);
          final color = isDark ? Colors.white70 : Colors.black87;
          return PopupMenuButton<String>(
            tooltip: 'Mode respons: ${v.label}',
            onSelected: (key) => controller.setResponseVariant(key),
            itemBuilder: (_) => responseVariants
                .map((item) => PopupMenuItem<String>(
                      value: item.key,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(item.label,
                              style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Theme.of(context).textTheme.bodyLarge?.color)),
                          const SizedBox(height: 2),
                          Text(item.description,
                              style: GoogleFonts.inter(
                                  fontSize: 11, color: Theme.of(context).hintColor)),
                        ],
                      ),
                    ))
                .toList(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.tune_rounded, size: 16, color: color),
                const SizedBox(width: 4),
                Text(v.label,
                    style: GoogleFonts.inter(
                        fontSize: 12, fontWeight: FontWeight.w600, color: color)),
              ]),
            ),
          );
        }),
        if (!kIsWeb)
          Obx(() {
            final wc = Get.isRegistered<WorkspaceController>()
                ? Get.find<WorkspaceController>()
                : null;
            final open = wc?.chatPanelOpen.value ?? false;
            return IconButton(
              tooltip: open
                  ? 'Sembunyikan panel kode'
                  : 'Tampilkan kode di samping chat',
              icon: Icon(
                open ? Icons.code_rounded : Icons.code_outlined,
                size: 21,
                color: open
                    ? _appleBlue(context)
                    : (isDark ? Colors.white70 : Colors.black87),
              ),
              onPressed: () {
                Haptics.selectionClick();
                wc?.toggleChatPanel();
              },
            );
          }),
        Obx(() {
          final usage = _contextUsage();
          if (usage == null) return const SizedBox.shrink();
          final warn = usage.nearLimit;
          final wide = MediaQuery.sizeOf(context).width >= 760;
          return TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.symmetric(horizontal: wide ? 8 : 4),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => _showModelSheet(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    value: usage.pct < 0.02 ? 0.02 : usage.pct,
                    strokeWidth: 2.4,
                    strokeCap: StrokeCap.round,
                    backgroundColor: _sep(context),
                    color: warn
                        ? const Color(0xFFFF9500)
                        : Theme.of(context).hintColor,
                  ),
                ),
                if (wide) ...[
                  const SizedBox(width: 7),
                  Text(
                    usage.label,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: warn
                          ? const Color(0xFFFF9500)
                          : Theme.of(context).hintColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          );
        }),
        Obx(() {
          // Already on a blank chat — a "new chat" button would only create
          // empty sessions.
          if (controller.messages.isEmpty) return const SizedBox(width: 8);
          return IconButton(
              tooltip: 'nav.newChat'.tr,
              icon: Icon(Icons.edit_square,
                  size: 20, color: isDark ? Colors.white : Colors.black),
              onPressed: () {
                Haptics.selectionClick();
                // Percakapan baru → reset proyek web (editor).
                if (Get.isRegistered<CodeWorkspaceController>()) {
                  Get.find<CodeWorkspaceController>().clearProject();
                }
                controller.createNewChat();
              });
        }),
        Obx(() {
          final ds = Get.isRegistered<DiscordService>()
              ? Get.find<DiscordService>()
              : null;
          final user = ds?.sessionUser.value;
          final isLoggedIn = user != null;
          return IconButton(
            tooltip: isLoggedIn
                ? 'Info akun (@${user.username})'
                : 'Info akun & kuota token',
            icon: isLoggedIn
                ? Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFF5865F2),
                    ),
                    child: const Center(
                      child: Icon(Icons.discord_rounded,
                          size: 15, color: Colors.white),
                    ),
                  )
                : Icon(
                    Icons.account_circle_outlined,
                    size: 22,
                    color: isDark ? Colors.white70 : Colors.black87,
                  ),
            onPressed: () {
              Haptics.selectionClick();
              showAccountInfoSheet(context);
            },
          );
        }),
        const SizedBox(width: 4),
      ],
    );
  }

  /// Name and status colour of whatever will answer the next message.
  ({String name, String meta, Color dot, bool canUnload}) _modelInfo(
      BuildContext context) {
    final settings = Get.find<SettingsController>();
    final inf = Get.find<InferenceService>();
    final img = Get.find<LocalImageService>();
    const green = Color(0xFF34C759);
    const orange = Color(0xFFFF9500);
    String pretty(String n) => n.replaceAll(
        RegExp(r'\.(gguf|litertlm|task|bin)$', caseSensitive: false), '');

    if (settings.inferenceMode.value != 'local') {
      final m = settings.selectedCloudModelName;
      return (
        name: m.isEmpty ? 'status.noModel'.tr : m,
        meta: 'Cloud · ${providerLabel(settings)}',
        dot: _appleBlue(context),
        canUnload: false,
      );
    }
    if (inf.isLoadingModel.value) {
      return (
        name: 'status.loadingModel'.tr,
        meta: '${(inf.modelLoadProgress.value * 100).round()}%',
        dot: orange,
        canUnload: false,
      );
    }
    if (inf.isModelLoaded.value) {
      return (
        name: pretty(inf.loadedModelName.value),
        meta: [
          'Ready',
          Get.isRegistered<ClusterService>()
              ? Get.find<ClusterService>().splitSummary ??
                  (inf.isGpuAccelerated.value ? 'GPU' : 'CPU')
              : (inf.isGpuAccelerated.value ? 'GPU' : 'CPU'),
          inf.loadedModelRuntime.value == 'litert' ? 'LiteRT' : 'GGUF',
        ].join(' · '),
        dot: green,
        canUnload: true,
      );
    }
    if (img.isModelLoaded.value) {
      final b = img.currentBackend.value;
      return (
        name: pretty(img.loadedModelName.value),
        meta:
            'Ready · Image generation · ${b == Backend.cpu ? 'CPU' : b.displayName.split(' ').first}',
        dot: green,
        canUnload: true,
      );
    }
    return (
      name: 'status.noModelLoaded'.tr,
      meta: 'status.loadModel'.tr,
      dot: orange,
      canUnload: false,
    );
  }

  /// Context-window usage for the active model, or null when unknown.
  ContextUsage? _contextUsage() => controller.contextUsage;

  // ── Model sheet ──
  void _showModelSheet(BuildContext context) {
    Haptics.selectionClick();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF1C1C1E) : Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Obx(() {
            final info = _modelInfo(ctx);
            final usage = _contextUsage();
            final text = isDark ? Colors.white : const Color(0xFF0B0B0C);
            final muted = Theme.of(ctx).hintColor;
            final warn = (usage?.pct ?? 0) >= 0.75;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                        color: _sep(ctx).withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 18),
                Text('label.model'.tr,
                    style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: muted)),
                const SizedBox(height: 6),
                Text(info.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.3,
                        color: text)),
                const SizedBox(height: 4),
                Row(children: [
                  Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle, color: info.dot)),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(info.meta,
                        style: GoogleFonts.inter(fontSize: 13, color: muted)),
                  ),
                ]),
                if (usage != null) ...[
                  const SizedBox(height: 22),
                  Row(children: [
                    Expanded(
                      child: Text('label.context'.tr,
                          style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: muted)),
                    ),
                    Text('${usage.used} / ${usage.window} tokens',
                        style: GoogleFonts.inter(
                            fontSize: 13,
                            color: warn ? const Color(0xFFFF9500) : muted,
                            fontFeatures: const [
                              FontFeature.tabularFigures()
                            ])),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      value: usage.pct,
                      minHeight: 5,
                      backgroundColor: isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                      color: warn ? const Color(0xFFFF9500) : _appleBlue(ctx),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                      warn
                          ? 'Hampir penuh — pesan lama akan diringkas otomatis '
                              'pada pesan berikutnya.'
                          : 'Pesan lama diringkas otomatis saat context hampir '
                              'penuh, lalu chat lanjut tanpa mulai ulang.',
                      style: GoogleFonts.inter(fontSize: 12.5, color: muted)),
                  if (controller.messages.length > 3) ...[
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 32),
                          foregroundColor: _appleBlue(ctx),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          controller.compactContext(
                              reason: 'kompaksi manual dari menu context');
                        },
                        icon: const Icon(Icons.compress_rounded, size: 16),
                        label: Text('Ringkas sekarang',
                            style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ],
                const SizedBox(height: 24),
                Row(children: [
                  Expanded(
                    child: TonalButton.neutral(ctx, label: 'action.switchModel'.tr,
                        onTap: () {
                      Navigator.pop(ctx);
                      Get.find<HomeController>().openModels();
                    }),
                  ),
                  if (info.canUnload) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: TonalButton.destructive(ctx, label: 'Unload',
                          onTap: () {
                        Navigator.pop(ctx);
                        Get.find<ModelController>().unloadModel();
                      }),
                    ),
                  ],
                ]),
              ],
            );
          }),
        ),
      ),
    );
  }

  // ── Model Loading ──
  Widget _modelLoadingBar(BuildContext context, bool isDark) {
    return Obx(() {
      final inf = Get.find<InferenceService>();
      if (!inf.isLoadingModel.value) return const SizedBox.shrink();
      final pct = (inf.modelLoadProgress.value * 100).round();
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text('Loading model',
                  style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: Theme.of(context).hintColor,
                      fontWeight: FontWeight.w500)),
            ),
            Text('$pct%',
                style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: Theme.of(context).hintColor,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                  value: inf.modelLoadProgress.value,
                  backgroundColor: _sep(context),
                  color: _appleBlue(context),
                  minHeight: 3)),
        ]),
      );
    });
  }

  // ── Empty State ──
  Widget _emptyState(BuildContext context, bool isDark) =>
      const HomeEmptyState();

  // ── Streaming Bubble ──
  Widget _streamBubble(BuildContext context, String text, bool isDark) {
    final attType = controller.streamingAttachmentType.value;
    final isImageGen = controller.imageGenTotal.value > 0;
    final isPdfGen = controller.pdfGenPending.value;
    final isVideoGen = controller.videoGenPending.value;
    final clean = _cleanStream(text).trimLeft();
    final parts = splitThoughtTags(clean);
    final answer = parts.answer.trimLeft();
    final hasText = parts.hasThought || _hasPrintable(answer);

    // Matches ChatBubble's assistant layout: full-width text, no bubble.
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (isImageGen)
          Container(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.82),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _aiBubble(context),
              borderRadius: BorderRadius.circular(16),
            ),
            child: _ImageGenIndicator(controller: controller, isDark: isDark),
          )
        else if (isPdfGen || isVideoGen)
          _MediaPendingShimmer(
            isDark: isDark,
            icon: isVideoGen
                ? Icons.movie_creation_rounded
                : Icons.description_rounded,
            title: isVideoGen ? 'Sedang membuat video…' : 'Sedang membuat file…',
            subtitle: isVideoGen
                ? 'Model sedang menyusun video — harap tunggu sebentar.'
                : 'Model sedang menyusun isi dokumen — harap tunggu sebentar.',
            onCancel: controller.stopGenerating,
          )
        else if (!hasText)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: _typingHint(context, isDark, attachmentType: attType),
          )
        else ...[
          if (parts.hasThought)
            ThoughtDisclosure(
              thought: parts.thought,
              isThinking: parts.isThinking,
              styleSheet: _thoughtMd(context, isDark)),
          if (_hasPrintable(answer))
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                  child: MarkdownBody(
                      data: unwrapUrlCode(answer),
                      selectable: true,
                      styleSheet: _streamMd(context, isDark),
                      extensionSet: piercingExtensionSet,
                      onTapLink: (text, href, title) =>
                          openChatLink(context, href),
                      builders: {
                    'pre': CodeBlockBuilder(
                        Theme.of(context).brightness == Brightness.dark),
                    'math': MathInlineBuilder(),
                  })),
              _BlinkingCursor(color: Theme.of(context).hintColor),
            ]),
          if (kIsWeb && _hasPrintable(answer))
            Builder(builder: (_) {
              final coded = AiCodeParser.parse(answer);
              if (!coded.hasAny) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: AiCodeCard(result: coded),
              );
            }),
        ],
        if (hasText && !isImageGen && !isPdfGen && !isVideoGen)
          Obx(() {
            final inf = Get.find<InferenceService>();
            if (inf.tokensPerSecond.value <= 0) {
              return const SizedBox(height: 28);
            }
            return SizedBox(
              height: 28,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                    '${controller.chatModelDisplayName} · '
                    '${inf.tokensPerSecond.value.toStringAsFixed(1)} tok/s',
                    style: GoogleFonts.inter(
                        fontSize: 12,
                        color:
                            Theme.of(context).hintColor.withValues(alpha: 0.8),
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            );
          }),
      ]),
    );
  }

  Widget _typingHint(BuildContext context, bool isDark,
      {String? attachmentType}) {
    // Antrean server AI: pengguna harus tahu request-nya menunggu, bukan
    // halaman error. `queueStatus` hanya terisi selama request masih antre.
    final queue = Get.find<ChatController>().queueStatus.value;
    String? msg;
    if (queue != null && queue.retrying) {
      // Stream provider terputus → retry otomatis berjalan di background.
      msg = 'Provider connection dropped — reconnecting '
          '(${queue.attempt}/${queue.maxAttempts})…';
    } else if (queue != null && queue.isWaiting) {
      final eta =
          queue.waitMs >= 1000 ? ' • ±${(queue.waitMs / 1000).ceil()} dtk' : '';
      final total = queue.queued > 0 ? queue.queued : queue.position;
      msg = queue.position > 1
          ? 'Antrean ke-${queue.position} dari $total$eta'
          : 'Menunggu giliran server$eta';
    } else {
      msg = attachmentType == 'image'
          ? 'chat.readingImage'.tr
          : attachmentType == 'audio'
              ? 'chat.listeningAudio'.tr
              : 'Memproses prompt…';
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      _TypingDots(isDark: isDark),
      const SizedBox(width: 10),
      Flexible(
          child: Text(msg,
              style: GoogleFonts.inter(
                  fontSize: 12,
                  color: Theme.of(context).hintColor,
                  fontWeight: FontWeight.w400))),
    ]);
  }

  // ── Searching the web indicator ──
  Widget _searchingWebBubble(BuildContext context, bool isDark) {
    // Reasoning dari model sudah selesai lebih dulu — tampilkan dulu dan
    // biarkan user membacanya sebelum indikator pencarian muncul.
    final thought = splitThoughtTags(
      cleanAssistantText(controller.streamingResponse.value),
    ).thought.trimLeft();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (thought.isNotEmpty)
        ThoughtDisclosure(
          thought: thought,
          isThinking: false,
          styleSheet: _thoughtMd(context, isDark),
        ),
      Row(children: [
        _SearchingWebIcon(isDark: isDark),
        const SizedBox(width: 10),
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: _aiBubble(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _TypingDots(isDark: isDark),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                    controller.searchStatus.value.isEmpty
                        ? 'chat.searchingWeb'.tr
                        : controller.searchStatus.value,
                    style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: Theme.of(context).hintColor,
                        fontWeight: FontWeight.w500)),
              ),
            ]),
          ),
        ),
      ]),
      ]),
    );
  }

  // ── Input Bar ──
  Widget _inputBar(BuildContext context, bool isDark) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      color: isDark ? Colors.black : Colors.white,
      child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            // Attachment preview
            Obx(() {
              final name = controller.selectedFileName.value;
              if (name == null) return const SizedBox.shrink();
              return Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: AttachmentPreview(
                    fileName: name,
                    fileType: controller.selectedFileType.value,
                    fileSize: controller.selectedFileSize.value > 0
                        ? controller.selectedFileSize.value
                        : null,
                    imagePath: controller.selectedImagePath.value,
                    imageBase64: controller.selectedImageBase64.value,
                    onRemove: () {
                      controller.clearImage();
                      controller.clearFile();
                    },
                  ));
            }),
            // STT listening indicator
            Obx(() {
              if (!controller.isListening.value) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF3B30).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: const Color(0xFFFF3B30).withValues(alpha: 0.3)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const _PulsingDot(),
                    const SizedBox(width: 8),
                    Text('chat.listeningMic'.tr,
                        style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFFFF3B30),
                            fontWeight: FontWeight.w500)),
                  ]),
                ),
              );
            }),
            Obx(() {
              final settings = Get.find<SettingsController>();
              final localImage = Get.find<LocalImageService>();
              if (settings.inferenceMode.value != 'local' ||
                  !localImage.isModelLoaded.value) {
                return const SizedBox.shrink();
              }
              final steps = settings.imageSteps.value;
              final size = settings.imageGenSize.value;
              final sizeLabel = size == 0 ? 'Auto' : '${size}px';
              final backend = localImage.currentBackend.value;
              final backendLabel = backend == Backend.cpu
                  ? 'CPU'
                  : (backend == Backend.metal
                      ? 'APPLE NPU'
                      : backend.displayName.split(' ').first.toUpperCase());
              final accent = backend == Backend.cpu
                  ? const Color(0xFFFF9500)
                  : const Color(0xFF34C759);
              return Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.24),
                            width: 0.5,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.auto_awesome_rounded,
                                size: 13, color: accent),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'Image gen · $steps ${steps == 1 ? "step" : "steps"} · $sizeLabel · $backendLabel',
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      height: 30,
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(color: _sep(context), width: 0.5),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _StepButton(
                            icon: Icons.remove_rounded,
                            enabled: steps > 1,
                            onTap: () => settings.setImageSteps(steps - 1),
                          ),
                          Text(
                            steps.toString(),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: isDark ? Colors.white : Colors.black,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          _StepButton(
                            icon: Icons.add_rounded,
                            enabled: steps < 20,
                            onTap: () => settings.setImageSteps(steps + 1),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
            Obx(() {
              if (controller.lastBatchImagesBase64.isEmpty) {
                return const SizedBox.shrink();
              }
              return Container(
                margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF34C759).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: const Color(0xFF34C759).withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded,
                        size: 18, color: Color(0xFF34C759)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Batch complete! (${controller.lastBatchImagesBase64.length} images)',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: isDark ? Colors.white : Colors.black),
                      ),
                    ),
                    TextButton(
                      onPressed: () => controller.lastBatchImagesBase64.clear(),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 32),
                        foregroundColor: Theme.of(context).hintColor,
                      ),
                      child: Text('common.dismiss'.tr),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: () => controller.downloadLastBatch(),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF34C759),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        minimumSize: const Size(0, 32),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: Text('common.saveAll'.tr),
                    ),
                  ],
                ),
              );
            }),
            Obx(() {
              if (controller.batchPrompts.isEmpty) {
                return const SizedBox.shrink();
              }
              return Container(
                margin: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _appleBlue(context).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: _appleBlue(context).withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.layers_rounded,
                        size: 18, color: _appleBlue(context)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${controller.batchPrompts.length}/20 batch prompts',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: isDark ? Colors.white : Colors.black),
                      ),
                    ),
                    TextButton(
                      onPressed: () => controller.batchPrompts.clear(),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 32),
                        foregroundColor: Colors.redAccent,
                      ),
                      child: Text('common.clear'.tr),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: controller.isLoading.value
                          ? null
                          : () => controller.generateBatch(),
                      style: FilledButton.styleFrom(
                        backgroundColor: _appleBlue(context),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        minimumSize: const Size(0, 32),
                      ),
                      child: Text('Start Batch'),
                    ),
                  ],
                ),
              );
            }),
            // Composer: one rounded surface holding the field and its actions.
            // Saat context penuh / limit harian tercapai, kolom input diganti
            // panel hitung mundur (context tidak bisa di-reset dari sini).
            Obx(() {
              if (controller.inputBlocked) {
                return _buildBlockedComposer(context, isDark);
              }
              return Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF141416)
                        : const Color(0xFFF5F5F7),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.09)
                            : Colors.black.withValues(alpha: 0.07),
                        width: 0.5),
                  ),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // Attach button (image + file) — shown for cloud & local vision
                        Obx(() {
                          final s = Get.find<SettingsController>();
                          final inf = Get.find<InferenceService>();
                          final isCloud = s.inferenceMode.value == 'cloud';
                          // LiteRT vision models or GGUF models with a vision
                          // projector can take photos.
                          final isLocalVision =
                              s.inferenceMode.value == 'local' &&
                                  inf.isVisionLoaded.value;
                          // Audio files only work with cloud and LiteRT models.
                          final audioOk = isCloud ||
                              (isLocalVision &&
                                  inf.loadedModelRuntime.value == 'litert');
                          // Any local text model can read documents: their text is
                          // extracted and inlined into the prompt.
                          final isLocalText =
                              s.inferenceMode.value == 'local' &&
                                  inf.isModelLoaded.value;
                          if (!isCloud && !isLocalText) {
                            return const SizedBox.shrink();
                          }
                          final mediaOk = isCloud || isLocalVision;
                          return _AttachButton(
                            isDark: isDark,
                            isCloud: isCloud,
                            allowMedia: mediaOk,
                            onCamera: () => controller.pickImage(
                                source: ImageSource.camera),
                            onImage: controller.pickImage,
                            onFile: () =>
                                controller.pickFile(documentsOnly: !audioOk),
                            context: context,
                          );
                        }),
                        // Text field
                        // Same 40px base height as the buttons so a single line sits
                        // centred; taller multi-line input keeps buttons at the bottom.
                        Expanded(child: Obx(() {
                          // Local mode with nothing loaded: the field is disabled
                          // and tapping it goes to Models. Cloud mode is unaffected.
                          final noModel = _localModelMissing();
                          final loadingModel = Get.find<InferenceService>()
                                  .isLoadingModel
                                  .value ||
                              Get.find<LocalImageService>()
                                  .isLoadingModel
                                  .value;
                          return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: noModel && !loadingModel
                                  ? () =>
                                      Get.find<HomeController>().openModels()
                                  : null,
                              child: Container(
                                constraints:
                                    const BoxConstraints(minHeight: 40),
                                alignment: Alignment.centerLeft,
                                child: TextField(
                                  enabled: !noModel,
                                  controller: controller.textController,
                                  focusNode: controller.inputFocus,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  onChanged: (v) =>
                                      controller.inputText.value = v,
                                  maxLines: 5,
                                  minLines: 1,
                                  style: GoogleFonts.inter(
                                      fontSize: 15,
                                      color:
                                          isDark ? Colors.white : Colors.black),
                                  decoration: InputDecoration(
                                    hintText: !noModel
                                        ? 'chat.askAnything'.tr
                                        : loadingModel
                                            ? 'status.loadingModel'.tr
                                            : 'Load a model to start chatting',
                                    hintStyle: GoogleFonts.inter(
                                        fontSize: 15,
                                        color: Theme.of(context).hintColor),
                                    border: InputBorder.none,
                                    enabledBorder: InputBorder.none,
                                    focusedBorder: InputBorder.none,
                                    disabledBorder: InputBorder.none,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    isDense: true,
                                    filled: false,
                                  ),
                                  onSubmitted: (_) => controller.sendMessage(),
                                ),
                              ));
                        })),
                        const SizedBox(width: 6),
                        // Batch add button
                        Obx(() {
                          final settings = Get.find<SettingsController>();
                          final localImage = Get.find<LocalImageService>();
                          if (settings.inferenceMode.value == 'local' &&
                              localImage.isModelLoaded.value &&
                              localImage.currentBackend.value ==
                                  Backend.metal) {
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: GestureDetector(
                                onLongPress: () {
                                  // Testing mode: Populate batch with 15 fresh alternative prompts
                                  final testPrompts = [
                                    "Portrait of a goth girl with dark makeup, realistic photography, 8k",
                                    "Realistic photo of an elf girl in a forest, cinematic lighting",
                                    "A fluffy orange cat sleeping on a sunny couch, photorealistic",
                                    "A handsome man in a sharp suit, realistic portrait, studio lighting",
                                    "A futuristic city street at night, realistic photography",
                                    "A beautiful young woman with freckles, natural sunlight",
                                    "A majestic lion resting in the savanna, highly detailed",
                                    "An old man with a weathered face, realistic portrait, high detail",
                                    "A delicious looking cup of coffee on a wooden table, macro photography",
                                    "A medieval knight holding a sword, realistic cinematic lighting",
                                    "A golden retriever playing fetch, sharp focus, photography",
                                    "A realistic cyberpunk character with neon reflections",
                                    "A vintage muscle car driving down a desert highway, photorealistic",
                                    "A serene mountain lake at sunrise, realistic landscape photography",
                                    "A close-up of a beautiful eye with detailed iris, macro shot"
                                  ];
                                  // Shuffle them before adding
                                  testPrompts.shuffle();
                                  controller.batchPrompts.clear();
                                  controller.batchPrompts.addAll(testPrompts);
                                  showToast('Test mode',
                                      'Added 15 test prompts to the batch.',
                                      tone: ToastTone.success);
                                },
                                onTap: () async {
                                  final text =
                                      controller.textController.text.trim();
                                  if (text.isEmpty) return;
                                  if (controller.batchPrompts.length >= 20) {
                                    showToast('Batch limit',
                                        'You can add up to 20 prompts per batch.',
                                        tone: ToastTone.warning);
                                    return;
                                  }
                                  if (!controller.batchModeAccepted.value) {
                                    final accepted = await confirmSheet(
                                      context,
                                      title: 'Batch generation',
                                      message:
                                          'Generating multiple images back-to-back is demanding. Your device may get warm and use more battery.',
                                      confirmLabel: 'Continue',
                                    );
                                    if (!accepted) return;
                                    controller.acceptBatchMode();
                                  }
                                  controller.batchPrompts.add(text);
                                  controller.textController.clear();
                                  controller.inputText.value = '';
                                },
                                child: Container(
                                  // 3px margins → 40px row height, matching the field.
                                  margin:
                                      const EdgeInsets.symmetric(vertical: 3),
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: _appleBlue(context)
                                        .withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(Icons.add_rounded,
                                      size: 22, color: _appleBlue(context)),
                                ),
                              ),
                            );
                          }
                          return const SizedBox.shrink();
                        }),
                        // Unified mic / send / stop button
                        Obx(() {
                          final loading = controller.isLoading.value;
                          final listening = controller.isListening.value;
                          final noModel = _localModelMissing();
                          final hasContent =
                              controller.inputText.value.isNotEmpty ||
                                  controller.selectedFileName.value != null ||
                                  controller.selectedImagePath.value != null;

                          // Determine state
                          final Color bgColor;
                          final IconData iconData;
                          final VoidCallback? onTap;

                          if (loading) {
                            // AI generating → solid neutral stop
                            bgColor = isDark ? Colors.white : Colors.black;
                            iconData = Icons.stop_rounded;
                            onTap = controller.stopGenerating;
                          } else if (listening) {
                            // STT active → red stop
                            bgColor = const Color(0xFFFF3B30);
                            iconData = Icons.stop_rounded;
                            onTap = controller.toggleListening;
                          } else if (noModel) {
                            // Nothing to talk to: inert, faded mic
                            bgColor = Colors.transparent;
                            iconData = Icons.mic_none_rounded;
                            onTap = null;
                          } else if (hasContent) {
                            // Has text or attachment → blue send
                            bgColor = _appleBlue(context);
                            iconData = Icons.arrow_upward_rounded;
                            onTap = controller.sendMessage;
                          } else {
                            // Empty → bare mic glyph
                            bgColor = Colors.transparent;
                            iconData = Icons.mic_none_rounded;
                            onTap = controller.toggleListening;
                          }

                          return GestureDetector(
                            onTap: onTap,
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeInOut,
                              margin: const EdgeInsets.symmetric(vertical: 3),
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                  color: bgColor, shape: BoxShape.circle),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                transitionBuilder: (child, anim) =>
                                    ScaleTransition(scale: anim, child: child),
                                child: Icon(iconData,
                                    key: ValueKey(iconData),
                                    color: loading
                                        ? (isDark ? Colors.black : Colors.white)
                                        : (listening ||
                                                (hasContent && !noModel))
                                            ? Colors.white
                                            : Theme.of(context)
                                                .hintColor
                                                .withValues(
                                                    alpha: noModel ? 0.4 : 1),
                                    size: 20),
                              ),
                            ),
                          );
                        }),
                      ]));
            }),
          ])),
    );
  }

  /// Panel pengganti kolom chat saat context penuh atau batas RPM
  /// tercapai. Menampilkan hitung mundur reset (00:00 UTC), bukan input biasa.
  Widget _buildBlockedComposer(BuildContext context, bool isDark) {
    final t = AppTokens.of(context);
    final contextFull = controller.contextExhausted.value;
    final accent = contextFull ? t.orange : t.accent;
    final hint = Theme.of(context).hintColor;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141416) : const Color(0xFFF5F5F7),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [
            Icon(
              contextFull
                  ? Icons.hourglass_bottom_rounded
                  : Icons.timer_outlined,
              size: 18,
              color: accent,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                contextFull ? 'Context chat ini penuh' : 'Batas RPM tercapai',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.white : Colors.black,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 4),
          Text(
            contextFull
                ? 'Context tidak bisa di-reset. Mulai chat baru untuk '
                    'melanjutkan percakapan.'
                : 'Chat bisa dilanjutkan otomatis setelah reset RPM.',
            style: GoogleFonts.inter(fontSize: 12, color: hint),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text('Reset dalam',
                style: GoogleFonts.inter(fontSize: 12, color: t.muted)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                controller.resetCountdown.value.isEmpty
                    ? '--:--:--'
                    : controller.resetCountdown.value,
                style: GoogleFonts.firaCode(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: controller.createNewChat,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 32),
                foregroundColor: accent,
              ),
              child: Text('Chat baru'),
            ),
          ]),
        ],
      ),
    );
  }

  /// Local mode with no text or image model loaded (cloud never counts).
  bool _localModelMissing() {
    if (Get.find<SettingsController>().inferenceMode.value != 'local') {
      return false;
    }
    return !Get.find<InferenceService>().isModelLoaded.value &&
        !Get.find<LocalImageService>().isModelLoaded.value;
  }

  // ── Markdown styles ──
  MarkdownStyleSheet _streamMd(BuildContext c, bool isDark) =>
      ChatBubble.answerStyle(c);

  MarkdownStyleSheet _thoughtMd(BuildContext c, bool isDark) {
    final muted = Theme.of(c).hintColor;
    final base = GoogleFonts.inter(fontSize: 13, color: muted, height: 1.4);
    final codeBg = isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA);
    return MarkdownStyleSheet.fromTheme(Theme.of(c)).copyWith(
        p: base,
        strong: base.copyWith(fontWeight: FontWeight.w600),
        em: base.copyWith(fontStyle: FontStyle.italic),
        listBullet: base,
        code: GoogleFonts.firaCode(
            fontSize: 11, color: muted, backgroundColor: codeBg),
        codeblockDecoration: BoxDecoration(
            color: codeBg, borderRadius: BorderRadius.circular(10)));
  }

  // ── Helpers ──
  String _cleanStream(String t) => cleanAssistantText(t)
      .replaceAll(
          RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F-\u009F]'), '')
      .replaceAll(RegExp(r'[\u200B-\u200D\uFEFF]'), '')
      .replaceAll('\uFFFD', '');

  bool _hasPrintable(String t) {
    for (final r in t.runes) {
      if (r > 32 &&
          r != 0x7F &&
          r != 0x200B &&
          r != 0x200C &&
          r != 0x200D &&
          r != 0xFEFF &&
          r != 0xFFFD) {
        return true;
      }
    }
    return false;
  }

}

// ── Attach Button ──
class _AttachButton extends StatelessWidget {
  final bool isDark;
  final bool isCloud;

  /// Photos/camera need a vision-capable model; documents work everywhere.
  final bool allowMedia;
  final VoidCallback onCamera;
  final VoidCallback onImage;
  final VoidCallback onFile;
  final BuildContext context;

  const _AttachButton({
    required this.isDark,
    required this.isCloud,
    required this.allowMedia,
    required this.onCamera,
    required this.onImage,
    required this.onFile,
    required this.context,
  });

  @override
  Widget build(BuildContext buildContext) {
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _showMenu(buildContext),
        child: SizedBox(
          width: 36,
          height: 40,
          child: Icon(Icons.add_rounded,
              color: Theme.of(buildContext)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.7),
              size: 24),
        ),
      ),
    );
  }

  /// Popover anchored above the + button, growing out of it.
  void _showMenu(BuildContext ctx) {
    Haptics.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    final box = ctx.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.of(ctx).size;
    final dark = Theme.of(ctx).brightness == Brightness.dark;

    final items = [
      if (allowMedia) ...[
        (
          icon: Icons.photo_camera_outlined,
          label: 'chat.camera'.tr,
          enabled: allowMedia,
          onTap: onCamera,
        ),
        (
          icon: Icons.photo_outlined,
          label: 'chat.photos'.tr,
          enabled: allowMedia,
          onTap: onImage,
        ),
      ] else ...[
        (
          icon: Icons.photo_camera_outlined,
          label: 'Camera (butuh model vision)',
          enabled: false,
          onTap: onCamera,
        ),
        (
          icon: Icons.photo_outlined,
          label: 'Photos (butuh model vision)',
          enabled: false,
          onTap: onImage,
        ),
      ],
      (
        icon: Icons.attach_file_rounded,
        label: 'chat.files'.tr,
        enabled: true,
        onTap: onFile,
      ),
    ];

    showGeneralDialog(
      context: ctx,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: dark ? 0.35 : 0.12),
      transitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (dialogCtx, _, __) {
        final fg = dark ? Colors.white : const Color(0xFF0B0B0C);
        final muted = dark ? const Color(0xFF8E8E93) : const Color(0xFF6E6E73);
        return Stack(children: [
          Positioned(
            left: origin.dx - 6,
            bottom: screen.height - origin.dy + 10,
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 236,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: dark ? const Color(0xFF242427) : Colors.white,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                      width: 0.5),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.5 : 0.12),
                      blurRadius: 32,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final it in items)
                    Opacity(
                      opacity: it.enabled ? 1 : 0.4,
                      child: InkWell(
                        onTap: it.enabled
                            ? () {
                                Navigator.pop(dialogCtx);
                                it.onTap();
                              }
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 6),
                          child: Row(children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: dark
                                    ? Colors.white.withValues(alpha: 0.08)
                                    : Colors.black.withValues(alpha: 0.05),
                              ),
                              child: Icon(it.icon, size: 21, color: fg),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(it.label,
                                        style: GoogleFonts.inter(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: -0.2,
                                            color: fg)),
                                    if (!it.enabled)
                                      Text('chat.needsVision'.tr,
                                          style: GoogleFonts.inter(
                                              fontSize: 12, color: muted)),
                                  ]),
                            ),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ]);
      },
      transitionBuilder: (_, anim, __, child) {
        final curved =
            CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.0).animate(curved),
            alignment: Alignment(-1 + 2 * (origin.dx / screen.width),
                -1 + 2 * (origin.dy / screen.height)),
            child: child,
          ),
        );
      },
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _scale = Tween<double>(begin: 0.7, end: 1.3)
        .animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scale,
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
            color: Color(0xFFFF3B30), shape: BoxShape.circle),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _StepButton({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = enabled
        ? _appleBlue(context)
        : Theme.of(context).hintColor.withValues(alpha: 0.35);
    return GestureDetector(
      onTap: enabled ? onTap : null,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 30,
        height: 30,
        child: Icon(icon, size: 16, color: color),
      ),
    );
  }
}

// ── Image Generation Indicator ──
class _ImageGenIndicator extends StatefulWidget {
  final ChatController controller;
  final bool isDark;
  const _ImageGenIndicator({required this.controller, required this.isDark});

  @override
  State<_ImageGenIndicator> createState() => _ImageGenIndicatorState();
}

class _ImageGenIndicatorState extends State<_ImageGenIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late Timer _timer;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      final start = widget.controller.imageGenStartTime.value;
      if (start != null) {
        setState(() {
          _elapsedSeconds = DateTime.now().difference(start).inSeconds;
        });
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _c.dispose();
    super.dispose();
  }

  String _fmtEta(int seconds) {
    if (seconds <= 0) return '';
    if (seconds < 60) return '~$seconds s remaining';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return s > 0 ? '~$m m $s s remaining' : '~$m m remaining';
  }

  String _fmtElapsed(int seconds) {
    if (seconds < 60) return '${seconds}s';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return s > 0 ? '${m}m ${s}s' : '${m}m';
  }

  Widget _backendChip(BuildContext context) {
    final localImage = Get.find<LocalImageService>();
    final backend = localImage.currentBackend.value;
    final isCpu = backend == Backend.cpu;
    final color = isCpu
        ? const Color(0xFFFF9500) // Orange for CPU
        : const Color(0xFF34C759); // Green for GPU
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 0.5),
      ),
      child: Text(
        isCpu
            ? 'CPU · Slow'
            : backend == Backend.metal
                ? 'APPLE NPU'
                : backend.displayName.split(' ').first.toUpperCase(),
        style: GoogleFonts.inter(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        return Obx(() {
          final step = widget.controller.imageGenStep.value;
          final total = widget.controller.imageGenTotal.value;
          final eta = widget.controller.imageGenEstimatedSecs.value;
          final decoding = widget.controller.imageGenDecoding.value;
          final indeterminate = widget.controller.imageGenIndeterminate.value;
          final hasProgress = total > 0;
          final pct = hasProgress ? (step / total).clamp(0.0, 1.0) : 0.0;
          final isDone = decoding ||
              (!indeterminate && hasProgress && step >= total);

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Animasi kilau (shimmer) selama gambar sedang dibuat.
              _shimmerImage(context),
              const SizedBox(height: 12),
              Text(
                isDone ? 'Image selesai di-generate' : 'Sedang generate image…',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: Theme.of(context).hintColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (indeterminate || !hasProgress) ...[
                const SizedBox(height: 8),
                Text(
                  isDone
                      ? 'Mengirim gambar ke chat…'
                      : 'Model sedang menyusun gambar — '
                          'harap tunggu sebentar.',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    height: 1.4,
                    color: Theme.of(context).hintColor
                        .withValues(alpha: 0.65),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Elapsed: ${_fmtElapsed(_elapsedSeconds)}',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    color: Theme.of(context).hintColor
                        .withValues(alpha: 0.45),
                  ),
                ),
                const SizedBox(height: 10),
                _cancelButton(context),
              ] else ...[
                const SizedBox(height: 10),
                // Progress bar (pulse at 100% during decode)
                Container(
                  width: 160,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (widget.isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: isDone ? 1.0 : pct,
                    child: Container(
                      decoration: BoxDecoration(
                        color: _appleBlue(context),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                // Percentage + steps / decoding message
                Text(
                  isDone
                      ? 'VAE decode in progress…'
                      : '${(pct * 100).toStringAsFixed(0)}% · Step $step of $total',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: Theme.of(context).hintColor.withValues(alpha: 0.6),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                // Backend badge
                const SizedBox(height: 5),
                _backendChip(context),
                // Elapsed time
                const SizedBox(height: 3),
                Text(
                  'Elapsed: ${_fmtElapsed(_elapsedSeconds)}',
                  style: GoogleFonts.inter(
                    fontSize: 10,
                    color: Theme.of(context).hintColor.withValues(alpha: 0.45),
                  ),
                ),
                // ETA (only if we have a real estimate and not done)
                if (eta > 0 && step >= 2 && !isDone) ...[
                  const SizedBox(height: 3),
                  Text(
                    _fmtEta(eta),
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      color:
                          Theme.of(context).hintColor.withValues(alpha: 0.45),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _cancelButton(context),
              ],
            ],
          );
        });
      },
    );
  }

  /// Kotak shimmer (kilau bergerak) selama generate image — bintang Gemini:
  /// berputar + berdenyut, dengan bintang-bintang kecil mengorbit.
  Widget _shimmerImage(BuildContext context) {
    final base = widget.isDark ? Colors.white : Colors.black;
    final accent = _appleBlue(context);
    final t = _c.value;
    const edge = 0.30;
    return Container(
      width: 220,
      height: 92,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: accent.withValues(alpha: 0.35),
          width: 0.8,
        ),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            base.withValues(alpha: 0.04),
            accent.withValues(alpha: 0.30),
            base.withValues(alpha: 0.04),
          ],
          stops: [
            (edge - t * edge).clamp(0.0, 1.0),
            0.5,
            (1 - edge + t * edge).clamp(0.0, 1.0),
          ],
        ),
      ),
      child: Center(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final angle = t * 2 * math.pi;
            final pulse = 1 + 0.15 * math.sin(t * 2 * math.pi);
            return Stack(
              alignment: Alignment.center,
              children: [
                // Bintang-bintang kecil mengorbit mengelilingi bintang besar.
                for (var i = 0; i < 3; i++)
                  Transform.translate(
                    offset: Offset(
                      math.cos(angle + i * (2 * math.pi / 3)) * 52,
                      math.sin(angle + i * (2 * math.pi / 3)) * 22,
                    ),
                    child: Opacity(
                      opacity: 0.35 + 0.6 * (0.5 + 0.5 * math.sin(angle + i * 2.1)),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 11,
                        color: accent.withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                // Bintang utama: berputar penuh + berdenyut. Tanpa ShaderMask
                // (mask memakai shader → crash saat bounds mengecil ke 0).
                Transform.rotate(
                  angle: angle,
                  child: Transform.scale(
                    scale: pulse,
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      size: 38,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _cancelButton(BuildContext context) {
    return GestureDetector(
      onTap: widget.controller.stopGenerating,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFFFF3B30).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.stop_rounded,
                size: 12, color: Color(0xFFFF3B30)),
            const SizedBox(width: 4),
            Text(
              'common.cancel'.tr,
              style: GoogleFonts.inter(
                fontSize: 11,
                color: const Color(0xFFFF3B30),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Media Pending Shimmer (PDF / video) ──
/// Animasi "sedang membuat file/video…" bergaya Gemini: shimmer menyapu
/// kotak dengan sparkle, plus waktu berjalan dan tombol Cancel.
class _MediaPendingShimmer extends StatefulWidget {
  final bool isDark;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onCancel;

  const _MediaPendingShimmer({
    required this.isDark,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onCancel,
  });

  @override
  State<_MediaPendingShimmer> createState() => _MediaPendingShimmerState();
}

class _MediaPendingShimmerState extends State<_MediaPendingShimmer>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  late Timer _timer;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _appleBlue(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        final angle = t * 2 * math.pi;
        final pulse = 1 + 0.15 * math.sin(t * 2 * math.pi);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Kotak shimmer + sparkle (bintang berputar).
            Container(
              width: 220,
              height: 92,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: accent.withValues(alpha: 0.35),
                  width: 0.8,
                ),
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    (widget.isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.04),
                    accent.withValues(alpha: 0.30),
                    (widget.isDark ? Colors.white : Colors.black)
                        .withValues(alpha: 0.04),
                  ],
                  stops: [
                    (0.3 - t * 0.3).clamp(0.0, 1.0),
                    0.5,
                    (0.7 + t * 0.3).clamp(0.0, 1.0),
                  ],
                ),
              ),
              child: Center(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    for (var i = 0; i < 3; i++)
                      Transform.translate(
                        offset: Offset(
                          math.cos(angle + i * (2 * math.pi / 3)) * 52,
                          math.sin(angle + i * (2 * math.pi / 3)) * 22,
                        ),
                        child: Opacity(
                          opacity: 0.35 +
                              0.6 * (0.5 + 0.5 * math.sin(angle + i * 2.1)),
                          child: Icon(
                            Icons.auto_awesome_rounded,
                            size: 11,
                            color: accent.withValues(alpha: 0.9),
                          ),
                        ),
                      ),
                    Transform.rotate(
                      angle: angle,
                      child: Transform.scale(
                        scale: pulse,
                        child: Icon(
                          widget.icon,
                          size: 36,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              widget.title,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).hintColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.subtitle,
              style: GoogleFonts.inter(
                fontSize: 11,
                height: 1.4,
                color: Theme.of(context).hintColor.withValues(alpha: 0.65),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Elapsed: ${_elapsedSeconds}s',
              style: GoogleFonts.inter(
                fontSize: 10,
                color: Theme.of(context).hintColor.withValues(alpha: 0.45),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: widget.onCancel,
              child: Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF3B30).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.stop_rounded,
                        size: 12, color: Color(0xFFFF3B30)),
                    const SizedBox(width: 4),
                    Text(
                      'common.cancel'.tr,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFFFF3B30),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ── Typing Dots ──
class _TypingDots extends StatefulWidget {
  final bool isDark;
  const _TypingDots({required this.isDark});
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          return Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (i) {
                final t = ((_c.value - i * 0.2) % 1.0).clamp(0.0, 1.0);
                final pulse = math.sin(t * math.pi).clamp(0.0, 1.0);
                return Padding(
                    padding: EdgeInsets.only(right: i < 2 ? 5 : 0),
                    child: Opacity(
                        opacity: 0.25 + 0.75 * pulse,
                        child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: widget.isDark
                                    ? Colors.white.withValues(alpha: 0.6)
                                    : Colors.black.withValues(alpha: 0.35)))));
              }));
        });
  }
}

// ── Searching the web (globe sweep) ──
class _SearchingWebIcon extends StatefulWidget {
  final bool isDark;
  const _SearchingWebIcon({required this.isDark});
  @override
  State<_SearchingWebIcon> createState() => _SearchingWebIconState();
}

class _SearchingWebIconState extends State<_SearchingWebIcon>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1400))
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = _appleBlue(context);
    return SizedBox(
      width: 38,
      height: 38,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          final v = _c.value;
          return Stack(alignment: Alignment.center, children: [
            Transform.rotate(
              angle: v * 6.28318530718,
              child: SizedBox(
                width: 34,
                height: 34,
                child: CustomPaint(
                  painter: _SweepRingPainter(accent: accent),
                ),
              ),
            ),
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: 0.16),
              ),
              child: Icon(Icons.travel_explore_rounded,
                  size: 12, color: accent),
            ),
          ]);
        },
      ),
    );
  }
}

class _SweepRingPainter extends CustomPainter {
  _SweepRingPainter({required this.accent});
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = accent
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final rect =
        Rect.fromLTWH(1.2, 1.2, size.width - 2.4, size.height - 2.4);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 1.4, false, paint);
  }

  @override
  bool shouldRepaint(covariant _SweepRingPainter oldDelegate) => true;
}

// ── Blinking Cursor ──
class _BlinkingCursor extends StatefulWidget {
  final Color color;
  const _BlinkingCursor({required this.color});
  @override
  State<_BlinkingCursor> createState() => _BlinkingCursorState();
}

class _BlinkingCursorState extends State<_BlinkingCursor>
    with SingleTickerProviderStateMixin {
  late AnimationController _c;
  @override
  void initState() {
    super.initState();
    _c = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Opacity(
            opacity: _c.value,
            child: Container(
                width: 2,
                height: 16,
                margin: const EdgeInsets.only(left: 2, bottom: 2),
                decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(1)))));
  }
}
