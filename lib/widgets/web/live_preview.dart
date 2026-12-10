// Pemilih implementasi live preview: iframe di web, placeholder di native.
export 'live_preview_stub.dart' if (dart.library.html) 'live_preview_web.dart';
