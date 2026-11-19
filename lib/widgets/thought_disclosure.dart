import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';

/// Kartu thought — aman dipaint (tanpa shader/gradient/MaskFilter).
///
/// Dua mode:
/// 1. `isThinking: true` — baris "Thinking…" berdenyut dengan ikon sparkle
///    warna-warni (ala Gemini); ketuk untuk membuka/menutup isi reasoning.
///    Selama berpikir isi tampil live (auto-scroll) seperti AI lain.
/// 2. `isThinking: false` — baris ringkas "Thought for N dtk" bola lampu;
///    ketuk untuk membuka isi thought (Markdown) dengan AnimatedSize.
class ThoughtDisclosure extends StatefulWidget {
  final String thought;
  final bool isThinking;
  final int? durationSeconds;
  final MarkdownStyleSheet styleSheet;

  const ThoughtDisclosure({
    super.key,
    required this.thought,
    required this.styleSheet,
    this.isThinking = false,
    this.durationSeconds,
  });

  @override
  State<ThoughtDisclosure> createState() => _ThoughtDisclosureState();
}

class _ThoughtDisclosureState extends State<ThoughtDisclosure>
    with SingleTickerProviderStateMixin {
  Timer? _timer;
  int _liveSeconds = 0;
  late bool _expanded;
  late final AnimationController _pulse;
  final ScrollController _thoughtScroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Saat masih berpikir bubble langsung terbuka; setelah selesai tertutup.
    _expanded = widget.isThinking;
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    _pulse.repeat(reverse: true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.isThinking) {
        setState(() => _liveSeconds += 1);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollThoughtToEnd());
  }

  /// Ikuti teks reasoning yang terus bertambah supaya bagian terbaru selalu
  /// terlihat saat model masih berpikir (seperti AI lain).
  void _scrollThoughtToEnd() {
    if (!mounted || !widget.isThinking || !_thoughtScroll.hasClients) return;
    _thoughtScroll.jumpTo(_thoughtScroll.position.maxScrollExtent);
  }

  @override
  void didUpdateWidget(covariant ThoughtDisclosure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isThinking != widget.isThinking) {
      // Transisi thinking -> thought: tutup bubble (default ringkas).
      // Transisi thought -> thinking (jarang): buka lagi.
      _expanded = widget.isThinking;
      if (!widget.isThinking) {
        _timer?.cancel();
      }
    }
    if (widget.isThinking &&
        oldWidget.thought != widget.thought &&
        _expanded) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _scrollThoughtToEnd());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    _thoughtScroll.dispose();
    super.dispose();
  }

  void _toggle() => setState(() => _expanded = !_expanded);

  Widget _dots(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final v = _pulse.value; // 0..1
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              Opacity(
                opacity: 0.25 + 0.75 * ((v + i * 0.33) % 1.0).abs(),
                child: Container(
                  width: 4.5,
                  height: 4.5,
                  margin: EdgeInsets.only(right: i == 2 ? 0 : 3.5),
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final isDark = t.brightness == Brightness.dark;
    final muted = t.hintColor;
    final seconds = widget.isThinking
        ? _liveSeconds
        : (widget.durationSeconds ?? 0);
    final label = widget.isThinking
        ? (seconds > 0 ? 'Thinking… ${seconds}s' : 'Thinking…')
        : (seconds > 0 ? 'Thought for ${seconds}s' : 'Thought');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _toggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Thinking: sparkle warna-warni (ala Gemini) berdenyut.
                  // Thought: bola lampu default.
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: Center(
                      child: widget.isThinking
                          ? AnimatedBuilder(
                              animation: _pulse,
                              builder: (context, _) => CustomPaint(
                                size: const Size(15, 15),
                                painter: _GeminiSparklePainter(
                                  scale: 0.82 + 0.22 * _pulse.value,
                                ),
                              ),
                            )
                          : Icon(
                              Icons.lightbulb_outline_rounded,
                              size: 15,
                              color: muted,
                            ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                  if (widget.isThinking) ...[
                    const SizedBox(width: 8),
                    _dots(context),
                  ],
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _expanded ? 0.25 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 16,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Bubble isi thought: bisa dibuka/ditutup di kedua mode.
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _expanded
                ? Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: _thoughtBox(
                      isDark: isDark,
                      child: widget.isThinking
                          ? ConstrainedBox(
                              constraints:
                                  const BoxConstraints(maxHeight: 260),
                              child: SingleChildScrollView(
                                controller: _thoughtScroll,
                                primary: false,
                                child: MarkdownBody(
                                  data: widget.thought.trim().isEmpty
                                      ? '…'
                                      : widget.thought.trim(),
                                  selectable: false,
                                  styleSheet: widget.styleSheet,
                                ),
                              ),
                            )
                          : MarkdownBody(
                              data: widget.thought.trim(),
                              selectable: true,
                              styleSheet: widget.styleSheet,
                            ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }

  /// Kotak isi thought (dipakai saat live maupun saat dibuka).
  Widget _thoughtBox({required bool isDark, required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 2),
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 12),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: child,
    );
  }
}

/// Sparkle empat titik dengan gradient ala Gemini (biru -> ungu -> merah).
class _GeminiSparklePainter extends CustomPainter {
  const _GeminiSparklePainter({required this.scale});

  final double scale;

  static const _colors = [
    Color(0xFF4285F4), // Google blue
    Color(0xFF9B72CB), // purple
    Color(0xFFD96570), // coral red
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * scale;
    final h = size.height * scale;
    final dx = (size.width - w) / 2;
    final dy = (size.height - h) / 2;
    final rect = Rect.fromLTWH(dx, dy, w, h);

    final path = Path()
      ..moveTo(rect.center.dx, rect.top)
      ..quadraticBezierTo(
        rect.center.dx + w * 0.085,
        rect.center.dy - h * 0.085,
        rect.right,
        rect.center.dy,
      )
      ..quadraticBezierTo(
        rect.center.dx + w * 0.085,
        rect.center.dy + h * 0.085,
        rect.center.dx,
        rect.bottom,
      )
      ..quadraticBezierTo(
        rect.center.dx - w * 0.085,
        rect.center.dy + h * 0.085,
        rect.left,
        rect.center.dy,
      )
      ..quadraticBezierTo(
        rect.center.dx - w * 0.085,
        rect.center.dy - h * 0.085,
        rect.center.dx,
        rect.top,
      )
      ..close();

    final paint = Paint()
      ..shader = ui.Gradient.linear(
        rect.topLeft,
        rect.bottomRight,
        _colors,
        const [0.0, 0.52, 1.0],
      );
    canvas.drawPath(path, paint);

    // Kilau kecil di tengah supaya terkesan hidup.
    final glint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55 * scale.clamp(0.0, 1.0));
    canvas.drawCircle(rect.center, w * 0.055, glint);
  }

  @override
  bool shouldRepaint(covariant _GeminiSparklePainter oldDelegate) =>
      oldDelegate.scale != scale;
}
