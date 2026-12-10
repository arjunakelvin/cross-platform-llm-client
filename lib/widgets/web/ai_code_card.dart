import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controllers/code_workspace_controller.dart';
import '../../core/ui.dart';
import '../../core/web_style.dart';
import '../../utils/ai_code_parser.dart';
import '../../views/web/web_nav_intent.dart';
import 'web_ui.dart';

/// Kartu aksi di bawah jawaban AI saat ada blok ```html/```css/```js valid.
///
/// Tombol View memuat hanya bahasa yang ada di jawaban ini ke proyek editor
/// (merge sebagian), lalu membuka tab Editor.
class AiCodeCard extends StatelessWidget {
  const AiCodeCard({
    super.key,
    required this.result,
  });

  final AiCodeResult result;

  static const List<String> _order = <String>['html', 'css', 'js'];

  @override
  Widget build(BuildContext context) {
    if (!result.hasAny) return const SizedBox.shrink();
    final t = WebTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.surfaceAlt,
        borderRadius: WebRadius.card,
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.code_rounded, size: 16, color: t.accentText),
              const SizedBox(width: 7),
              Text('Kode web terdeteksi',
                  style: t.title.copyWith(fontSize: 13)),
              if (result.incomplete) ...[
                const SizedBox(width: 8),
                Text('· masih menulis…', style: t.tiny),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final lang in _order)
                if (_lineCount(lang) > 0)
                  _LangBadge(
                    language: lang,
                    lines: _lineCount(lang),
                    tokens: t,
                  ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              WebButton(
                label: 'View',
                icon: Icons.visibility_rounded,
                compact: true,
                onPressed: () => _openEditor(context),
              ),
              const SizedBox(width: 8),
              WebButton(
                label: 'Salin',
                icon: Icons.copy_rounded,
                kind: WebButtonKind.secondary,
                compact: true,
                onPressed: () => _copy(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int _lineCount(String language) {
    final code = switch (language) {
      'html' => result.html,
      'css' => result.css,
      _ => result.js,
    };
    if (code.trim().isEmpty) return 0;
    return '\n'.allMatches(code).length + 1;
  }

  void _openEditor(BuildContext context) {
    // Jawaban yang terpotong (incomplete) tidak boleh diterapkan —
    // pertahankan kode lama di proyek; hanya blok yang lengkap yang
    // boleh dimuat.
    if (result.incomplete) {
      showToast(
        'Jawaban belum lengkap',
        'Kode tidak dimuat — jawaban masih terpotong. Tunggu jawaban selesai.',
        tone: ToastTone.warning,
      );
      return;
    }
    final controller = Get.find<CodeWorkspaceController>();
    controller.applyFromAi(result);
    WebNavIntent.go(WebNavIntent.editorTab);
    showToast(
      'Editor dibuka',
      'Kode dari jawaban dimuat ke tab Editor.',
      tone: ToastTone.success,
    );
  }

  void _copy(BuildContext context) {
    final buffer = StringBuffer();
    if (result.html.trim().isNotEmpty) {
      buffer.writeln('<!-- HTML -->');
      buffer.writeln(result.html.trim());
    }
    if (result.css.trim().isNotEmpty) {
      buffer.writeln('/* CSS */');
      buffer.writeln(result.css.trim());
    }
    if (result.js.trim().isNotEmpty) {
      buffer.writeln('// JS');
      buffer.writeln(result.js.trim());
    }
    Clipboard.setData(ClipboardData(text: buffer.toString().trim()));
    showToast('Disalin', 'Blok kode disalin ke clipboard.',
        tone: ToastTone.success);
  }
}

class _LangBadge extends StatelessWidget {
  const _LangBadge({
    required this.language,
    required this.lines,
    required this.tokens,
  });

  final String language;
  final int lines;
  final WebTokens tokens;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (language) {
      'html' => ('HTML', tokens.violet),
      'css' => ('CSS', tokens.accentText),
      _ => ('JS', tokens.amber),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: WebRadius.pill,
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: color,
            ),
          ),
          const SizedBox(width: 5),
          Text('$lines baris',
              style:
                  GoogleFonts.inter(fontSize: 10.5, color: tokens.textMuted)),
        ],
      ),
    );
  }
}
