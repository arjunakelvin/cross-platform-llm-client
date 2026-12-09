import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/web_style.dart';

/// Shared design primitives for the web (SaaS) surface.
///
/// Every redesigned web page uses these instead of hand-rolled containers so
/// spacing, type scale and states stay identical across Dashboard, Models,
/// API, Usage, Pricing and Settings.

// ── Page shell ──────────────────────────────────────────────────────────

class WebPage extends StatelessWidget {
  const WebPage({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.actions = const [],
    required this.child,
    this.maxWidth = WebSpace.maxWidth,
    this.compactHeader = false,
  });

  final String title;
  final String? subtitle;
  final String? eyebrow;
  final List<Widget> actions;
  final Widget child;
  final double maxWidth;
  final bool compactHeader;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < WebBreakpoints.tablet;
      return SingleChildScrollView(
        padding: compact
            ? const EdgeInsets.fromLTRB(
                WebSpace.lg, WebSpace.lg, WebSpace.lg, WebSpace.page)
            : const EdgeInsets.fromLTRB(
                WebSpace.xxl, WebSpace.xxl, WebSpace.xxl, WebSpace.page),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WebPageHeader(
                  title: title,
                  subtitle: subtitle,
                  eyebrow: eyebrow,
                  actions: actions,
                  compact: compact || compactHeader,
                ),
                const SizedBox(height: WebSpace.xxl),
                child,
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Small product mark used in page headers so branding is visible to every
/// user (including guests) on every web page.
class WebBrandMark extends StatelessWidget {
  const WebBrandMark({super.key, this.size = 28});

  final double size;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [t.accent, t.violet],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(Icons.bolt_rounded,
          size: size * 0.58, color: const Color(0xFF04121A)),
    );
  }
}

class WebPageHeader extends StatelessWidget {
  const WebPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.actions = const [],
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final String? eyebrow;
  final List<Widget> actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow != null && eyebrow!.isNotEmpty) ...[
          Row(
            children: [
              WebBrandMark(size: 18),
              const SizedBox(width: 7),
              Text(
                eyebrow!.toUpperCase(),
                style: t.tiny.copyWith(
                    color: t.accentText, fontWeight: FontWeight.w700, letterSpacing: 1.1),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Text(title, style: compact ? t.h1 : t.display),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(subtitle!, style: t.bodyMuted),
        ],
      ],
    );
    if (actions.isEmpty) return text;
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          text,
          const SizedBox(height: WebSpace.lg),
          Wrap(spacing: WebSpace.sm, runSpacing: WebSpace.sm, children: actions),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: text),
        const SizedBox(width: WebSpace.lg),
        Wrap(spacing: WebSpace.sm, runSpacing: WebSpace.sm, children: actions),
      ],
    );
  }
}

// ── Cards, buttons, badges ──────────────────────────────────────────────

class WebCard extends StatefulWidget {
  const WebCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(WebSpace.xl),
    this.onTap,
    this.hoverable = true,
    this.borderColor,
    this.background,
    this.radius = WebRadius.card,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool hoverable;
  final Color? borderColor;
  final Color? background;
  final BorderRadius radius;

  @override
  State<WebCard> createState() => _WebCardState();
}

