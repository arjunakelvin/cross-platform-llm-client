import 'package:flutter/material.dart';

/// Native/desktop/mobile: tab Editor memang khusus web, jadi preview tidak
/// dijalankan di sini. Widget tetap ada supaya kode bisa dikompilasi di semua
/// target tanpa import `dart:html`.
class LivePreviewFrame extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return ColoredBox(
      color: backgroundColor,
      child: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Live preview hanya tersedia di versi web.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
