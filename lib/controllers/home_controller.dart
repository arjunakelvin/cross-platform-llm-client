import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';

class HomeController extends GetxController {
  final currentTab = 0.obs;

  /// Indeks tab per platform. Hanya desktop yang punya tab Code, jadi indeks
  /// Model List bergeser satu di sana. Semua navigasi memakai konstanta ini
  /// supaya web tidak berubah.
  static const int chatTab = 0;
  static const int codeTab = 1;
  static const int modelsTab = kIsWeb ? 1 : 2;
  static const int plansTab = kIsWeb ? 2 : 3;
  static const int serverTab = kIsWeb ? -1 : 4;
  static const int settingsTab = kIsWeb ? 3 : 5;

  /// Root scaffold key — the chat sidebar hangs off the root so it slides
  /// over the bottom navigation bar instead of under it.
  final scaffoldKey = GlobalKey<ScaffoldState>();

  void changeTab(int index) {
    currentTab.value = index;
  }

  /// Buka tab Model List (dipakai tautan `pb://models` di jawaban AI).
  void openModels() => changeTab(modelsTab);

  void openSidebar() => scaffoldKey.currentState?.openDrawer();

  void closeSidebar() => scaffoldKey.currentState?.closeDrawer();
}
