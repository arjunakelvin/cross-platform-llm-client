import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:ffi/ffi.dart' show calloc;
import 'package:llama_flutter_android/llama_flutter_android.dart';

/// Detected SoC family.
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

SocFamily _detectSocFamily(String cpuinfo, String hardware) {
  final lower = cpuinfo.toLowerCase();
  final hwLower = hardware.toLowerCase();

  // Google Tensor (Pixel 6/7/8/9)
  if (RegExp(r'gs\d{3}').hasMatch(hwLower) ||
      lower.contains('google tensor')) {
    return SocFamily.googleTensor;
  }

  // Qualcomm Snapdragon
  if (hwLower.contains('qcom') ||
      hwLower.contains('qualcomm') ||
      hwLower.contains('snapdragon') ||
      RegExp(r'\bsm\d{4,}').hasMatch(hwLower) ||
      lower.contains('snapdragon')) {
    return SocFamily.snapdragon;
  }

  // MediaTek Dimensity / Helio
  if (hwLower.contains('mt6') ||
      hwLower.contains('mt8') ||
      lower.contains('mediatek') ||
      lower.contains('dimensity') ||
      lower.contains('helio')) {
    return SocFamily.mediatek;
  }

  // Samsung Exynos
  if (hwLower.contains('exynos') || lower.contains('exynos')) {
    return SocFamily.exynos;
  }

  // Unisoc
  if (hwLower.contains('unisoc') ||
      hwLower.contains('spreadtrum') ||
      RegExp(r'\bsc\d{4}').hasMatch(hwLower)) {
    return SocFamily.unisoc;
  }

  // Rockchip
  if (hwLower.contains('rockchip') || RegExp(r'\brk\d').hasMatch(hwLower)) {
    return SocFamily.rockchip;
  }

  // Huawei Hisilicon / Kirin
  if (hwLower.contains('hisilicon') ||
      lower.contains('kirin') ||
      lower.contains('hisi')) {
    return SocFamily.hisilicon;
  }

  // Apple (iOS path doesn't hit this, but keep for completeness)
  if (lower.contains('apple')) {
    return SocFamily.apple;
  }

  return SocFamily.unknown;
}

/// Native (Android/iOS/macOS/Linux/Windows) device info implementation.
Future<Map<String, dynamic>> getDeviceInfo() async {
  double totalRam = 4.0;
  double availableRam = 2.0;
  SocFamily socFamily = SocFamily.unknown;
  String hardware = '';

  String platformLabel = '';
  String osName = '';
  String osVersion = '';
  String cpuModel = '';
  String architecture = '';
  String hostName = '';
  String gpuModel = '';

  try {
    if (Platform.isAndroid || Platform.isLinux) {
      final meminfo = await File('/proc/meminfo').readAsString();
      final totalMatch = RegExp(r'MemTotal:\s+(\d+)').firstMatch(meminfo);
      if (totalMatch != null) {
        totalRam = int.parse(totalMatch.group(1)!) / 1024 / 1024;
      }
      final availMatch = RegExp(r'MemAvailable:\s+(\d+)').firstMatch(meminfo);
      if (availMatch != null) {
        availableRam = int.parse(availMatch.group(1)!) / 1024 / 1024;
      }

      // Detect SoC family from /proc/cpuinfo
      try {
        final cpuinfo = await File('/proc/cpuinfo').readAsString();
        hardware = RegExp(r'Hardware\s*:\s*(.+)', caseSensitive: false)
                .firstMatch(cpuinfo)
                ?.group(1)
                ?.trim() ??
            '';
        socFamily = _detectSocFamily(cpuinfo, hardware);
      } catch (_) {}

      osName = Platform.isAndroid ? 'Android' : 'Linux';
      osVersion = Platform.operatingSystemVersion;
      platformLabel = osName;
      architecture =
          _friendlyArch(Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '');
    } else if (Platform.isIOS) {
      final plugin = LlamaHostApi();
      final gpuInfo = await plugin.detectGpu();
      totalRam = gpuInfo.deviceLocalMemoryBytes / (1024 * 1024 * 1024);
      availableRam = gpuInfo.freeRamBytes / (1024 * 1024 * 1024);
      socFamily = SocFamily.apple;
      osName = 'iOS';
      osVersion = Platform.operatingSystemVersion;
      platformLabel = osName;
    } else if (Platform.isMacOS) {
      totalRam = 16.0;
      availableRam = 8.0;
      socFamily = SocFamily.apple;
      osName = 'macOS';
      osVersion = Platform.operatingSystemVersion;
      platformLabel = osName;
    } else if (Platform.isWindows) {
      final memory = _windowsMemory();
      if (memory != null) {
        totalRam = memory.total;
        availableRam = memory.available;
      }
      final raw = Platform.operatingSystemVersion;
      // Dart di Windows biasanya hanya memberi "Windows 10"/"Windows 11",
      // jadi nomor build diambil dari registry (CurrentBuildNumber + UBR).
      var build = int.tryParse(
            RegExp(r'(\d+)\.(\d+)\.(\d+)').firstMatch(raw)?.group(3) ?? '',
          ) ??
          0;
      if (build == 0) {
        final buildRaw = await _windowsRegistryValue(
          r'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion',
          'CurrentBuildNumber',
        );
        build = _parseRegistryInt(buildRaw);
      }
      var ubr = 0;
      if (build > 0) {
        final ubrRaw = await _windowsRegistryValue(
          r'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion',
          'UBR',
        );
        ubr = _parseRegistryInt(ubrRaw);
      }
      osName = build >= 22000
          ? 'Windows 11'
          : (build > 0 ? 'Windows 10' : 'Windows');
      osVersion =
          build > 0 ? 'Build $build${ubr > 0 ? '.$ubr' : ''}' : raw;
      platformLabel = build > 0 ? '$osName · Build $build' : osName;
      architecture = _friendlyArch(
          Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '');
      hostName = Platform.localHostname;
      cpuModel = await _windowsRegistryValue(
        r'HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0',
        'ProcessorNameString',
      );
      if (cpuModel.isEmpty) {
        cpuModel = Platform.environment['PROCESSOR_IDENTIFIER'] ?? '';
      }
      gpuModel = await _windowsRegistryValue(
        r'HKLM\SYSTEM\CurrentControlSet\Control\Class'
        r'\{4d36e968-e325-11ce-bfc1-08002be10318}\0000',
        'DriverDesc',
      );
    }
  } catch (e) {
    print('[DeviceInfo] Failed to read device info: $e');
  }

  return {
    'totalRamGB': totalRam,
    'availableRamGB': availableRam,
    'isTensorSoC': socFamily == SocFamily.googleTensor ? 1.0 : 0.0,
    'socFamily': socFamily.index,
    'socHardware': hardware,
    'platformLabel': platformLabel,
    'osName': osName,
    'osVersion': osVersion,
    'cpuModel': cpuModel,
    'architecture': architecture,
    'hostName': hostName,
    'gpuModel': gpuModel,
    'browser': '',
    'browserVersion': '',
    'deviceModel': '',
    'screenResolution': '',
    'isDesktop': (Platform.isWindows || Platform.isMacOS || Platform.isLinux)
        ? 1.0
        : 0.0,
  };
}

