import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/models/api_key_info.dart';

void main() {
  group('ApiKeyInfo.fromJson', () {
    test('membaca metadata lengkap', () {
      final info = ApiKeyInfo.fromJson({
        'id': 'key-1',
        'name': 'CLI laptop',
        'prefix': 'pb_abcd',
        'createdAt': 1000,
        'expiresAt': 2000,
        'allowedModels': ['pbai/model-a', 'pbai/model-b'],
      });
      expect(info.id, 'key-1');
      expect(info.name, 'CLI laptop');
      expect(info.prefix, 'pb_abcd');
      expect(info.expiresAt, 2000);
      expect(info.neverExpires, isFalse);
      expect(info.allowedModels, ['pbai/model-a', 'pbai/model-b']);
    });

    test('expiresAt 0 berarti never dan field hilang tetap aman', () {
      final info = ApiKeyInfo.fromJson({'name': 'default'});
      expect(info.neverExpires, isTrue);
      expect(info.expiresDate, isNull);
      expect(info.allowedModels, isEmpty);
      expect(info.prefix, 'pb_...');
    });
  });
}
