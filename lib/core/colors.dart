import 'package:flutter/material.dart';

/// Palet cyber: navy gelap + neon cyan/magenta/hijau.
/// Dipakai theme aplikasi & komponen bersama (AppTokens).
class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF00E5FF);
  static const Color primaryDim = Color(0xFF00B8D4);
  static const Color secondary = Color(0xFFFF41C8);

  // Semantic
  static const Color success = Color(0xFF00FF9C);
  static const Color warning = Color(0xFFFFB02E);
  static const Color error = Color(0xFFFF3B6B);
  static const Color info = Color(0xFF00E5FF);

  // Text
  static const Color textPrimary = Color(0xFFD9F4FF);
  static const Color textSecondary = Color(0xFF7FA6BB);
  static const Color textMuted = Color(0xFF547588);

  // Backgrounds
  static const Color bg = Color(0xFF04070E);
  static const Color surface = Color(0xFF0A1220);
  static const Color surfaceLight = Color(0xFF10243A);
  static const Color card = Color(0xFF0A1220);

  // Chat Bubbles
  static const Color userBubble = Color(0xFF0B6E86);
  static const Color aiBubble = Color(0xFF0A1220);
  static const Color cmdBubble = Color(0xFF10281F);

  // Border
  static const Color border = Color(0xFF16344A);
  static const Color borderLight = Color(0xFF1E5270);
}