class _WebCardState extends State<WebCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final clickable = widget.onTap != null;
    final bg = widget.background ?? t.surface;
    return MouseRegion(
      cursor: clickable ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) {
        if (widget.hoverable && clickable) setState(() => _hover = true);
      },
      onExit: (_) {
        if (_hover) setState(() => _hover = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _hover ? t.surfaceHover : bg,
          borderRadius: widget.radius,
          border: Border.all(
            color: widget.borderColor ??
                (_hover ? t.borderStrong : t.border),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: widget.radius,
          child: InkWell(
            borderRadius: widget.radius,
            onTap: widget.onTap,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}

enum WebButtonKind { primary, secondary, ghost, danger }

class WebButton extends StatelessWidget {
  const WebButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.kind = WebButtonKind.primary,
    this.expand = false,
    this.busy = false,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final WebButtonKind kind;
  final bool expand;
  final bool busy;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final (bg, fg, border) = switch (kind) {
      WebButtonKind.primary => (t.accent, t.isDark ? const Color(0xFF04121A) : Colors.white, t.accent),
      WebButtonKind.secondary => (t.surfaceAlt, t.text, t.borderStrong),
      WebButtonKind.ghost => (Colors.transparent, t.textMuted, Colors.transparent),
      WebButtonKind.danger => (t.redSoft, t.red, t.red.withValues(alpha: 0.4)),
    };
    final disabled = onPressed == null || busy;
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (busy) ...[
          SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg)),
          const SizedBox(width: 8),
        ] else if (icon != null) ...[
          Icon(icon, size: compact ? 15 : 16, color: disabled ? t.textFaint : fg),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: compact ? 12.5 : 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
              color: disabled ? t.textFaint : fg,
            ),
          ),
        ),
      ],
    );
    return MouseRegion(
      cursor: disabled ? MouseCursor.defer : SystemMouseCursors.click,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 120),
        opacity: disabled ? 0.6 : 1,
        child: Material(
          color: disabled ? bg.withValues(alpha: 0.6) : bg,
          borderRadius: WebRadius.control,
          child: InkWell(
            borderRadius: WebRadius.control,
            onTap: disabled ? null : onPressed,
            child: Container(
              height: compact ? 34 : 40,
              padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16),
              decoration: BoxDecoration(
                borderRadius: WebRadius.control,
                border: Border.all(color: border),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class WebIconButton extends StatelessWidget {
  const WebIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.tiny = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool tiny;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final size = tiny ? 30.0 : 36.0;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: t.surfaceAlt,
        borderRadius: WebRadius.control,
        child: InkWell(
          borderRadius: WebRadius.control,
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon,
                size: tiny ? 16 : 18,
                color: onPressed == null ? t.textFaint : t.textMuted),
          ),
        ),
      ),
    );
  }
}

class WebBadge extends StatelessWidget {
  const WebBadge({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.outlined = false,
    this.dense = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;
  final bool outlined;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final c = color ?? t.accent;
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: dense ? 7 : 9, vertical: dense ? 2.5 : 4),
      decoration: BoxDecoration(
        color: outlined ? Colors.transparent : c.withValues(alpha: 0.12),
        borderRadius: WebRadius.pill,
        border: Border.all(
            color: outlined ? c.withValues(alpha: 0.5) : c.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: dense ? 10 : 11.5, color: c),
            SizedBox(width: dense ? 3 : 4),
          ],
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: dense ? 10.5 : 11.5,
              height: 1.2,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.15,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Stat cards, progress, sections, empty states ────────────────────────

class WebStatCard extends StatelessWidget {
  const WebStatCard({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.icon,
    this.color,
    this.progress,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String value;
  final String? hint;
  final IconData? icon;
  final Color? color;
  final double? progress;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final c = color ?? t.accent;
    return WebCard(
      onTap: onTap,
      padding: const EdgeInsets.all(WebSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 16, color: c),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.label),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: WebSpace.md),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 24,
                height: 1.1,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                color: t.text,
              )),
          if (hint != null && hint!.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(hint!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.small),
          ],
          if (progress != null) ...[
            const SizedBox(height: WebSpace.md),
            WebProgressBar(value: progress!, color: c),
          ],
        ],
      ),
    );
  }
}

class WebProgressBar extends StatelessWidget {
  const WebProgressBar({
    super.key,
    required this.value,
    this.color,
    this.height = 6,
  });

  final double value;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final v = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Stack(
        children: [
          Container(height: height, color: t.surfaceAlt),
          FractionallySizedBox(
            widthFactor: v,
            child: Container(
              height: height,
              decoration: BoxDecoration(
                color: color ?? t.accent,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WebSection extends StatelessWidget {
  const WebSection({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.gap = WebSpace.md,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: t.h2),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(subtitle!, style: t.small),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        SizedBox(height: gap),
        child,
      ],
    );
  }
}

class WebEmpty extends StatelessWidget {
  const WebEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
          horizontal: WebSpace.xxl, vertical: compact ? WebSpace.xxl : 48),
      decoration: BoxDecoration(
        color: t.surface.withValues(alpha: 0.6),
        borderRadius: WebRadius.card,
        border: Border.all(color: t.border),
      ),
      child: Column(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: t.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 22, color: t.textMuted),
          ),
          const SizedBox(height: WebSpace.lg),
          Text(title, textAlign: TextAlign.center, style: t.h2),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Text(message,
                textAlign: TextAlign.center, style: t.bodyMuted),
          ),
          if (action != null) ...[
            const SizedBox(height: WebSpace.xl),
            action!,
          ],
        ],
      ),
    );
  }
}

