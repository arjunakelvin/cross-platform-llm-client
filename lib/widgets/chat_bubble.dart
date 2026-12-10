import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/chat_message.dart';
import '../services/context_window.dart';
import '../services/pdf_exporter.dart';
import '../services/svg_extract.dart';
import '../utils/thought_parser.dart';
import '../utils/assistant_text_cleanup.dart';
import '../utils/chat_links.dart';
import 'attachment_preview.dart';
import 'chat_video_card.dart';
import 'svg_card.dart';
import 'image_viewer.dart';
import '../core/haptics.dart';
import '../core/api_origin.dart';
import 'thought_disclosure.dart';
import '../utils/math_syntax.dart';
import '../widgets/math_builder.dart';
import '../widgets/code_block.dart';
import '../widgets/web/ai_code_card.dart';
import '../utils/ai_code_parser.dart';

class ChatBubble extends StatefulWidget {
  final ChatMessage message;

  const ChatBubble({super.key, required this.message});

  @override
  State<ChatBubble> createState() => _ChatBubbleState();

  /// Style jawaban (markdown) — dipakai juga oleh sheet lain (mis. Update
  /// sheet & workspace view) dengan gaya yang sama.
  static MarkdownStyleSheet answerStyle(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = Theme.of(context).colorScheme.onSurface;
    final muted = Theme.of(context).hintColor;
    final base = GoogleFonts.inter(
        fontSize: 15.5, color: color, height: 1.6, letterSpacing: -0.1);
    final codeBlockBg =
        isDark ? const Color(0xFF161618) : const Color(0xFFF3F3F5);

    return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: base,
      a: base.copyWith(
        color: Theme.of(context).colorScheme.primary,
        decoration: TextDecoration.underline,
        decorationColor:
            Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
      ),
      strong: base.copyWith(fontWeight: FontWeight.w600),
      em: base.copyWith(fontStyle: FontStyle.italic),
      listBullet: base,
      code: GoogleFonts.firaCode(
        fontSize: 13,
        color: color,
        backgroundColor: codeBlockBg,
      ),
      codeblockDecoration: const BoxDecoration(color: Colors.transparent),
      codeblockPadding: EdgeInsets.zero,
      h1: base.copyWith(fontSize: 22, fontWeight: FontWeight.w700, height: 1.3),
      h2: base.copyWith(fontSize: 19, fontWeight: FontWeight.w700, height: 1.3),
      h3: base.copyWith(
          fontSize: 17, fontWeight: FontWeight.w600, height: 1.35),
      pPadding: const EdgeInsets.only(bottom: 2),
      blockquote: base.copyWith(color: muted),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.15)
                : Colors.black.withValues(alpha: 0.15),
            width: 3,
          ),
        ),
      ),
      blockquotePadding: const EdgeInsets.only(left: 14, top: 2, bottom: 2),
    );
  }
}

