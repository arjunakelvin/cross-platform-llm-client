import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/core/app_translations.dart';

void main() {
  group('Lokale aplikasi', () {
    test('default Inggris & selalu punya country code (anti null.toString di web)', () {
      final locale = appLocaleFromCode('id');
      expect(locale.languageCode, 'en');
      expect(locale.countryCode, 'US');
      expect(appLocaleFromCode('').languageCode, 'en');
    });

    test('terjemahan Inggris terdaftar', () {
      final translations = AppTranslations();
      expect(translations.keys.containsKey('en'), isTrue);
      expect(translations.keys['en']!['nav.chats'], 'Chats');
      expect(translations.keys['en']!['chat.searchingWeb'],
          'Searching the web…');
    });
  });
}
