// Web: inline HTML5 <video> untuk video hasil generate di chat.
import 'dart:html' as html;
import 'dart:ui_web' as ui;

import 'package:flutter/material.dart';

class ChatVideoCard extends StatelessWidget {
  const ChatVideoCard({super.key, required this.source, this.isDark = false});

  /// URL video (`data:video/...;base64,...` atau `http(s)://...`).
  final String source;
  final bool isDark;

  static final Set<String> _registered = <String>{};

  @override
  Widget build(BuildContext context) {
    final key = '${source.length}_${source.hashCode}';
    final viewType = 'chat-video-$key';
    if (!_registered.contains(viewType)) {
      ui.platformViewRegistry.registerViewFactory(viewType, (int viewId) {
        return html.VideoElement()
          ..src = source
          ..controls = true
          ..preload = 'metadata'
          ..style.border = 'none'
          ..style.borderRadius = '16px'
          ..style.width = '100%'
          ..style.height = '100%';
      });
      _registered.add(viewType);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460, maxHeight: 320),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 260,
          color: isDark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7),
          child: HtmlElementView(viewType: viewType),
        ),
      ),
    );
  }
}
