import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/media_intent.dart';

void main() {
  group('wantsImage', () {
    test('permintaan gambar bahasa Indonesia', () {
      expect(wantsImage('buat gambar kucing lucu'), isTrue);
      expect(wantsImage('buatkan gambar pemandangan gunung'), isTrue);
      expect(wantsImage('tolong buat ilustrasi untuk buku'), isTrue);
      expect(wantsImage('lukis pemandangan laut'), isTrue);
      expect(wantsImage('buat logo untuk kafe saya'), isTrue);
    });

    test('permintaan gambar bahasa Inggris', () {
      expect(wantsImage('create image of a sunset'), isTrue);
      expect(wantsImage('generate an image of a robot'), isTrue);
      expect(wantsImage('draw me a fox'), isTrue);
    });

    test('bukan permintaan gambar', () {
      expect(wantsImage('say hello'), isFalse);
      expect(wantsImage('apa itu image?'), isFalse);
      expect(wantsImage('jelaskan cara membuat gambar manual'), isFalse);
      expect(wantsImage('halo, apa kabar?'), isFalse);
      expect(wantsImage(''), isFalse);
    });
  });

  group('wantsVideo', () {
    test('permintaan video bahasa Indonesia', () {
      expect(wantsVideo('buat video kucing mengejar laser'), isTrue);
      expect(wantsVideo('buatkan video promosi produk'), isTrue);
      expect(wantsVideo('tolong buat video tentang laut'), isTrue);
      expect(wantsVideo('bikin animasi seekor naga'), isTrue);
    });

    test('permintaan video bahasa Inggris', () {
      expect(wantsVideo('generate video of a waterfall'), isTrue);
      expect(wantsVideo('create a video of a dancer'), isTrue);
      expect(wantsVideo('text to video of a city at night'), isTrue);
    });

    test('bukan permintaan video', () {
      expect(wantsVideo('say hello'), isFalse);
      expect(wantsVideo('jelaskan cara membuat video sendiri'), isFalse);
      expect(wantsVideo('apa itu video?'), isFalse);
      expect(wantsVideo(''), isFalse);
    });
  });
}
