import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';

/// Kartu thought — aman dipaint (tanpa shader/gradient/MaskFilter).
///
/// Dua mode:
/// 1. `isThinking: true` — indikator animasi (sparkle berdenyut + tiga titik
///    berdansa + penghitung detik) selagi model menulis blok `<think>`.
/// 2. `isThinking: false` — baris ringkas "Berpikir · N dtk" dengan chevron;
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
  bool _expanded = false;
  late final AnimationController _pulse;

  static const _geminiBlue = Color(0xFF4285F4);

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _pulse.repeat(reverse: true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.isThinking) {
        setState(() => _liveSeconds += 1);
      }
    });
  }

  @override
  void didUpdateWidget(covariant ThoughtDisclosure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isThinking != widget.isThinking && !widget.isThinking) {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Widget _dots(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final v = _pulse.value; // 0..1 (bergelombang tiap detik)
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
    final accent = widget.isThinking ? _geminiBlue : muted;
    final seconds = widget.isThinking
        ? _liveSeconds
        : (widget.durationSeconds ?? 0);
    final label = widget.isThinking
        ? (seconds > 0 ? 'Sedang berpikir… ${seconds}s' : 'Sedang berpikir…')
        : (seconds > 0 ? 'Berpikir · ${seconds} dtk' : 'Berpikir');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: widget.isThinking ? null : () {
              setState(() => _expanded = !_expanded);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Sparkle berdenyut (opacity halus, tanpa shader).
                  FadeTransition(
                    opacity: CurvedAnimation(
                      parent: _pulse,
                      curve: Curves.easeInOut,
                    ).drive(Tween(begin: 0.35, end: 1.0)),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      size: 15,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 7),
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
                  ] else ...[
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
                ],
              ),
            ),
          ),
          // Isi thought — hanya setelah selesai & dibuka (AnimatedSize).
          if (!widget.isThinking)
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: Container(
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
                        child: MarkdownBody(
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
}
