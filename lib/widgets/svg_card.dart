// Kartu "Ilustrasi SVG" untuk jawaban model teks yang menulis SVG —
// SVG dirender jadi gambar di chat dengan tombol Salin/Unduh.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/svg_save.dart';
import '../core/haptics.dart';

/// Render [svgCode] sebagai gambar (SVG) dengan keterangan & aksi.
class SvgCard extends StatefulWidget {
  const SvgCard({super.key, required this.svgCode, this.isDark = false});

  /// Isi SVG (sudah tervalidasi).
  final String svgCode;
  final bool isDark;

  @override
  State<SvgCard> createState() => _SvgCardState();
}

class _SvgCardState extends State<SvgCard> {
  bool _sharing = false;
  bool _copied = false;

  Future<void> _copySvg() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.svgCode));
      if (mounted) {
        setState(() => _copied = true);
        Haptics.lightImpact();
        Future<void>.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _copied = false);
        });
      }
    } catch (_) {}
  }

  Future<void> _downloadSvg() async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      await saveAndOpenSvg('ilustrasi.svg', widget.svgCode);
      Haptics.lightImpact();
    } catch (_) {
      // Abaikan — kartu tetap bisa ditekan ulang.
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final muted = Theme.of(context).hintColor;
    final frame = BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        width: 0.5,
      ),
      color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF7F7F9),
    );

    return Container(
      margin: const EdgeInsets.only(top: 4, bottom: 8),
      decoration: frame,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Area gambar.
          ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: double.infinity,
              maxHeight: 320,
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SvgPicture.string(
                widget.svgCode,
                fit: BoxFit.contain,
                height: 280,
                placeholderBuilder: (_) => Center(
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Theme.of(context).hintColor,
                    ),
                  ),
                ),
                excludeFromSemantics: true,
              ),
            ),
          ),
          // Keterangan.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              'Ilustrasi SVG — model ini tidak bisa generate gambar AI.',
              style: GoogleFonts.inter(
                fontSize: 10.5,
                color: muted.withValues(alpha: 0.75),
              ),
            ),
          ),
          // Aksi.
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Row(
              children: [
                _SmallActionButton(
                  icon: _copied ? Icons.check_rounded : Icons.content_copy_rounded,
                  label: _copied ? 'Tersalin' : 'Salin SVG',
                  onTap: _copySvg,
                ),
                const SizedBox(width: 6),
                _SmallActionButton(
                  icon: _sharing
                      ? Icons.hourglass_top_rounded
                      : Icons.file_download_outlined,
                  label: 'Unduh SVG',
                  onTap: _downloadSvg,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SmallActionButton extends StatelessWidget {
  const _SmallActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: muted),
            const SizedBox(width: 5),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
