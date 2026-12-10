import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:privatelm/controllers/code_workspace_controller.dart';
import 'package:privatelm/core/constants.dart';
import 'package:privatelm/services/hive_service.dart';
import 'package:privatelm/utils/ai_code_parser.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ws_session_test');
    Hive.init(dir.path);
    Get.put(await HiveService().init());
  });

  tearDown(() async {
    Get.reset();
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  test('chat baru tidak mewarisi kode lama / proyek chat lain', () async {
    // Proyek lama dari versi sebelumnya (key tunggal global).
    await Get.find<HiveService>().setSetting(
      AppConstants.keyWebEditorProject,
      '{"id":"old","title":"Lama","html":"<p>lama</p>",'
      '"css":"","js":"","updatedAt":"2026-01-01T00:00:00.000Z",'
      '"isEditorTabOpen":true,"files":[]}',
    );

    final c = Get.put(CodeWorkspaceController());

    c.switchSession('chat-a');
    // Legacy sengaja tidak dimuat ke chat baru.
    expect(c.project.value, isNull);
    expect(
      Get.find<HiveService>().getSetting<String>(AppConstants.keyWebEditorProject),
      isNull,
    );

    c.applyFromAi(const AiCodeResult(html: '<p>kode A</p>'));
    expect(c.project.value!.html, '<p>kode A</p>');

    c.switchSession('chat-b');
    expect(c.project.value, isNull);

    c.applyFromAi(const AiCodeResult(html: '<p>kode B</p>'));
    expect(c.project.value!.html, '<p>kode B</p>');

    // Kembali ke chat A → kode A, bukan kode B.
    c.switchSession('chat-a');
    expect(c.project.value!.html, '<p>kode A</p>');

    c.switchSession('chat-b');
    expect(c.project.value!.html, '<p>kode B</p>');
  });
}