class _ChatBubbleState extends State<ChatBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
    // Mulai setelah frame pertama selesai supaya opacity/translate tidak
    // dipaint sebelum layout beres.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  ChatMessage get message => widget.message;

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final isUser = message.role == 'user';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Penanda kompaksi context → tampilkan sebagai kartu ringkasan, bukan
    // bubble chat biasa (system prompt tidak pernah ditampilkan).
    if (message.role == 'system' &&
        message.content.startsWith(contextCompactMarker)) {
      return _buildCompactedCard(context, isDark,
          message.content.substring(contextCompactMarker.length).trim());
    }

    // Premium Generated Image Card (Assistant only)
    if (!isUser && message.decodedImageBytes != null) {
      return _buildGeneratedImageCard(context, isDark);
    }

    // Premium Generated Video Card (Assistant only)
    final videoSource = message.videoBase64?.trim();
    if (!isUser && videoSource != null && videoSource.isNotEmpty) {
      return _buildGeneratedVideoCard(context, isDark, videoSource);
    }

    final visibleContent = message.fileName == null
        ? unwrapUrlCode(message.content)
        : unwrapUrlCode(message.content.split('\n\nAttached file:').first);

    if (isUser) return _buildUser(context, isDark, visibleContent);

    final thoughtParts = splitThoughtTags(_cleanAssistantText(visibleContent));
    final answerContent = thoughtParts.answer.trim();
    return _buildAssistant(context, isDark, thoughtParts, answerContent);
  }

  // ── Session compacted card (hasil ringkasan context) ──
  Widget _buildCompactedCard(BuildContext context, bool isDark, String summary) {
    final muted = Theme.of(context).hintColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.compress_rounded, size: 15, color: muted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Session compacted',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: muted,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.black.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.07),
                width: 0.7,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Percakapan lama diringkas agar context kembali lega. '
                  'Ringkasan ini ikut dipakai model pada pesan berikutnya.',
                  style: GoogleFonts.inter(
                      fontSize: 12.5, height: 1.45, color: muted),
                ),
                if (summary.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(top: 4),
                      dense: true,
                      title: Text(
                        'Lihat ringkasan',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SelectableText(
                            summary,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              height: 1.5,
                              color: muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── User: compact neutral bubble on the right ──
  Widget _buildUser(BuildContext context, bool isDark, String text) {
    final maxW = MediaQuery.of(context).size.width * 0.8;
    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 14, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (message.decodedImageBytes != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: GestureDetector(
              onTap: () => ImageViewer.show(context, message.imageBase64!),
              child: ConstrainedBox(
                constraints:
                    BoxConstraints(maxWidth: maxW * 0.7, maxHeight: 260),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.memory(
                    message.decodedImageBytes!,
                    gaplessPlayback: true,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      width: 160,
                      height: 120,
                      color: _userFill(isDark),
                      child: const Center(
                          child: Icon(Icons.broken_image_rounded, size: 24)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (message.fileName != null && message.decodedImageBytes == null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxW),
              child: AttachmentPreview(
                fileName: message.fileName!,
                fileType: message.fileType,
                fileSize: message.fileSize,
                imageBase64: message.imageBase64,
                imagePath: message.imagePath,
                compact: true,
              ),
            ),
          ),
        if (text.trim().isNotEmpty)
          Container(
            constraints: BoxConstraints(maxWidth: maxW),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: _userFill(isDark),
              borderRadius: BorderRadius.circular(20),
            ),
            child: SelectableText(
              text,
              style: GoogleFonts.inter(
                fontSize: 15.5,
                height: 1.45,
                letterSpacing: -0.1,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
      ]),
    );
  }

  Widget _buildGeneratedVideoCard(BuildContext context, bool isDark, String source) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ChatVideoCard(source: source, isDark: isDark),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.movie_creation_rounded,
                  size: 12, color: Color(0xFF0A84FF)),
              const SizedBox(width: 4),
              Text(
                'Generated by AI',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  color: Theme.of(context).hintColor.withValues(alpha: 0.7),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Assistant: full-width text, no bubble, quiet actions underneath ──
  Widget _buildAssistant(BuildContext context, bool isDark,
      ThoughtParts thoughtParts, String answerContent) {
    final muted = Theme.of(context).hintColor;
    final sources = message.webSources ?? const <WebCitation>[];
    final citedAnswer = attachCitationLinks(
      answerContent,
      sources.map((s) => s.url).toList(growable: false),
    );
    final usedModel = message.usedModel?.trim() ?? '';
    final aiCode = (kIsWeb && answerContent.isNotEmpty)
        ? AiCodeParser.parse(answerContent)
        : const AiCodeResult();
    final meta = <String>[
      if (usedModel.isNotEmpty) '• $usedModel',
      if (message.responseDurationMs != null &&
          message.responseDurationMs! > 0)
        _formatDuration(message.responseDurationMs!),
      if (message.tokensPerSec != null && message.tokensPerSec! > 0)
        '${message.tokensPerSec!.toStringAsFixed(1)} tok/s',
      if (message.imageGenDurationMs != null && message.imageGenDurationMs! > 0)
        _formatGenTime(message.imageGenDurationMs!),
    ];
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, child) => Opacity(
        opacity: _anim.value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - _anim.value)),
          child: child,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (thoughtParts.hasThought)
            ThoughtDisclosure(
              thought: thoughtParts.thought,
              durationSeconds: message.thoughtDurationSeconds,
              styleSheet: _thoughtMarkdownStyle(context),
            ),
          if (answerContent.isNotEmpty) ...[
            MarkdownBody(
              data: unwrapUrlCode(citedAnswer),
              selectable: true,
              styleSheet: ChatBubble.answerStyle(context),
              extensionSet: piercingExtensionSet,
              onTapLink: (text, href, title) => openChatLink(context, href),
              builders: {
                'pre': CodeBlockBuilder(isDark),
                'math': MathInlineBuilder(),
              },
            ),
            // Model teks yang menulis SVG: render jadi ilustrasi di chat.
            Builder(builder: (_) {
              final svg = extractSvg(answerContent);
              if (svg == null) return const SizedBox.shrink();
              return SvgCard(svgCode: svg, isDark: isDark);
            }),
          ],
          if (aiCode.hasAny) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: AiCodeCard(result: aiCode),
            ),
          ],
          if (sources.isNotEmpty) ...[
            const SizedBox(height: 10),
            _WebSourcesRow(sources: sources, isDark: isDark),
          ],
          if (message.fileType == 'pdf' && message.fileName != null) ...[
            const SizedBox(height: 10),
            _PdfDocumentCard(
              fileName: message.fileName!,
              answer: message.pdfSource ?? message.content,
            ),
          ],
          if (message.fileName != null && message.fileType != 'pdf') ...[
            const SizedBox(height: 10),
            AttachmentPreview(
              fileName: message.fileName!,
              fileType: message.fileType,
              fileSize: message.fileSize,
              imageBase64: message.imageBase64,
              imagePath: message.imagePath,
              compact: true,
            ),
          ],
          const SizedBox(height: 4),
          // Nudge left so the copy glyph lines up with the text edge.
          Transform.translate(
              offset: const Offset(-6, 0),
              child: Row(children: [
                if (answerContent.isNotEmpty) ...[
                  _CopyButton(
                      text: message.pdfSource ?? answerContent,
                      color: muted),
                  _PdfButton(
                      text: message.pdfSource ?? answerContent,
                      color: muted),
                ],
                if (meta.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(meta.join(' · '),
                      style: GoogleFonts.inter(
                          fontSize: 12,
                          color: muted.withValues(alpha: 0.8),
                          fontFeatures: const [FontFeature.tabularFigures()])),
                ],
              ])),
        ]),
      ),
    );
  }

  static Color _userFill(bool isDark) =>
      isDark ? const Color(0xFF1E1E21) : const Color(0xFFF0F0F2);

  /// Answer text style — shared with the streaming reply so text doesn't
  /// shift when generation finishes.
  MarkdownStyleSheet _thoughtMarkdownStyle(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    final base = GoogleFonts.inter(fontSize: 13, color: muted, height: 1.4);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: base,
      a: base.copyWith(
        color: Theme.of(context).colorScheme.primary,
        decoration: TextDecoration.underline,
      ),
      strong: base.copyWith(fontWeight: FontWeight.w600),
      em: base.copyWith(fontStyle: FontStyle.italic),
      listBullet: base,
      code: GoogleFonts.firaCode(
        fontSize: 11,
        color: muted,
        backgroundColor:
            isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
      ),
      codeblockDecoration: BoxDecoration(
        color: isDark ? const Color(0xFF2C2C2E) : const Color(0xFFE5E5EA),
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }

  String _formatGenTime(int ms) {
    if (ms < 1000) return '${ms}ms';
    if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)}s';
    final m = ms ~/ 60000;
    final s = (ms % 60000) ~/ 1000;
    return s > 0 ? '${m}m ${s}s' : '${m}m';
  }

  /// Durasi jawaban (kirim → selesai), format ringkas: "3.2s" / "1m 5s".
  String _formatDuration(int ms) {
    if (ms < 1000) return '<1s';
    if (ms < 60000) return '${(ms / 1000).toStringAsFixed(1)}s';
    final m = ms ~/ 60000;
    final s = (ms % 60000) ~/ 1000;
    return s > 0 ? '${m}m ${s}s' : '${m}m';
  }

  String _cleanAssistantText(String text) => cleanAssistantText(text);

  Widget _buildGeneratedImageCard(BuildContext context, bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GestureDetector(
          onTap: () => ImageViewer.show(context, message.imageBase64!),
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.06),
                width: 0.5,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(19),
              child: Stack(
                children: [
                  Image.memory(
                    message.decodedImageBytes!,
                    width: double.infinity,
                    gaplessPlayback: true,
                    errorBuilder: (_, __, ___) => Container(
                      height: 150,
                      color: isDark
                          ? const Color(0xFF1C1C1E)
                          : const Color(0xFFF2F2F7),
                      child: const Center(
                          child: Icon(Icons.broken_image_rounded, size: 28)),
                    ),
                  ),
                  // Time elapsed overlay
                  if (message.imageGenDurationMs != null &&
                      message.imageGenDurationMs! > 0)
                    Positioned(
                      bottom: 10,
                      right: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 0.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.2),
                              blurRadius: 4,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.timer_outlined,
                                size: 10, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              _formatGenTime(message.imageGenDurationMs!),
                              style: GoogleFonts.inter(
                                  fontSize: 10,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Sumber web yang dipakai model — chip tautan bergaya Gemini.
class _WebSourcesRow extends StatelessWidget {
  const _WebSourcesRow({
    required this.sources,
    required this.isDark,
  });

  final List<WebCitation> sources;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            Icon(Icons.travel_explore_rounded,
                size: 14, color: muted.withValues(alpha: 0.9)),
            const SizedBox(width: 5),
            Text(
              'Sumber dari web',
              style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: muted,
                  fontWeight: FontWeight.w600),
            ),
          ]),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final source in sources) ...[
                _SourceChip(source: source, isDark: isDark),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Favicon asli situs: coba Google, lalu DuckDuckGo, terakhir inisial
/// domain — jadi tidak pernah tampil ikon globe generik yang polos.
class _SiteFavicon extends StatelessWidget {
  const _SiteFavicon({required this.domain, required this.color});

  final String domain;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final host = domain.replaceFirst(RegExp(r'^www\.'), '');
    final encoded = Uri.encodeComponent(host);
    return SizedBox(
      width: 14,
      height: 14,
      child: Image.network(
        '${resolveApiOrigin()}/api/favicon?domain=$encoded',
        width: 14,
        height: 14,
        errorBuilder: (_, __, ___) => Image.network(
          'https://www.google.com/s2/favicons?domain=$encoded&sz=32',
          width: 14,
          height: 14,
          errorBuilder: (_, __, ___) => Container(
            width: 14,
            height: 14,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Text(
              host.isEmpty ? '?' : host.substring(0, 1).toUpperCase(),
              style: TextStyle(
                  fontSize: 9, fontWeight: FontWeight.w800, color: color),
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.source, required this.isDark});

  final WebCitation source;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final border = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.10);
    final label = sourceDomain(source.url);
    return Tooltip(
      message: source.title.isEmpty ? label : source.title,
      child: InkWell(
      onTap: () => openChatLink(context, source.url),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.6),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.025),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          // Favicon asli domain sumber (bukan ikon generik polos).
          _SiteFavicon(domain: label, color: primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label.isEmpty ? source.title : label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: Theme.of(context).colorScheme.onSurface
                    .withValues(alpha: 0.85),
              ),
            ),
          ),
          const SizedBox(width: 3),
          Icon(Icons.open_in_new_rounded, size: 11, color: primary),
        ]),
      ),
      ),
    );
  }
}