/// IP publik hanya relevan di web (lihat `device_info_web.dart`).
Future<String> fetchPublicIp() async => '';

/// Total/available physical memory on Windows via `GlobalMemoryStatusEx`.
({double total, double available})? _windowsMemory() {
  try {
    final kernel32 = ffi.DynamicLibrary.open('kernel32.dll');
    final fn = kernel32.lookupFunction<
        ffi.Int32 Function(ffi.Pointer<_MemoryStatusEx>),
        int Function(ffi.Pointer<_MemoryStatusEx>)>('GlobalMemoryStatusEx');
    final buffer = calloc<_MemoryStatusEx>();
    try {
      buffer.ref.dwLength = ffi.sizeOf<_MemoryStatusEx>();
      if (fn(buffer) == 0) return null;
      const gb = 1024 * 1024 * 1024;
      return (
        total: buffer.ref.ullTotalPhys / gb,
        available: buffer.ref.ullAvailPhys / gb,
      );
    } finally {
      calloc.free(buffer);
    }
  } catch (_) {
    return null;
  }
}

/// Reads a single value from the Windows registry (`reg query`).
Future<String> _windowsRegistryValue(String key, String value) async {
  try {
    final result = await Process.run('reg', ['query', key, '/v', value]);
    if (result.exitCode != 0) return '';
    for (final line in result.stdout.toString().split('\n')) {
      if (!line.contains(value)) continue;
      final parts = line.trim().split(RegExp(r'\s{2,}'));
      if (parts.length >= 3) return parts.last.trim();
    }
  } catch (_) {}
  return '';
}

/// Registry bisa mengembalikan desimal (`19045`) atau hex (`0xfce`, REG_DWORD).
int _parseRegistryInt(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return 0;
  final hex = RegExp(r'^0x([0-9a-fA-F]+)$').firstMatch(text);
  if (hex != null) return int.tryParse(hex.group(1)!, radix: 16) ?? 0;
  return int.tryParse(text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
}

String _friendlyArch(String raw) {  switch (raw.toUpperCase()) {
    case 'AMD64':
      return 'x64';
    case 'ARM64':
      return 'ARM64';
    case 'X86':
      return 'x86';
    default:
      return raw;
  }
}

final class _MemoryStatusEx extends ffi.Struct {
  @ffi.Uint32()
  external int dwLength;

  @ffi.Uint32()
  external int dwMemoryLoad;

  @ffi.Uint64()
  external int ullTotalPhys;

  @ffi.Uint64()
  external int ullAvailPhys;

  @ffi.Uint64()
  external int ullTotalPageFile;

  @ffi.Uint64()
  external int ullAvailPageFile;

  @ffi.Uint64()
  external int ullTotalVirtual;

  @ffi.Uint64()
  external int ullAvailVirtual;

  @ffi.Uint64()
  external int ullAvailExtendedVirtual;
}
