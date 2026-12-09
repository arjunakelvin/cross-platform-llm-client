// ignore: deprecated_member_use
import 'dart:html' as html;

/// Nilai kecil di localStorage (web).
String readLocalValue(String key) => html.window.localStorage[key] ?? '';

void writeLocalValue(String key, String value) {
  try {
    html.window.localStorage[key] = value;
  } catch (_) {
    // Mode privat / storage diblokir — abaikan.
  }
}

/// Muat ulang halaman supaya bundle terbaru langsung dipakai.
///
/// Query unik dipasang supaya browser tidak memakai `index.html`/bundle dari
/// cache HTTP (Vercel dulu meng-cache `main.dart.js` 4 jam).
void reloadApp() {
  final stamp = DateTime.now().millisecondsSinceEpoch;
  html.window.location.replace('${html.window.location.pathname}?v=$stamp');
}
