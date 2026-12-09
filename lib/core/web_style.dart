import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens for the web SaaS surface (Dashboard, Models, API, Usage,
/// Pricing, Settings). The rest of the app keeps [AppTokens] so native builds
/// and the chat surface are untouched.
///
/// Dark-first, low-glow, restrained cyan accent — closer to a developer
/// platform than a neon game HUD.
class WebTokens {
  final bool isDark;
  final Color bg;
  final Color bgElevated;
  final Color surface;
  final Color surfaceHover;
  final Color surfaceAlt;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color textMuted;
  final Color textFaint;
  final Color accent;
  final Color accentText;
  final Color accentSoft;
  final Color green;
  final Color greenSoft;
  final Color amber;
  final Color amberSoft;
  final Color red;
  final Color redSoft;
  final Color violet;
  final Color violetSoft;

  const WebTokens._({
    required this.isDark,
    required this.bg,
    required this.bgElevated,
    required this.surface,
    required this.surfaceHover,
    required this.surfaceAlt,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.accentText,
    required this.accentSoft,
    required this.green,
    required this.greenSoft,
    required this.amber,
    required this.amberSoft,
    required this.red,
    required this.redSoft,
    required this.violet,
    required this.violetSoft,
  });

  factory WebTokens.of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (dark) {
      return const WebTokens._(
        isDark: true,
        bg: Color(0xFF060A10),
        bgElevated: Color(0xFF080D15),
        surface: Color(0xFF0B1119),
        surfaceHover: Color(0xFF101925),
        surfaceAlt: Color(0xFF0E1621),
        border: Color(0xFF1B2635),
        borderStrong: Color(0xFF273549),
        text: Color(0xFFE8EFF7),
        textMuted: Color(0xFF93A1B3),
        textFaint: Color(0xFF64748B),
        accent: Color(0xFF22D3EE),
        accentText: Color(0xFF67E8F9),
        accentSoft: Color(0x1F22D3EE),
        green: Color(0xFF34D399),
        greenSoft: Color(0x1F34D399),
        amber: Color(0xFFFBBF24),
        amberSoft: Color(0x1FFBBF24),
        red: Color(0xFFF87171),
        redSoft: Color(0x1FF87171),
        violet: Color(0xFFA78BFA),
        violetSoft: Color(0x1FA78BFA),
      );
    }
    return const WebTokens._(
      isDark: false,
      bg: Color(0xFFF6F8FB),
      bgElevated: Color(0xFFFBFCFE),
      surface: Color(0xFFFFFFFF),
      surfaceHover: Color(0xFFF2F6FA),
      surfaceAlt: Color(0xFFF1F5F9),
      border: Color(0xFFE2E8F0),
      borderStrong: Color(0xFFCBD5E1),
      text: Color(0xFF0B1220),
      textMuted: Color(0xFF5A6B80),
      textFaint: Color(0xFF8493A6),
      accent: Color(0xFF0891B2),
      accentText: Color(0xFF0E7490),
      accentSoft: Color(0x140891B2),
      green: Color(0xFF059669),
      greenSoft: Color(0x14059669),
      amber: Color(0xFFB45309),
      amberSoft: Color(0x1AB45309),
      red: Color(0xFFDC2626),
      redSoft: Color(0x14DC2626),
      violet: Color(0xFF7C3AED),
      violetSoft: Color(0x147C3AED),
    );
  }

  // ── Type scale ───────────────────────────────────────────────────────
  TextStyle get display => GoogleFonts.inter(
      fontSize: 28,
      height: 1.15,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.9,
      color: text);

  TextStyle get h1 => GoogleFonts.inter(
      fontSize: 22,
      height: 1.2,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: text);

  TextStyle get h2 => GoogleFonts.inter(
      fontSize: 17,
      height: 1.25,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.35,
      color: text);

  TextStyle get title => GoogleFonts.inter(
      fontSize: 14.5,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      color: text);

  TextStyle get body => GoogleFonts.inter(
      fontSize: 13.5, height: 1.5, letterSpacing: -0.1, color: text);

  TextStyle get bodyMuted => GoogleFonts.inter(
      fontSize: 13.5, height: 1.5, letterSpacing: -0.1, color: textMuted);

  TextStyle get small => GoogleFonts.inter(
      fontSize: 12.5, height: 1.45, letterSpacing: -0.05, color: textMuted);

  TextStyle get tiny => GoogleFonts.inter(
      fontSize: 11.5,
      height: 1.4,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.1,
      color: textFaint);

  TextStyle get label => GoogleFonts.inter(
      fontSize: 12,
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      color: textMuted);

  TextStyle get mono => GoogleFonts.firaCode(
      fontSize: 12.5, height: 1.5, color: text, letterSpacing: -0.1);
}

/// Shared spacing / radius constants for the web surface.
class WebSpace {
  WebSpace._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double section = 32;
  static const double page = 40;
  static const double maxWidth = 1240;
}

class WebRadius {
  WebRadius._();
  static const Radius sm = Radius.circular(8);
  static const Radius md = Radius.circular(12);
  static const Radius lg = Radius.circular(16);
  static const Radius xl = Radius.circular(20);
  static const BorderRadius card = BorderRadius.all(lg);
  static const BorderRadius control = BorderRadius.all(md);
  static const BorderRadius pill = BorderRadius.all(Radius.circular(999));
}

/// Breakpoints used by the responsive shell.
class WebBreakpoints {
  WebBreakpoints._();
  static const double tablet = 760;
  static const double desktop = 1120;
}
