import 'package:get/get.dart';

import '../../controllers/code_workspace_controller.dart';
import '../../controllers/home_controller.dart';

/// Pusat navigasi web. Semua halaman web harus memakai [go] supaya tab yang
/// aktif benar-benar berubah (dulu mereka memanggil HomeController.changeTab
/// yang tidak didengar oleh shell).
class WebNavIntent {
  WebNavIntent._();

  /// 0 Dashboard, 1 Chat, 2 Models, 3 API, 4 Usage, 5 Pricing, 6 Settings,
  /// 7 Editor. Default landing: **Chat** (lebih natural untuk app AI);
  /// Dashboard dibuka manual via tab / menu More kalau diperlukan.
  static final RxInt activeTab = 1.obs;

  /// Tab Editor dinamis: hanya tampil di navigasi saat ada proyek aktif.
  static const int editorTab = 7;

  /// Tujuan upgrade dari model terkunci (dibaca halaman Pricing).
  static final RxString pricingTier = ''.obs;

  static const Map<int, int> _toOld = {
    1: 0, // Chat
    2: 1, // Models
    5: 2, // Pricing
    6: 3, // Settings
  };

  static const Map<int, int> _fromOld = {
    0: 1,
    1: 2,
    2: 5,
    3: 6,
  };

  static int? oldTabFor(int shellTab) => _toOld[shellTab];

  static int? shellTabForOld(int oldTab) => _fromOld[oldTab];

  static void go(int index) {
    if (index < 0 || index > editorTab) return;
    if (index == editorTab) {
      // Tab Editor hanya boleh aktif kalau proyeknya memang ada.
      if (Get.isRegistered<CodeWorkspaceController>()) {
        final workspace = Get.find<CodeWorkspaceController>();
        if (!workspace.isEditorVisible) return;
      } else {
        return;
      }
    }
    activeTab.value = index;
    final old = _toOld[index];
    if (old != null && Get.isRegistered<HomeController>()) {
      final home = Get.find<HomeController>();
      if (home.currentTab.value != old) home.changeTab(old);
    }
  }

  static void openPricing({String? tier}) {
    pricingTier.value = (tier ?? '').trim().toLowerCase();
    go(5);
  }
}
