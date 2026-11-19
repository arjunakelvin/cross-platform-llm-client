import 'package:flutter/material.dart';

/// Katalog vendor/perusahaan pembuat model AI.
///
/// Dipakai sebagai pilihan di dashboard admin (tiap model ditandai
/// perusahaannya) dan untuk menampilkan logo brand ASLI (SVG di
/// `assets/brands/`) di aplikasi — baris Model List & modal detail model.
class AiVendor {
  final String id;
  final String label;

  /// Warna glyph untuk logo satu warna (SVG `currentColor`). null = logo
  /// multi-warna, dirender apa adanya.
  final Color? tint;

  /// `true` = ikon dirender dengan warna teks tema (cocok di terang & gelap).
  final bool themeText;

  const AiVendor(this.id, this.label, {this.tint, this.themeText = false});
}

const List<AiVendor> aiVendorList = [
  AiVendor('anthropic', 'Anthropic', tint: Color(0xFFD97757)),
  AiVendor('openai', 'OpenAI', themeText: true),
  AiVendor('deepseek', 'DeepSeek'),
  AiVendor('google', 'Google'),
  AiVendor('meta', 'Meta'),
  AiVendor('mistral', 'Mistral'),
  AiVendor('xai', 'xAI', themeText: true),
  AiVendor('qwen', 'Qwen'),
  AiVendor('moonshot', 'Kimi (Moonshot)', tint: Color(0xFF1783FF)),
  AiVendor('zhipu', 'Zhipu (GLM)'),
  AiVendor('minimax', 'MiniMax'),
  AiVendor('cohere', 'Cohere'),
  AiVendor('groq', 'Groq', tint: Color(0xFFF55036)),
  AiVendor('nvidia', 'NVIDIA'),
  AiVendor('nous', 'Nous Research', tint: Color(0xFFA78BFA)),
  AiVendor('bytedance', 'ByteDance'),
  AiVendor('other', 'Lainnya'),
];

final Map<String, AiVendor> _byId = {
  for (final v in aiVendorList) v.id: v,
};

/// Cari vendor dari id (mis. `deepseek`); tidak dikenal -> `other`.
AiVendor vendorFor(String? id) {
  final key = (id ?? '').trim().toLowerCase();
  return _byId[key] ?? _byId['other']!;
}
