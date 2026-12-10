import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:privatelm/controllers/code_workspace_controller.dart';
import 'package:privatelm/models/web_project_model.dart';
import 'package:privatelm/views/web/web_nav_intent.dart';

void main() {
  setUp(() {
    Get.reset();
    WebNavIntent.activeTab.value = 1;
  });

  tearDown(Get.reset);

  WebProjectModel project({bool open = true}) => WebProjectModel(
        id: 'test',
        title: 'Test',
        html: '<p>halo</p>',
        updatedAt: DateTime.now(),
        isEditorTabOpen: open,
      );

  test('tab Editor ditolak kalau belum ada proyek', () {
    Get.put(CodeWorkspaceController());
    WebNavIntent.go(WebNavIntent.editorTab);
    expect(WebNavIntent.activeTab.value, 1);
  });

  test('tab Editor bisa dibuka saat proyek aktif', () {
    final controller = Get.put(CodeWorkspaceController());
    controller.project.value = project();
    WebNavIntent.go(WebNavIntent.editorTab);
    expect(WebNavIntent.activeTab.value, WebNavIntent.editorTab);
  });

  test('menutup tab Editor memblokir navigasi sampai dibuka lagi', () {
    final controller = Get.put(CodeWorkspaceController());
    controller.project.value = project();
    WebNavIntent.go(WebNavIntent.editorTab);
    expect(WebNavIntent.activeTab.value, WebNavIntent.editorTab);

    controller.closeTab();
    WebNavIntent.go(1);
    WebNavIntent.go(WebNavIntent.editorTab);
    expect(WebNavIntent.activeTab.value, 1);

    controller.openTab();
    WebNavIntent.go(WebNavIntent.editorTab);
    expect(WebNavIntent.activeTab.value, WebNavIntent.editorTab);
  });
}
