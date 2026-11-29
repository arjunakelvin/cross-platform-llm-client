import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../core/routes.dart';

/// Notifikasi dalam aplikasi yang muncul tiap 5 jam dan mengarah ke
/// halaman portofolio. Auto-close setelah ~5 detik, bisa ditutup manual,
/// dan bisa diabaikan (tidak memaksa user membuka halaman).
class PortfolioNotificationService extends GetxService {
  static const Duration interval = Duration(hours: 5);
  static const Duration visibleFor = Duration(seconds: 5);

  Timer? _timer;

  @override
  void onInit() {
    super.onInit();
    _timer = Timer.periodic(interval, (_) => show());
  }

  @override
  void onClose() {
    _timer?.cancel();
    super.onClose();
  }

  void show() {
    if (Get.context == null) return;
    if (Get.isSnackbarOpen) Get.closeCurrentSnackbar();
    Get.snackbar(
      'Portofolio · Arjuna Kelvin Pratama',
      'Skill, foto & media sosial. Ketuk untuk melihat portofolio.',
      duration: visibleFor,
      isDismissible: true,
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF08111F),
      colorText: const Color(0xFFD9F4FF),
      borderRadius: 12,
      margin: const EdgeInsets.all(12),
      icon: const Icon(Icons.auto_awesome, color: Color(0xFFFF41C8)),
      mainButton: TextButton(
        onPressed: () => Get.back(closeOverlays: true),
        child: const Text(
          'Tutup',
          style: TextStyle(
              color: Color(0xFF00E5FF), fontWeight: FontWeight.bold),
        ),
      ),
      onTap: (_) {
        Get.back(closeOverlays: true);
        Get.toNamed(AppRoutes.portfolio);
      },
    );
  }
}
