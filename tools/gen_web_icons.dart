// Hasilkan ikon web (PWA + favicon) dari logo aplikasi resmi.
//
// Jalankan: dart run tools/gen_web_icons.dart
import 'dart:io';

import 'package:image/image.dart' as img;

void main() {
  final source = File('assets/icons/appicon.png');
  if (!source.existsSync()) {
    stderr.writeln('Tidak ditemukan assets/icons/appicon.png');
    exit(1);
  }
  final original = img.decodeImage(source.readAsBytesSync());
  if (original == null) {
    stderr.writeln('Gagal membaca assets/icons/appicon.png');
    exit(1);
  }

  void write(int size, String path) {
    final resized = img.copyResize(
      original,
      width: size,
      height: size,
      interpolation: img.Interpolation.average,
    );
    final out = File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(img.encodePng(resized));
    stdout.writeln('$path (${out.lengthSync()} bytes)');
  }

  write(192, 'web/icons/Icon-192.png');
  write(512, 'web/icons/Icon-512.png');
  write(192, 'web/icons/Icon-maskable-192.png');
  write(512, 'web/icons/Icon-maskable-512.png');
  write(64, 'web/favicon.png');
  write(180, 'web/icons/apple-touch-icon.png');
  write(1200, 'web/icons/og-image.png');
}
