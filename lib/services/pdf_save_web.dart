import 'dart:html' as html;
import 'dart:typed_data';

/// Unduh PDF di browser: buat blob, klik anchor, lalu revoke URL.
Future<void> saveAndOpenPdf(String filename, Uint8List bytes) async {
  final blob = html.Blob([bytes], 'application/pdf');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', filename)
    ..click();
  html.Url.revokeObjectUrl(url);
}
