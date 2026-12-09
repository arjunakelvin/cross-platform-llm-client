// Test hitungan context window chat (ala opencode: total context tampil di
// header, auto-compact saat mendekati penuh).
//
// Jalankan: flutter test test/context_window_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/context_window.dart';

void main() {
  group('estimateConversationTokens', () {
    test('menghitung system prompt + pesan + pesan baru', () {
      final tokens = estimateConversationTokens(
        systemChars: 400,
        messageChars: [400, 800],
        pendingChars: 400,
      );
      // chars = 400 + 400 + 8 + 800 + 8 + 400 = 2016 → 504 + 4 + 8 overhead.
      expect(tokens, greaterThan(490));
      expect(tokens, lessThan(530));
    });

    test('kosong tidak pernah negatif', () {
      expect(estimateConversationTokens(systemChars: 0, messageChars: []), 0);
      expect(estimateTokensFromChars(-10), 0);
    });
  });

  group('usableContextTokens', () {
    test('menyisakan ruang untuk jawaban model', () {
      expect(usableContextTokens(8000), 6000); // reserve 2000
      expect(usableContextTokens(128000), 119808); // reserve di-clamp 8k
    });

    test('context tidak diketahui → 0', () {
      expect(usableContextTokens(0), 0);
      expect(usableContextTokens(-5), 0);
    });

    test('context kecil tetap menyisakan sebagian besar jendela', () {
      final usable = usableContextTokens(1024);
      expect(usable, greaterThan(0));
      expect(usable, lessThanOrEqualTo(1024));
    });
  });

  group('shouldCompactContext', () {
    test('tidak kompaksi saat masih lega', () {
      expect(shouldCompactContext(1000, 128000), isFalse);
      expect(shouldCompactContext(1000, 8000), isFalse);
    });

    test('kompaksi saat hampir penuh', () {
      // usable 6000, ambang 0.85 → 5100.
      expect(shouldCompactContext(5200, 8000), isTrue);
      expect(shouldCompactContext(4800, 8000), isFalse);
    });

    test('tanpa context diketahui tidak pernah memaksa', () {
      expect(shouldCompactContext(999999, 0), isFalse);
    });
  });

  group('ContextUsage', () {
    test('label & persentase', () {
      const usage = ContextUsage(used: 6200, window: 128000);
      expect(usage.label, '6.2K / 128K');
      expect(usage.pct, closeTo(0.0484, 0.001));
      expect(usage.nearLimit, isFalse);
      expect(usage.shouldCompact, isFalse);
      expect(usage.remaining, 121800);
    });

    test('persentase dibatasi 0..1', () {
      expect(const ContextUsage(used: -5, window: 100).pct, 0);
      expect(const ContextUsage(used: 500, window: 100).pct, 1);
      expect(const ContextUsage(used: 5, window: 0).pct, 0);
    });

    test('nearLimit pada 75%', () {
      expect(const ContextUsage(used: 75, window: 100).nearLimit, isTrue);
      expect(const ContextUsage(used: 74, window: 100).nearLimit, isFalse);
    });
  });

  group('defaultContextForProvider', () {
    test('provider umum punya context default', () {
      expect(defaultContextForProvider('openai'), 128000);
      expect(defaultContextForProvider('Anthropic'), 128000);
      expect(defaultContextForProvider('google'), 128000);
    });

    test('provider tidak dikenal → 0 (tidak memaksa kompaksi)', () {
      expect(defaultContextForProvider(''), 0);
      expect(defaultContextForProvider('entah'), 0);
    });

    test('gateway Local AI tanpa model terpilih punya default', () {
      expect(defaultContextForProvider('local'), 128000);
      expect(defaultContextForProvider('custom'), 32768);
    });
  });
}
