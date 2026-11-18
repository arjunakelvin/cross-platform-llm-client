// Web device info — no RAM detection, use generous defaults.
//
// Selain data dasar, di web kita bisa membaca identitas browser, versi OS
// (termasuk versi Android), model perangkat, resolusi layar, dan IP publik.
// IP hanya diambil di web; build native tidak memuat file ini.
// ignore_for_file: avoid_web_libraries_in_flutter
import 'dart:convert';
import 'dart:html' as html;

import 'package:http/http.dart' as http;

/// Detected SoC family (web: always unknown).
enum SocFamily {
  apple,
  snapdragon,
  mediatek,
  exynos,
  googleTensor,
  unisoc,
  rockchip,
  hisilicon,
  unknown,
}

extension SocFamilyExt on SocFamily {
  String get displayName {
    switch (this) {
      case SocFamily.apple:
        return 'Apple Silicon';
      case SocFamily.snapdragon:
        return 'Qualcomm Snapdragon';
      case SocFamily.mediatek:
        return 'MediaTek Dimensity';
      case SocFamily.exynos:
        return 'Samsung Exynos';
      case SocFamily.googleTensor:
        return 'Google Tensor';
      case SocFamily.unisoc:
        return 'Unisoc';
      case SocFamily.rockchip:
        return 'Rockchip';
      case SocFamily.hisilicon:
        return 'Huawei Kirin';
      case SocFamily.unknown:
        return 'Unknown';
    }
  }

  String get recommendedQuant {
    switch (this) {
      case SocFamily.apple:
        return 'Q4_K_M (safe default) · Q5_K_M for quality';
      case SocFamily.snapdragon:
        return 'Q4_K_M (recommended) · Q4_0_4_8 on X Elite';
      case SocFamily.mediatek:
        return 'Q4_K_M (recommended)';
      case SocFamily.exynos:
        return 'Q4_K_M (recommended)';
      case SocFamily.googleTensor:
        return 'Q4_0 or Q5_K_M · AVOID Q4_K_M';
      case SocFamily.unisoc:
        return 'Q4_K_M (recommended)';
      case SocFamily.rockchip:
        return 'Q4_K_M (recommended)';
      case SocFamily.hisilicon:
        return 'Q4_K_M (recommended)';
      case SocFamily.unknown:
        return 'Q4_K_M (universal default)';
    }
  }

  String? get quantWarning {
    switch (this) {
      case SocFamily.googleTensor:
        return 'Google Tensor has a known bug with Q4_K_M quantization that produces empty or garbled responses. Use Q4_0 or Q5_K_M models instead.';
      default:
        return null;
    }
  }
}

Future<Map<String, dynamic>> getDeviceInfo() async {
  final ua = html.window.navigator.userAgent;
  final browser = _parseBrowser(ua);
  final os = _parseOs(ua);
  final screen = html.window.screen;
  final dpr = html.window.devicePixelRatio;
  final screenWidth = ((screen?.width ?? 0) * dpr).round();
  final screenHeight = ((screen?.height ?? 0) * dpr).round();

  return {
    'totalRamGB': 8.0,
    'availableRamGB': 4.0,
    'isTensorSoC': 0.0,
    'socFamily': 8, // unknown
    'socHardware': '',
    'platformLabel': os.label,
    'osName': os.name,
    'osVersion': os.version,
    'cpuModel': '',
    'architecture': '',
    'hostName': '',
    'gpuModel': '',
    'browser': browser.name,
    'browserVersion': browser.version,
    'deviceModel': os.deviceModel,
    'screenResolution':
        screenWidth > 0 && screenHeight > 0 ? '$screenWidth × $screenHeight' : '',
    'isDesktop': 0.0,
  };
}

/// Public IP lookup — hanya dipakai di web (butuh CORS).
Future<String> fetchPublicIp() async {
  const endpoints = [
    'https://api.ipify.org?format=json',
    'https://api64.ipify.org?format=json',
  ];
  for (final url in endpoints) {
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) continue;
      final decoded = jsonDecode(res.body);
      final ip = (decoded is Map) ? decoded['ip'] : null;
      if (ip is String && ip.trim().isNotEmpty) return ip.trim();
    } catch (_) {
      // Coba endpoint berikutnya.
    }
  }
  return '';
}

({String name, String version}) _parseBrowser(String ua) {
  final checks = <(String, RegExp)>[
    ('Microsoft Edge', RegExp(r'Edg/([\d.]+)')),
    ('Opera', RegExp(r'OPR/([\d.]+)')),
    ('Samsung Internet', RegExp(r'SamsungBrowser/([\d.]+)')),
    ('Chrome', RegExp(r'Chrome/([\d.]+)')),
    ('Firefox', RegExp(r'Firefox/([\d.]+)')),
    ('Safari', RegExp(r'Version/([\d.]+).*Safari')),
  ];
  for (final (name, pattern) in checks) {
    final match = pattern.firstMatch(ua);
    if (match != null) {
      return (name: name, version: match.group(1) ?? '');
    }
  }
  if (ua.toLowerCase().contains('firefox')) {
    return (name: 'Firefox', version: '');
  }
  return (name: 'Browser web', version: '');
}

({String name, String version, String label, String deviceModel}) _parseOs(
    String ua) {
  // Android (Chrome, Samsung Internet, dsb).
  final android = RegExp(r'Android\s+([\d.]+)').firstMatch(ua);
  if (android != null) {
    var model = RegExp(r'Android\s+[\d.]+;\s*([^;)]+)')
            .firstMatch(ua)
            ?.group(1)
            ?.trim() ??
        '';
    model = model.replaceAll(RegExp(r'\s*Build/.*$'), '').trim();
    final lower = model.toLowerCase();
    if (lower == 'k' || lower.startsWith('wv') || model.length < 2) {
      model = '';
    }
    final version = android.group(1)!;
    return (
      name: 'Android',
      version: version,
      label: 'Android $version',
      deviceModel: model,
    );
  }

  // iOS / iPadOS.
  final ios = RegExp(r'(?:iPhone|CPU) OS\s+([\d_]+)').firstMatch(ua);
  if (ios != null) {
    final version = ios.group(1)!.replaceAll('_', '.');
    final isPad = ua.contains('iPad');
    final osLabel = isPad ? 'iPadOS' : 'iOS';
    return (
      name: osLabel,
      version: version,
      label: '$osLabel $version',
      deviceModel: isPad ? 'iPad' : 'iPhone',
    );
  }

  if (ua.contains('Windows NT 10.0')) {
    return (
      name: 'Windows',
      version: '',
      label: 'Windows 10/11',
      deviceModel: '',
    );
  }

  final mac = RegExp(r'Mac OS X\s+([\d_]+)').firstMatch(ua);
  if (mac != null) {
    final version = mac.group(1)!.replaceAll('_', '.');
    return (
      name: 'macOS',
      version: version,
      label: 'macOS $version',
      deviceModel: 'Mac',
    );
  }

  if (ua.contains('CrOS')) {
    return (name: 'ChromeOS', version: '', label: 'ChromeOS', deviceModel: '');
  }
  if (ua.contains('Linux')) {
    return (name: 'Linux', version: '', label: 'Linux', deviceModel: '');
  }
  return (name: 'Web', version: '', label: 'Web', deviceModel: '');
}