class _CopyButton extends StatefulWidget {
  final String text;
  final Color color;
  const _CopyButton({required this.text, required this.color});

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

/// Tombol unduh PDF (hanya web/desktop/mobile native).
class _PdfButton extends StatefulWidget {
  final String text;
  final Color color;
  const _PdfButton({required this.text, required this.color});

  @override
  State<_PdfButton> createState() => _PdfButtonState();
}

class _PdfButtonState extends State<_PdfButton> {
  bool _saving = false;

  Future<void> _download() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await shareAssistantAsPdf(widget.text);
      Haptics.lightImpact();
    } catch (_) {
      // Abaikan — UI tidak wajib tampil error.
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Unduh sebagai PDF',
      child: InkResponse(
        onTap: _download,
        radius: 18,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(
            Icons.picture_as_pdf_outlined,
            size: 16,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

/// Kartu dokumen PDF untuk jawaban AI yang otomatis dijadikan berkas.
class _PdfDocumentCard extends StatefulWidget {
  final String fileName;
  final String answer;
  const _PdfDocumentCard({required this.fileName, required this.answer});

  @override
  State<_PdfDocumentCard> createState() => _PdfDocumentCardState();
}

class _PdfDocumentCardState extends State<_PdfDocumentCard> {
  bool _saving = false;

  Future<void> _download() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await downloadAssistantAsPdf(widget.answer, filename: widget.fileName);
      Haptics.lightImpact();
    } catch (_) {
      // Abaikan — kartu tetap bisa ditekan ulang.
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final muted = theme.hintColor;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: accent.withValues(alpha: 0.28)),
        ),
        child: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFE5484D).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.picture_as_pdf_rounded,
                color: Color(0xFFE5484D), size: 21),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _saving
                      ? 'Menyiapkan berkas PDF…'
                      : 'Dokumen PDF · siap diunduh',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 11.5, color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: _saving ? null : _download,
            style: TextButton.styleFrom(
              foregroundColor: accent,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: _saving
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Row(children: [
                    Icon(Icons.download_rounded, size: 16),
                    SizedBox(width: 4),
                    Text('Unduh'),
                  ]),
          ),
        ]),
      ),
    );
  }
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    Haptics.lightImpact();
    if (!mounted) return;
    setState(() => _copied = true);
    await Future.delayed(const Duration(milliseconds: 1400));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Copy',
      child: InkResponse(
        onTap: _copy,
        radius: 18,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: Icon(
              _copied ? Icons.check_rounded : Icons.content_copy_rounded,
              key: ValueKey(_copied),
              size: 16,
              color: widget.color,
            ),
          ),
        ),
      ),
    );
  }
}