class WebErrorState extends StatelessWidget {
  const WebErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.title = 'Something went wrong',
  });

  final String message;
  final VoidCallback? onRetry;
  final String title;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(WebSpace.xxl),
      decoration: BoxDecoration(
        color: t.redSoft,
        borderRadius: WebRadius.card,
        border: Border.all(color: t.red.withValues(alpha: 0.32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, size: 18, color: t.red),
              const SizedBox(width: 8),
              Text(title, style: t.title.copyWith(color: t.red)),
            ],
          ),
          const SizedBox(height: 8),
          Text(message, style: t.body),
          if (onRetry != null) ...[
            const SizedBox(height: WebSpace.lg),
            WebButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              kind: WebButtonKind.secondary,
              compact: true,
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}

class WebSkeleton extends StatelessWidget {
  const WebSkeleton({super.key, this.height = 14, this.width, this.radius = 6});

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

// ── Inputs ──────────────────────────────────────────────────────────────

class WebField extends StatelessWidget {
  const WebField({
    super.key,
    required this.controller,
    this.hint = 'Search…',
    this.icon = Icons.search_rounded,
    this.onChanged,
    this.onClear,
    this.width,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;
  final double? width;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return SizedBox(
      width: width,
      height: 40,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        autofocus: autofocus,
        textInputAction: TextInputAction.search,
        style: t.body.copyWith(fontSize: 13.5),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: t.small,
          prefixIcon: Icon(icon, size: 17, color: t.textFaint),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: Icon(Icons.close_rounded, size: 15, color: t.textMuted),
                  onPressed: onClear,
                ),
          filled: true,
          fillColor: t.surface,
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          border: OutlineInputBorder(
              borderRadius: WebRadius.control,
              borderSide: BorderSide(color: t.border)),
          enabledBorder: OutlineInputBorder(
              borderRadius: WebRadius.control,
              borderSide: BorderSide(color: t.border)),
          focusedBorder: OutlineInputBorder(
              borderRadius: WebRadius.control,
              borderSide: BorderSide(color: t.accent.withValues(alpha: 0.7))),
        ),
      ),
    );
  }
}

class WebFilterChip extends StatelessWidget {
  const WebFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Material(
      color: selected ? t.accentSoft : Colors.transparent,
      borderRadius: WebRadius.pill,
      child: InkWell(
        borderRadius: WebRadius.pill,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: WebRadius.pill,
            border: Border.all(
                color: selected ? t.accent.withValues(alpha: 0.55) : t.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon,
                    size: 14, color: selected ? t.accentText : t.textMuted),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? t.accentText : t.textMuted,
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: GoogleFonts.inter(
                      fontSize: 11,
                      color: selected ? t.accentText : t.textFaint),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class WebKeyValue extends StatelessWidget {
  const WebKeyValue({
    super.key,
    required this.label,
    required this.value,
    this.valueColor,
    this.mono = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Text(label, style: t.small),
          ),
          const SizedBox(width: WebSpace.md),
          Expanded(
            child: Text(
              value,
              style: (mono ? t.mono : t.body)
                  .copyWith(color: valueColor ?? t.text, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Modal & clipboard ───────────────────────────────────────────────────

Future<T?> showWebModal<T>({
  required BuildContext context,
  required String title,
  String? subtitle,
  required WidgetBuilder builder,
  double maxWidth = 640,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) {
      final t = WebTokens.of(ctx);
      final media = MediaQuery.of(ctx);
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(WebSpace.lg),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: media.size.height * 0.88,
          ),
          child: Container(
            decoration: BoxDecoration(
              color: t.bgElevated,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: t.isDark ? 0.5 : 0.12),
                  blurRadius: 40,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                      WebSpace.xxl, WebSpace.xl, WebSpace.md, WebSpace.md),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: t.h1),
                            if (subtitle != null && subtitle.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(subtitle, style: t.small),
                            ],
                          ],
                        ),
                      ),
                      WebIconButton(
                        icon: Icons.close_rounded,
                        tooltip: 'Close',
                        tiny: true,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: t.border),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(WebSpace.xxl),
                    child: builder(ctx),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Copies text and shows a small snackbar.
Future<void> webCopy(BuildContext context, String text, String label) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('$label copied'),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 2),
    ),
  );
}
