// Native (non-web): unduh atau bagikan video hasil generate.
import 'dart:io';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class ChatVideoCard extends StatelessWidget {
  const ChatVideoCard({super.key, required this.source, this.isDark = false});

  /// URL video (`data:video/...;base64,...` atau `http(s)://...`).
  final String source;
  final bool isDark;

  Future<void> _open(BuildContext context) async {
    final src = source.trim();
    if (src.startsWith('http://') || src.startsWith('https://')) {
      // URL langsung: buka di browser/player perangkat.
      await launchUrl(Uri.parse(src), mode: LaunchMode.externalApplication);
      return;
    }
    // data URI: tulis ke file sementara lalu tawarkan share/unduh.
    final comma = src.indexOf(',');
    if (comma <= 0) return;
    final header = src.substring(0, comma);
    final base64Part = src.substring(comma + 1);
    final mime = (RegExp(r'data:([^;]+)').firstMatch(header)?.group(1) ??
            'video/mp4')
        .trim();
    final ext = mime == 'video/webm' ? 'webm' : 'mp4';
    try {
      final bytes = base64Decode(base64Part);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/video_${DateTime.now().millisecondsSinceEpoch}.$ext');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(file.path, mimeType: mime)],
          text: 'PiercingBlow · video AI');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tidak bisa membuka video ini.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).hintColor;
    return InkWell(
      onTap: () => _open(context),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        width: 280,
        height: 160,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.play_circle_fill_rounded,
                  size: 52, color: Color(0xFF0A84FF)),
              const SizedBox(height: 10),
              Text(
                'Ketuk untuk membuka video',
                style: GoogleFonts.inter(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
