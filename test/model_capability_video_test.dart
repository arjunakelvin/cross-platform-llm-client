import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/model_capability.dart';

void main() {
  group('deteksi model video', () {
    test('Hydrogen terdeteksi teks + gambar + video', () {
      final profile = detectModelCapability(
        id: 'api:gemini-google:gemini-4-hydrogen',
        name: 'Gemini 4 Hydrogen',
      );
      expect(profile.canWriteText, isTrue);
      expect(profile.canGenerateImage, isTrue);
      expect(profile.canGenerateVideo, isTrue);
      expect(profile.isMediaOnly, isFalse);
    });

    test('nama model video populer terdeteksi (walau capability kosong)', () {
      for (final id in [
        'openai/sora-2',
        'google/veo-3.1',
        'kling-v2.5',
        'hailuo-02',
        'runway/gen-3-alpha',
        'ltx-video-0.9',
        'vidu/q2',
        'wan2.2-t2v',
      ]) {
        final profile = detectModelCapability(id: id, name: id);
        expect(profile.canGenerateVideo, isTrue, reason: id);
      }
    });

    test('provider metadata video menang walau diberi tag text', () {
      final profile = detectModelCapability(
        id: 'some/new-model',
        name: 'New Model',
        capabilities: const ['text'],
        outputModalities: const ['video'],
      );
      expect(profile.canGenerateVideo, isTrue);
      expect(profile.canWriteText, isFalse);
    });

    test('model chat biasa tidak terdeteksi video', () {
      final profile = detectModelCapability(
        id: 'api:wusrouter-premium:claude-opus-4-6-jailbreak',
        name: 'Claude Opus 4.6 Jailbreak',
      );
      expect(profile.canGenerateVideo, isFalse);
      expect(profile.canWriteText, isTrue);
    });
  });
}
