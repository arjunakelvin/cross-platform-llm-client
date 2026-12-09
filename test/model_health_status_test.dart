import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/dashboard_config_service.dart';

/// Status operasional model dari dashboard admin:
/// `active` (default) / `maintenance` / `offline`.
///
/// Model maintenance/offline tetap tampil di daftar model dengan badge,
/// tetapi [AdminModelInfo.isAvailable] harus false supaya UI bisa
/// menonaktifkan tombol pemakaian dan menghitung statistik "online".
AdminModelInfo _model(String health) => AdminModelInfo(
      modelId: 'model-$health:free',
      name: 'Model $health',
      serverId: 'server-1',
      serverName: 'VPS',
      serverBaseUrl: '',
      runtime: 'api',
      tierAccess: const ['free'],
      contextSize: 128000,
      maxOutput: 8192,
      pricing: const {},
      healthStatus: health,
    );

void main() {
  group('healthStatus model', () {
    test('active dianggap tersedia', () {
      expect(_model('active').isAvailable, isTrue);
    });

    test('online (data lama) tetap tersedia', () {
      expect(_model('online').isAvailable, isTrue);
    });

    test('maintenance tidak tersedia', () {
      expect(_model('maintenance').isAvailable, isFalse);
    });

    test('offline tidak tersedia', () {
      expect(_model('offline').isAvailable, isFalse);
    });

    test('down (alias backend) tidak tersedia', () {
      expect(_model('down').isAvailable, isFalse);
    });

    test('label status berbeda untuk maintenance & offline', () {
      expect(_model('maintenance').healthLabel, 'Maintenance');
      expect(_model('offline').healthLabel, 'Offline');
      expect(_model('active').healthLabel, 'Online');
    });

    test('warna status: hijau / merah', () {
      expect(_model('active').healthColor.toARGB32(), 0xFF30C46B);
      expect(_model('maintenance').healthColor.toARGB32(), 0xFFE5484D);
      expect(_model('offline').healthColor.toARGB32(), 0xFFE5484D);
    });

    test('status tidak dikenal jatuh ke tersedia', () {
      expect(_model('weird').isAvailable, isTrue);
    });
  });
}
