import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../core/constants.dart';
import '../core/api_origin.dart';
import 'device_info_service.dart';
import 'discord_service.dart';
import 'hive_service.dart';

/// Kirim ringkasan perangkat (OS, browser, IP via server, user) ke dashboard
/// admin. Dipanggil sekali saat start dan saat status login berubah.
///
/// Logging ini tidak boleh mengganggu aplikasi: semua error diabaikan dan
/// request dibatasi (throttle) supaya KV dashboard tidak dibanjiri.
class DeviceReportService extends GetxService {
  static const Duration _throttle = Duration(minutes: 20);

  bool _sending = false;
  DateTime? _lastSentAt;
  String? _deviceId;
  String _appVersion = '';

  /// Endpoint backend (Worker) — sama seperti DiscordService: di web pakai
  /// origin saat ini, di desktop pakai domain resmi.
  String get _apiBase {
    final override = AppConstants.apiOriginOverride.trim();
    if (override.isNotEmpty) {
      return '${override.replaceFirst(RegExp(r'/+$'), '')}/api';
    }
    final origin = resolveApiOrigin();
    return '$origin/api';
  }

  /// ID perangkat stabil per-install (disimpan di Hive).
  String get _installId {
    if (_deviceId != null) return _deviceId!;
    String? saved;
    if (Get.isRegistered<HiveService>()) {
      saved = Get.find<HiveService>()
          .getSetting<String>(AppConstants.keyDeviceReportId);
    }
    if (saved != null && saved.trim().isNotEmpty) {
      _deviceId = saved.trim();
      return _deviceId!;
    }
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    final id = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    _deviceId = id;
    if (Get.isRegistered<HiveService>()) {
      unawaited(Get.find<HiveService>()
          .setSetting(AppConstants.keyDeviceReportId, id));
    }
    return id;
  }

  /// Kirim log perangkat. [force] = abaikan throttle (mis. setelah login).
  Future<void> report({bool force = false}) async {
    if (_sending) return;
    final now = DateTime.now();
    if (!force &&
        _lastSentAt != null &&
        now.difference(_lastSentAt!) < _throttle) {
      return;
    }
    if (!Get.isRegistered<DeviceInfoService>()) return;

    _sending = true;
    try {
      final device = Get.find<DeviceInfoService>();
      final discord =
          Get.isRegistered<DiscordService>() ? Get.find<DiscordService>() : null;
      final token = discord?.sessionToken ?? '';
      final body = <String, dynamic>{
        'deviceId': _installId,
        'app': kIsWeb ? 'web' : 'desktop',
        'appVersion': await _version(),
        'platform': device.platformLabel.value,
        'osName': device.osName.value,
        'osVersion': device.osVersion.value,
        'browser': device.browserLabel,
        'deviceModel': device.deviceModel.value,
        'cpuModel': device.cpuModel.value,
        'gpuModel': device.gpuModel.value,
        'architecture': device.architecture.value,
        'screen': _screenLabel(device),
        'ramGB': device.totalRamGB.value.toStringAsFixed(1),
        'availableRamGB': device.availableRamGB.value.toStringAsFixed(1),
        'ip': device.ipAddress.value,
      };
      final res = await http
          .post(
            Uri.parse('$_apiBase/device/visit'),
            headers: {
              'Content-Type': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        _lastSentAt = now;
      }
    } catch (_) {
      // Diam: log perangkat tidak boleh mengganggu pemakaian aplikasi.
    } finally {
      _sending = false;
    }
  }

  Future<String> _version() async {
    if (_appVersion.isNotEmpty) return _appVersion;
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.isEmpty ? '' : '+${info.buildNumber}';
      _appVersion = '${info.version}$build';
    } catch (_) {
      _appVersion = '';
    }
    return _appVersion;
  }

  String _screenLabel(DeviceInfoService device) {
    if (device.screenResolution.value.isNotEmpty) {
      return device.screenResolution.value;
    }
    try {
      final views = ui.PlatformDispatcher.instance.views;
      if (views.isEmpty) return '';
      final size = views.first.physicalSize;
      if (size.width <= 0 || size.height <= 0) return '';
      return '${size.width.round()} × ${size.height.round()}';
    } catch (_) {
      return '';
    }
  }
}
