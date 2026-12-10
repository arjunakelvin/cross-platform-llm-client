// Web: live preview lewat iframe `srcdoc` + jembatan console ke Flutter.
import 'dart:async';
import 'dart:html' as html;
import 'dart:ui_web' as ui;

import 'package:flutter/material.dart';

class LivePreviewFrame extends StatefulWidget {
  const LivePreviewFrame({
    super.key,
    required this.document,
    required this.onConsole,
    this.backgroundColor = Colors.white,
  });

  final String document;
  final void Function(String level, String text) onConsole;
  final Color backgroundColor;

  @override
  State<LivePreviewFrame> createState() => _LivePreviewFrameState();
}

class _LivePreviewFrameState extends State<LivePreviewFrame> {
  static int _seq = 0;

  late final html.IFrameElement _frame;
  late final String _viewType = 'pb-live-preview-${_seq++}';
  StreamSubscription<html.MessageEvent>? _messages;

  @override
  void initState() {
    super.initState();
    _frame = html.IFrameElement()
      // Tanpa `allow-same-origin`: halaman preview tidak bisa menyentuh
      // storage/cookie aplikasi, tapi masih boleh menjalankan script dan
      // mengirim console ke parent lewat postMessage.
      ..setAttribute(
          'sandbox', 'allow-scripts allow-modals allow-forms allow-popups')
      ..setAttribute('title', 'Live preview')
      ..style.border = 'none'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.backgroundColor = _cssColor(widget.backgroundColor);
    ui.platformViewRegistry
        .registerViewFactory(_viewType, (int viewId) => _frame);
    _messages = html.window.onMessage.listen(_handleMessage);
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyDocument());
  }

  @override
  void didUpdateWidget(covariant LivePreviewFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document != widget.document) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _applyDocument());
    }
  }

  void _applyDocument() {
    if (!mounted) return;
    if (_frame.srcdoc != widget.document) {
      _frame.srcdoc = widget.document;
    }
  }

  void _handleMessage(html.MessageEvent event) {
    // Hanya terima pesan dari iframe preview ini, bukan frame lain.
    if (!identical(event.source, _frame.contentWindow)) return;
    final data = event.data;
    if (data is! Map) return;
    if (data['pbConsole'] != true) return;
    final level = (data['level'] ?? 'log').toString();
    final text = (data['text'] ?? '').toString();
    widget.onConsole(level, text);
  }

  static String _cssColor(Color color) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    return 'rgb($r, $g, $b)';
  }

  @override
  void dispose() {
    _messages?.cancel();
    _frame.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HtmlElementView(viewType: _viewType);
  }
}
