import 'package:flutter/material.dart';

/// Katalog vendor/perusahaan pembuat model AI.
///
/// Dipakai sebagai pilihan di dashboard admin (tiap model ditandai
/// perusahaannya) dan untuk menampilkan logo brand di aplikasi — baris
/// Model List & modal detail model.
class AiVendor {
  final String id;
  final String label;

  /// Huruf/simbol singkat di logo (mis. 'A' untuk Anthropic, '∞' untuk Meta).
  final String monogram;
  final Color tile;
  final Color text;
  const AiVendor(this.id, this.label, this.monogram, this.tile, this.text);
}

const List<AiVendor> aiVendorList = [
  AiVendor('anthropic', 'Anthropic', 'A', Color(0xFFD97757), Color(0xFFFFFFFF)),
  AiVendor('openai', 'OpenAI', 'O', Color(0xFF0B0B0B), Color(0xFFFFFFFF)),
  AiVendor('deepseek', 'DeepSeek', 'D', Color(0xFF4D6BFE), Color(0xFFFFFFFF)),
  AiVendor('google', 'Google', 'G', Color(0xFF4285F4), Color(0xFFFFFFFF)),
  AiVendor('meta', 'Meta', '∞', Color(0xFF0064E0), Color(0xFFFFFFFF)),
  AiVendor('mistral', 'Mistral', 'M', Color(0xFFFF8205), Color(0xFFFFFFFF)),
  AiVendor('xai', 'xAI', 'X', Color(0xFF1F1F1F), Color(0xFFFFFFFF)),
  AiVendor('qwen', 'Qwen', 'Q', Color(0xFF6959F2), Color(0xFFFFFFFF)),
  AiVendor('moonshot', 'Kimi (Moonshot)', 'K', Color(0xFF10161C), Color(0xFF28D4B3)),
  AiVendor('zhipu', 'Zhipu (GLM)', 'Z', Color(0xFF0A54FF), Color(0xFFFFFFFF)),
  AiVendor('minimax', 'MiniMax', 'M', Color(0xFF0E4FD8), Color(0xFFFFFFFF)),
  AiVendor('cohere', 'Cohere', 'C', Color(0xFFFF7759), Color(0xFF1F1F1F)),
  AiVendor('groq', 'Groq', 'G', Color(0xFFF55036), Color(0xFFFFFFFF)),
  AiVendor('nvidia', 'NVIDIA', 'N', Color(0xFF76B900), Color(0xFF101010)),
  AiVendor('nous', 'Nous Research', 'N', Color(0xFFA78BFA), Color(0xFF241D3B)),
  AiVendor('bytedance', 'ByteDance', 'B', Color(0xFF123B5C), Color(0xFF25F4EE)),
  AiVendor('other', 'Lainnya', '?', Color(0xFF3A3A3C), Color(0xFFFFFFFF)),
];

final Map<String, AiVendor> _byId = {
  for (final v in aiVendorList) v.id: v,
};

/// Cari vendor dari id (mis. `deepseek`); tidak dikenal -> `other`.
AiVendor vendorFor(String? id) {
  final key = (id ?? '').trim().toLowerCase();
  return _byId[key] ?? _byId['other']!;
}
