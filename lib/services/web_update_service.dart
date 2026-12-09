import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';
import 'package:http/http.dart' as http;

import 'web_update_stub.dart'
    if (dart.library.html) 'web_update_web.dart';

/// Auto-update untuk versi web.
///
/// Browser menahan bundle Flutter di cache, jadi setelah deploy baru user
/// bisa masih menjalankan bundle lama (dan mengalami error yang sebenarnya
/// sudah diperbaiki) — ini pernah membuat layar hanya menampilkan
/// "widget gagal ditampilkan" walau server sudah menyajikan build baru.
///
/// Deteksi versi memakai header `ETag`: Vercel mengirim bundle dengan
/// `transfer-encoding: chunked` sehingga `content-length` tidak ada, dan
/// pengecekan lama yang berbasis ukuran diam-diam tidak pernah berjalan.
/// `ETag` berubah setiap build dan jauh lebih murah daripada mengunduh ulang
/// seluruh bundle.
class WebUpdateService extends GetxService {
  static const String _versionKey = 'pb_bundle_etag';
  static const Duration _interval = Duration(minutes: 1);

  Timer? _timer;

  /// Dipanggil sekali saat aplikasi start.
  Future<void> start() async {
    if (!kIsWeb) return;
    // Cek pertama ditunda; jangan reload di tengah pengguna mulai mengetik.
    _timer = Timer.periodic(_interval, (_) => checkNow());
  }

  Future<void> checkNow() async {
    try {
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final res = await http.head(
        Uri.base.resolve('main.dart.js?ts=$stamp'),
        headers: {'Cache-Control': 'no-cache'},
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return;

      var version = res.headers['etag'] ?? '';
      if (version.isEmpty) {
        // Fallback: sebagian host tidak mengirim ETag. Pakai
        // last-modified + panjang kalau tersedia.
        version = '${res.headers['last-modified'] ?? ''}'
            '|${res.headers['content-length'] ?? ''}';
      }
      version = version.trim();
      if (version.isEmpty || version == '|') return;

      final stored = readLocalValue(_versionKey);
      if (stored.isEmpty) {
        writeLocalValue(_versionKey, version);
        return;
      }
      if (stored != version) {
        writeLocalValue(_versionKey, version);
        reloadApp();
      }
    } catch (_) {
      // Offline / bundle tidak ada — abaikan, dicek lagi nanti.
    }
  }

  @override
  void onClose() {
    _timer?.cancel();
    _timer = null;
    super.onClose();
  }
}
