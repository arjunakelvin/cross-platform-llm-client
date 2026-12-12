import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/model_capability.dart';

void main() {
  group('deteksi transisi input->output', () {
    test('text-to-image via token capability', () {
      final profile = detectModelCapability(
        capabilities: const ['text-to-image'],
      );
      expect(profile.canTextToImage, isTrue);
      expect(profile.transitionLabel, 'Teks -> Gambar');
    });

    test('image-to-video via transitions param', () {
      final profile = detectModelCapability(
        transitions: const ['image-to-video'],
      );
      expect(profile.canImageToVideo, isTrue);
      expect(profile.transitionLabel, 'Gambar -> Video');
    });

    test('text-to-voice via token', () {
      final profile = detectModelCapability(
        transitions: const ['text-to-voice'],
      );
      expect(profile.canTextToVoice, isTrue);
      expect(profile.transitionLabel, 'Teks -> Suara');
    });

    test('video-to-voice via transitions param', () {
      final profile = detectModelCapability(
        transitions: const ['video-to-voice'],
      );
      expect(profile.canVideoToVoice, isTrue);
      expect(profile.transitionLabel, 'Video -> Suara');
    });

    test('image input + video output -> image-to-video (auto)', () {
      final profile = detectModelCapability(
        inputModalities: const ['image'],
        outputModalities: const ['video'],
      );
      expect(profile.inputs.contains(ModelOutputKind.image), isTrue);
      expect(profile.canImageToVideo, isTrue);
    });

    test('audio output tanpa audio input -> text-to-voice (auto)', () {
      final profile = detectModelCapability(
        outputModalities: const ['audio'],
      );
      expect(profile.canTextToVoice, isTrue);
    });

    test('video input + audio output -> video-to-voice (auto)', () {
      final profile = detectModelCapability(
        inputModalities: const ['video'],
        outputModalities: const ['audio'],
      );
      expect(profile.canVideoToVoice, isTrue);
    });

    test('nama model dengan token text-to-image', () {
      final profile = detectModelCapability(
        id: 'org/some-model-text-to-image',
      );
      expect(profile.canTextToImage, isTrue);
    });

    test('model teks biasa tidak punya transisi', () {
      final profile = detectModelCapability(
        id: 'api:wusrouter-premium:claude-opus-4-6',
      );
      expect(profile.transitionLabels, isEmpty);
      expect(profile.canWriteText, isTrue);
    });
  });
}
