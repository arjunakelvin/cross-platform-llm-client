import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:google_fonts/google_fonts.dart';

/// Palet khas Gemini: kilau biru → ungu → merah muda.
const _geminiBlue = Color(0xFF4285F4);
const _geminiPurple = Color(0xFF9B72CB);
const _geminiPink = Color(0xFFE2719B);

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
  late bool _expanded;
  late DateTime _startedAt;
  Timer? _timer;
  int _liveSeconds = 0;
  late AnimationController _animController;
  late Animation<double> _expandAnimation;
  late AnimationController _shimmerController;

  @override
  void initState() {
    super.initState();
    _expanded = widget.isThinking;
    _startedAt = DateTime.now();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: _expanded ? 1.0 : 0.0,
    );
    _expandAnimation = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    );
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant ThoughtDisclosure oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.isThinking && !oldWidget.isThinking) {
      _expanded = true;
      _startedAt = DateTime.now();
      _liveSeconds = 0;
      _animController.forward();
    } else if (!widget.isThinking && oldWidget.isThinking) {
      _expanded = false;
      _liveSeconds = widget.durationSeconds ?? _liveSeconds;
      _animController.reverse();
    }

    _syncTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _animController.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  void _syncTimer() {
    if (!widget.isThinking) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _liveSeconds = DateTime.now().difference(_startedAt).inSeconds;
      });
    });
  }

  void _toggle() {
    setState(() => _expanded = !_expanded);
    if (_expanded) {
      _animController.forward();
    } else {
      _animController.reverse();
    }
  }

  /// Label header bergaya Gemini: sparkle berkilau + teks shimmer.
  Widget _shimmerLabel(BuildContext context) {
    final seconds = widget.durationSeconds ?? _liveSeconds;
    final label = widget.isThinking
        ? (seconds > 0 ? 'Sedang berpikir… ${seconds}s' : 'Sedang berpikir…')
        : (seconds > 0 ? 'Dipertimbangkan · ${seconds} dtk' : 'Dipertimbangkan');

    final base = GoogleFonts.inter(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
      height: 1.2,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        //Sparkle Gemini: berputar perlahan + denyut, dengan gradien.
        AnimatedBuilder(
          animation: _shimmerController,
          builder: (context, child) {
            final t = _shimmerController.value;
            final angle = t * 2 * math.pi;
            final pulse = 1 + 0.15 * math.sin(t * 2 * math.pi);
            return Transform.rotate(
              angle: widget.isThinking ? angle : 0.0,
              child: Transform.scale(
                scale: widget.isThinking ? pulse : 1.0,
                child: ShaderMask(
                  shaderCallback: (bounds) => const LinearGradient(
                    colors: [_geminiBlue, _geminiPurple, _geminiPink],
                  ).createShader(bounds),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    size: 15,
                    color: Colors.white,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(width: 7),
        AnimatedBuilder(
          animation: _shimmerController,
          builder: (context, child) {
            final t = _shimmerController.value;
            final gradient = LinearGradient(
              colors: widget.isThinking
                  ? const [
                      _geminiBlue,
                      _geminiPurple,
                      _geminiPink,
                      _geminiBlue,
                    ]
                  : [
                      Theme.of(context).hintColor.withValues(alpha: 0.75),
                      Theme.of(context).hintColor.withValues(alpha: 0.75),
                    ],
              stops: widget.isThinking ? [0.0, 0.4, 0.6, 1.0] : [0.0, 1.0],
              begin: Alignment(-1 + 2 * t, 0),
              end: Alignment(0.35 + 2 * t, 0),
            );
            return ShaderMask(
              shaderCallback: (bounds) => gradient.createShader(bounds),
              child: Text(
                label,
                style: base.copyWith(color: Colors.white),
              ),
            );
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).hintColor;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header bergaya Gemini: sparkle + label shimmer + chevron.
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _toggle,
            splashFactory: NoSplash.splashFactory,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _shimmerLabel(context),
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
          // Konten: kartu membulat dengan aksen gradien di kiri.
          SizeTransition(
            sizeFactor: _expandAnimation,
            axisAlignment: -1.0,
            child: Container(
              margin: const EdgeInsets.only(top: 6, bottom: 6),
              padding: const EdgeInsets.only(
                  left: 12, top: 12, right: 14, bottom: 12),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.04)
                    : Colors.black.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Aksen gradien khas Gemini di tepi kiri kartu.
                  Container(
                    width: 3,
                    decoration: const BoxDecoration(
                      borderRadius: BorderRadius.horizontal(
                        right: Radius.circular(2),
                      ),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [_geminiBlue, _geminiPurple, _geminiPink],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: MarkdownBody(
                      data: widget.thought.trim(),
                      selectable: true,
                      styleSheet: widget.styleSheet,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
