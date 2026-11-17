// Native (non-web): tulis SVG ke file sementara lalu tawarkan share.
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Unduh/bagikan [svgCode] sebagai berkas `.svg` di perangkat.
Future<void> saveAndOpenSvg(String filename, String svgCode) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsString(svgCode, flush: true);
  await Share.shareXFiles([XFile(file.path, mimeType: 'image/svg+xml')],
      text: 'PiercingBlow · $filename');
}
