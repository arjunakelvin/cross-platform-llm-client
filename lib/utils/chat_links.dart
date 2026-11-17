import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controllers/home_controller.dart';
import '../core/ui.dart';

/// Tautan internal aplikasi yang dipakai di jawaban AI (bukan URL web).
const String modelListLink = 'pb://models';

/// Model kadang membungkus URL di dalam blok kode (```…```) atau inline code
/// (`…`). Itu membuat link tampak seperti kode dan tidak bisa diklik. Kalau
/// isi blok hanya satu URL, lepas pembungkusnya supaya bisa jadi tautan.
String unwrapUrlCode(String text) {
  if (text.isEmpty) return text;
  var out = text.replaceAllMapped(
    RegExp(r'```[A-Za-z0-9_+.-]*[ \t]*\r?\n?[ \t]*(https?://[^\s`<>]+)[ \t]*\r?\n?```'),
    (match) => match.group(1)!,
  );
  out = out.replaceAllMapped(
    RegExp(r'`(https?://[^\s`<>]+)`'),
    (match) => match.group(1)!,
  );
  return out;
}

/// Buka tautan dari jawaban AI. `pb://models` membuka tab Model List;
/// tautan lain dibuka di browser/aplikasi luar.
Future<void> openChatLink(BuildContext context, String? href) async {
  final value = (href ?? '').trim();
  if (value.isEmpty) return;

  if (value.toLowerCase().startsWith('pb://')) {
    final target = value.substring(5).toLowerCase();
    if (target.startsWith('model')) {
      if (Get.isRegistered<HomeController>()) {
        Get.find<HomeController>().changeTab(1);
      }
      return;
    }
  }

  var uri = Uri.tryParse(value);
  if (uri == null) return;
  if (!uri.hasScheme) {
    uri = Uri.tryParse('https://$value');
    if (uri == null) return;
  }
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    showToast('Tidak bisa membuka tautan', value, tone: ToastTone.warning);
  }
}
