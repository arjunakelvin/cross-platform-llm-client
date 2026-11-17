import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/model_capability.dart';
import 'package:privatelm/services/pdf_intent.dart';

void main() {
  group('PdfIntent.detect', () {
    test('permintaan PDF bahasa Indonesia', () {
      expect(PdfIntent.detect('buatkan rangkuman dan kirim file PDF'), isTrue);
      expect(PdfIntent.detect('tolong buat laporan bulanan dalam pdf'), isTrue);
      expect(PdfIntent.detect('kirim berkas laporan proyek'), isTrue);
    });

    test('permintaan PDF bahasa Inggris', () {
      expect(PdfIntent.detect('create a summary and send the PDF file'), isTrue);
      expect(PdfIntent.detect('export this report as PDF'), isTrue);
    });

    test('bukan permintaan dokumen', () {
      expect(PdfIntent.detect('rangkum percakapan ini'), isFalse);
      expect(PdfIntent.detect('apa itu PDF?'), isFalse);
      expect(PdfIntent.detect('halo, apa kabar?'), isFalse);
    });
  });

  group('PdfIntent.looksLikeRefusal', () {
    test('mendeteksi penolakan membuat file', () {
      expect(
        PdfIntent.looksLikeRefusal(
            'Maaf, saya tidak bisa membuat file PDF karena saya hanya teks.'),
        isTrue,
      );
      expect(
        PdfIntent.looksLikeRefusal(
            "I can't create files, but here is the summary you asked for."),
        isTrue,
      );
    });

    test('jawaban panjang berisi dokumen bukan penolakan', () {
      final long = '# Laporan\n\n${'Isi laporan. ' * 120}';
      expect(PdfIntent.looksLikeRefusal(long), isFalse);
    });
  });

  group('detectModelCapability', () {
    test('model teks dari dashboard', () {
      final profile = detectModelCapability(
        id: 'llama-3.3-70b:free',
        name: 'Llama 3.3 70B',
        capabilities: const ['text', 'tools'],
      );
      expect(profile.canWriteText, isTrue);
      expect(profile.isMediaOnly, isFalse);
      expect(profile.outputLabel, 'Teks');
    });

    test('capability image saja = text-to-image', () {
      final profile = detectModelCapability(
        id: 'black-forest-labs/flux-schnell',
        name: 'FLUX Schnell',
        capabilities: const ['image'],
      );
      expect(profile.canWriteText, isFalse);
      expect(profile.isMediaOnly, isTrue);
      expect(profile.outputLabel, 'Gambar');
      expect(profile.unsupportedDocumentReason, contains('gambar'));
    });

    test('nama model text-to-image terdeteksi walau capability default', () {
      for (final id in [
        'black-forest-labs/flux-1.1-pro',
        'dall-e-3',
        'stabilityai/stable-diffusion-xl',
        'google/imagen-3.0-generate',
        'bytedance/seedream-3',
        'midjourney-v6',
      ]) {
        final profile = detectModelCapability(id: id, name: id);
        expect(profile.canWriteText, isFalse, reason: id);
      }
    });

    test('output modality provider menang (OpenRouter)', () {
      final image = detectModelCapability(
        id: 'some/new-image-model',
        name: 'New Image Model',
        capabilities: const ['text'],
        outputModalities: const ['image'],
      );
      expect(image.canWriteText, isFalse);
      expect(image.outputLabel, 'Gambar');

      final text = detectModelCapability(
        id: 'some/chat-model',
        name: 'Chat Model',
        capabilities: const ['image'],
        outputModalities: const ['text'],
      );
      expect(text.canWriteText, isTrue);
    });

    test('gemini image tetap dianggap bisa teks', () {
      final profile = detectModelCapability(
        id: 'google/gemini-2.5-flash-image-preview',
        name: 'Gemini 2.5 Flash Image',
      );
      expect(profile.canWriteText, isTrue);
    });

    test('video & audio tidak bisa menulis dokumen', () {
      expect(
        detectModelCapability(id: 'openai/sora-2', name: 'Sora 2').canWriteText,
        isFalse,
      );
      expect(
        detectModelCapability(id: 'suno/v4', name: 'Suno v4').canWriteText,
        isFalse,
      );
    });

    test('runtime stable diffusion selalu gambar', () {
      final profile = detectModelCapability(
        id: 'my-model',
        name: 'My Model',
        runtime: 'sd',
      );
      expect(profile.canWriteText, isFalse);
    });
  });
}
