import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Di luar web: tulis ke temporary directory, lalu tawarkan share.
Future<void> saveAndOpenPdf(String filename, Uint8List bytes) async {
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf')],
      text: 'PiercingBlow · $filename');
}
