import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';

import 'device_info_native.dart' if (dart.library.html) 'device_info_web.dart'
    as platform_info;

/// Device capability detection — reads RAM to set safe inference limits.
/// Cross-platform: works on Android/iOS natively, defaults on web.
///
/// Desktop (Windows): informasi perangkat asli (OS, CPU, RAM, arsitektur,
/// hostname). Web: browser, versi OS/Android, model perangkat, dan IP publik.
class DeviceInfoService extends GetxService {
  final totalRamGB = 0.0.obs;
  final availableRamGB = 0.0.obs;
  final deviceTier = ''.obs; // 'low', 'mid', 'high', 'ultra'
  final isTensorSoC = false.obs;
  final socFamily = platform_info.SocFamily.unknown.obs;
  final socHardware = ''.obs;

  // ── Identitas perangkat ────────────────────────────────────────────────
  final platformLabel = ''.obs;
  final osName = ''.obs;
  final osVersion = ''.obs;
  final cpuModel = ''.obs;
  final gpuModel = ''.obs;
  final architecture = ''.obs;
  final hostName = ''.obs;
  final browser = ''.obs;
  final browserVersion = ''.obs;
  final deviceModel = ''.obs;
  final screenResolution = ''.obs;
  final ipAddress = ''.obs;
  final isLoadingIp = false.obs;
  final isDesktop = false.obs;

  bool get hasIp => ipAddress.value.isNotEmpty;

  /// Nama browser + versi, mis. "Chrome 131" (kosong di desktop).
  String get browserLabel {
    if (browser.value.isEmpty) return '';
    return browserVersion.value.isEmpty
        ? browser.value
        : '${browser.value} ${browserVersion.value}';
  }

  // Recommended limits based on device RAM
  int get recommendedContextSize => _tierConfig['contextSize']!;
  int get recommendedMaxTokens => _tierConfig['maxTokens']!;
  int get maxSafeContextSize => _tierConfig['maxContextSize']!;
  int get maxSafeTokens => _tierConfig['maxSafeTokens']!;

  Map<String, int> get _tierConfig {
    final ram = totalRamGB.value;
    if (ram <= 4) {
      return {
        'contextSize': 1024,
        'maxTokens': 256,
        'maxContextSize': 2048,
        'maxSafeTokens': 512,
      };
    } else if (ram <= 6) {
      return {
        'contextSize': 2048,
        'maxTokens': 512,
        'maxContextSize': 4096,
        'maxSafeTokens': 1024,
      };
    } else if (ram <= 8) {
      return {
        'contextSize': 4096,
        'maxTokens': 1024,
        'maxContextSize': 8192,
        'maxSafeTokens': 2048,
      };
    } else if (ram <= 12) {
      return {
        'contextSize': 4096,
        'maxTokens': 2048,
        'maxContextSize': 8192,
        'maxSafeTokens': 4096,
      };
    } else {
      return {
        'contextSize': 8192,
        'maxTokens': 4096,
        'maxContextSize': 16384,
        'maxSafeTokens': 4096,
      };
    }
  }

  Future<DeviceInfoService> init() async {
    await refreshMemoryInfo();
    isDesktop.value = _looksDesktop();

    // Classify device tier
    final ram = totalRamGB.value;
    if (ram <= 4) {
      deviceTier.value = 'low';
    } else if (ram <= 6) {
      deviceTier.value = 'mid';
    } else if (ram <= 8) {
      deviceTier.value = 'high';
    } else {
      deviceTier.value = 'ultra';
    }

    // IP publik hanya di web, dan tidak boleh menahan startup.
    if (kIsWeb) unawaited(refreshIp());

    print('[DeviceInfo] RAM: ${totalRamGB.value.toStringAsFixed(1)}GB total, '
        '${availableRamGB.value.toStringAsFixed(1)}GB available, '
        'tier: ${deviceTier.value}, tensor: ${isTensorSoC.value}');
    return this;
  }

  Future<void> refreshMemoryInfo() async {
    final info = await platform_info.getDeviceInfo();
    totalRamGB.value = (info['totalRamGB'] as num).toDouble();
    availableRamGB.value = (info['availableRamGB'] as num).toDouble();
    isTensorSoC.value = (info['isTensorSoC'] as num? ?? 0.0) > 0.5;
    final rawIndex = (info['socFamily'] as num? ?? 8).toInt();
    final clamped = rawIndex < 0 ? 0 : (rawIndex > 8 ? 8 : rawIndex);
    socFamily.value = platform_info.SocFamily.values[clamped];
    socHardware.value = (info['socHardware'] as String?) ?? '';
    if (platformLabel.value.isEmpty) _applyIdentity(info);
  }

  /// Ambil IP publik (khusus web). Desktop/native mengembalikan string kosong.
  Future<void> refreshIp() async {
    if (!kIsWeb || isLoadingIp.value) return;
    isLoadingIp.value = true;
    try {
      final ip = await platform_info.fetchPublicIp();
      if (ip.isNotEmpty) ipAddress.value = ip;
    } finally {
      isLoadingIp.value = false;
    }
  }

  void _applyIdentity(Map<String, dynamic> info) {
    String read(String key) => (info[key] as String?)?.trim() ?? '';
    platformLabel.value = read('platformLabel');
    osName.value = read('osName');
    osVersion.value = read('osVersion');
    cpuModel.value = read('cpuModel');
    gpuModel.value = read('gpuModel');
    architecture.value = read('architecture');
    hostName.value = read('hostName');
    browser.value = read('browser');
    browserVersion.value = read('browserVersion');
    deviceModel.value = read('deviceModel');
    screenResolution.value = read('screenResolution');
    if (platformLabel.value.isEmpty) {
      platformLabel.value = osName.value.isEmpty
          ? (kIsWeb ? 'Web' : 'Perangkat')
          : osName.value;
    }
  }

  bool _looksDesktop() {
    if (kIsWeb) return false;
    final os = osName.value.toLowerCase();
    return os.contains('windows') || os.contains('macos') || os.contains('linux');
  }

  String get tierDescription {
    switch (deviceTier.value) {
      case 'low':
        return '⚠️ Low RAM (${totalRamGB.value.toStringAsFixed(1)}GB) — Use small models only';
      case 'mid':
        return '📱 Mid-range (${totalRamGB.value.toStringAsFixed(1)}GB) — Good for 1-3B models';
      case 'high':
        return '💪 High-end (${totalRamGB.value.toStringAsFixed(1)}GB) — Can run 3-7B models';
      case 'ultra':
        return '🚀 Ultra (${totalRamGB.value.toStringAsFixed(1)}GB) — Full performance mode';
      default:
        return '📱 ${totalRamGB.value.toStringAsFixed(1)}GB RAM detected';
    }
  }
}
