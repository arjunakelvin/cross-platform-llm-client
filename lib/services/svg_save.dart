// Unduh/bagikan berkas `.svg` — diekspor agar aplikasi tetap jalan di web
// & native.
library;

export 'svg_save_stub.dart' if (dart.library.html) 'svg_save_web.dart';
