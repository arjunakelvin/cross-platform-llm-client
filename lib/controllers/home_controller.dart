import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';

import '../services/web_tab_route_service.dart';

class HomeController extends GetxController {
  final currentTab = 0.obs;

  /// Indeks tab per platform. Hanya desktop yang punya tab Code, jadi indeks
  /// Model List bergeser satu di sana. Semua navigasi memakai konstanta ini
  /// supaya web tidak berubah.
  static const int chatTab = 0;
  static const int codeTab = 1;
  static const int modelsTab = kIsWeb ? 1 : 2;
  static const int plansTab = kIsWeb ? 2 : 3;
  static const int settingsTab = kIsWeb ? 3 : 4;

  /// Root scaffold key — the chat sidebar hangs off the root so it slides
  /// over the bottom navigation bar instead of under it.
  final scaffoldKey = GlobalKey<ScaffoldState>();
  StreamSubscription<int>? _tabHashSubscription;

  @override
  void onInit() {
    super.onInit();
    final fromUrl = WebTabRouteService.instance.tabFromHash();
    if (fromUrl != null) currentTab.value = fromUrl;
    // URL selalu mencerminkan tab aktif, jadi refresh/back tidak kembali ke
    // halaman awal secara membabi buta.
    WebTabRouteService.instance
        .setTabHash(currentTab.value, replace: true);
    _tabHashSubscription =
        WebTabRouteService.instance.onTabHashChanged.listen((tab) {
      if (tab != currentTab.value) changeTab(tab, syncHash: false);
    });
  }

  @override
  void onClose() {
    _tabHashSubscription?.cancel();
    super.onClose();
  }

  void changeTab(int index, {bool syncHash = true}) {
    if (index < 0 || index > (kIsWeb ? 3 : 4)) return;
    currentTab.value = index;
    if (syncHash) WebTabRouteService.instance.setTabHash(index);
  }

  /// Buka tab Model List (dipakai tautan `pb://models` di jawaban AI).
  void openModels() => changeTab(modelsTab);

  void openSidebar() => scaffoldKey.currentState?.openDrawer();

  void closeSidebar() => scaffoldKey.currentState?.closeDrawer();
}
