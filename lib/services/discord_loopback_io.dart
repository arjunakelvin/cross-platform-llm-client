import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Callback remoto yang ditangkap dari browser setelah consent Discord.
///
/// Hanya untuk platform native (desktop). API ini memicu satu request HTTP
/// ke `http://127.0.0.1:8318/auth/discord?code=...&state=...` lalu
/// mengembalikan parameternya ke aplikasi. Port 8318 harus terdaftar sebagai
/// redirect URI di Discord Developer Portal:
///   http://127.0.0.1:8318/auth/discord
class DiscordLoopback {
  DiscordLoopback._();

  static const int preferredPort = 8318;

  static HttpServer? _server;
  static Completer<Map<String, String>?>? _completer;
  static String? _expectedState;

  /// Bind ke 127.0.0.1:8318 dan mulai menunggu callback.
  static Future<bool> start(String expectedState) async {
    _expectedState = expectedState;
    _completer = Completer<Map<String, String>?>();
    try {
      _server =
          await HttpServer.bind(InternetAddress.loopbackIPv4, preferredPort);
    } catch (_) {
      _server = null;
      _completer = null;
      return false;
    }
    _server!.listen(_handle);
    return true;
  }

  static Future<void> _handle(HttpRequest request) async {
    try {
      final uri = request.uri;
      if (uri.path == '/favicon.ico') {
        request.response.statusCode = 204;
        await request.response.close();
        return;
      }
      if (uri.path == '/auth/discord' && _completer != null) {
        final params = uri.queryParameters;
        if (params['state'] != _expectedState) {
          await _write(
              request,
              400,
              _page('Login gagal — state tidak cocok. Kembali ke aplikasi '
                  'lalu coba lagi.'));
          _complete(null);
          return;
        }
        if (params['error'] != null) {
          await _write(
              request,
              400,
              _page('Login dibatalkan: ${_escape(
                    params['error_description'] ?? params['error'] ?? 'unknown',
                  )}. Kembali ke aplikasi.'));
          _complete(null);
          return;
        }
        if (params['code'] != null && params['code']!.isNotEmpty) {
          await _write(
              request,
              200,
              _page('Login Discord berhasil.<br/><br/>'
                  'Silakan kembali ke aplikasi PiercingBlow — sesi akan '
                  'tersimpan otomatis.'));
          _complete(params);
          return;
        }
        await _write(
            request,
            400,
            _page('Parameter tidak lengkap. Kembali ke aplikasi lalu '
                'coba lagi.'));
        _complete(null);
        return;
      }
      request.response.statusCode = 404;
      await request.response.close();
    } catch (_) {
      _complete(null);
    }
  }

  static void _complete(Map<String, String>? params) {
    final c = _completer;
    if (c != null && !c.isCompleted) c.complete(params);
  }

  static Future<Map<String, String>?> wait({
    required String expectedState,
    required Duration timeout,
  }) async {
    final completer = _completer;
    if (completer == null) return null;
    try {
      return await completer.future.timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      await close();
    }
  }

  static Future<void> close() async {
    try {
      await _server?.close(force: true);
    } catch (_) {}
    _server = null;
    _completer = null;
    _expectedState = null;
  }

  static String _page(String body) =>
      '<!doctype html><html><head><meta charset="utf-8">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<title>PiercingBlow — Login Discord</title>'
      '<style>'
      'body{background:#0d1117;color:#e6edf3;font-family:system-ui,'
      '-apple-system,sans-serif;display:flex;align-items:center;'
      'justify-content:center;min-height:100vh;margin:0;padding:24px;'
      'text-align:center;font-size:17px;line-height:1.6}'
      'div{max-width:420px}'
      '.mark{color:#8b949e;font-size:12px;margin-top:24px;'
      'letter-spacing:.08em;text-transform:uppercase}'
      '</style></head><body><div>$body'
      '<div class="mark">PiercingBlow</div></div></body></html>';

  static Future<void> _write(
      HttpRequest request, int statusCode, String html) async {
    request.response
      ..statusCode = statusCode
      ..headers.contentType = ContentType.html
      ..write(html);
    await request.response.close();
  }

  static String _escape(String value) => const HtmlEscape().convert(value);
}
