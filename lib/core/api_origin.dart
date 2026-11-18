import 'package:flutter/foundation.dart' show kIsWeb;

import 'constants.dart';

/// Origin backend (Worker/admin API) yang dipakai aplikasi.
///
/// - Web: origin halaman saat ini supaya request tetap same-origin
///   (mis. `https://piercingblow.ai.id`).
/// - Desktop: `Uri.base` berbentuk `file:///...` dan skema itu tidak punya
///   origin — `Uri.origin` melempar `Bad state`, jadi selalu pakai domain
///   resmi.
///
/// Jangan memakai `Uri.base.origin` langsung: di desktop bisa mematikan
/// startup sebelum `runApp`.
String resolveApiOrigin() {
  if (kIsWeb) {
    try {
      final origin = Uri.base.origin;
      if (origin.isNotEmpty && origin != 'null') return origin;
    } catch (_) {
      // Skema bukan http/https: jatuh ke domain resmi di bawah.
    }
  }
  return AppConstants.webOrigin;
}
