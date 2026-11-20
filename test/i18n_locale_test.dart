import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/core/app_translations.dart';

void main() {
  group('Lokale aplikasi', () {
    test('id & en selalu punya country code (anti null.toString di web)', () {
      final id = appLocaleFromCode('id');
      final en = appLocaleFromCode('en');
      expect(id.languageCode, 'id');
      expect(id.countryCode, 'ID');
      expect(en.languageCode, 'en');
      expect(en.countryCode, 'US');
    });

    test('kode asing jatuh ke Indonesia', () {
      expect(appLocaleFromCode('fr').languageCode, 'id');
      expect(appLocaleFromCode('').countryCode, 'ID');
    });

    test('terjemahan id/en terdaftar', () {
      final translations = AppTranslations();
      expect(translations.keys.containsKey('id'), isTrue);
      expect(translations.keys.containsKey('en'), isTrue);
      expect(translations.keys['id']!['nav.chats'], 'Chat');
      expect(translations.keys['en']!['nav.chats'], 'Chats');
      expect(
        translations.keys['id']!.keys.length,
        translations.keys['en']!.keys.length,
      );
    });
  });
}
