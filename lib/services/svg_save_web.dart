// Unduh SVG di browser: buat blob, klik anchor, lalu revoke URL.
import 'dart:convert';
import 'dart:html' as html;

/// Unduh [svgCode] sebagai berkas `.svg` di browser.
Future<void> saveAndOpenSvg(String filename, String svgCode) async {
  final bytes = utf8.encode(svgCode);
  final blob = html.Blob([bytes], 'image/svg+xml;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', filename)
    ..click();
  html.Url.revokeObjectUrl(url);
}
