import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/models/usage_stats.dart';

void main() {
  test('UsageStats mem-parse respons /api/auth/usage', () {
    final stats = UsageStats.fromJson({
      'days': [
        {
          'date': '2026-11-16',
          'requests': 4,
          'promptTokens': 1200,
          'completionTokens': 300,
          'tokens': 1500,
          'credits': 0.0012,
          'errors': 1,
        },
        {
          'date': '2026-11-17',
          'requests': 0,
          'promptTokens': 0,
          'completionTokens': 0,
          'tokens': 0,
          'credits': 0,
          'errors': 0,
        },
      ],
      'models': [
        {
          'modelId': 'uji:model:free',
          'name': 'Model Uji',
          'requests': 4,
          'promptTokens': 1200,
          'completionTokens': 300,
          'tokens': 1500,
          'credits': 0.0012,
          'errors': 1,
          'lastUsedAt': 1700000000000,
        },
      ],
      'events': [
        {
          'at': 1700000000000,
          'modelId': 'uji:model:free',
          'modelName': 'Model Uji',
          'ok': false,
          'status': 503,
          'mode': 'token',
          'stream': false,
          'promptTokens': 10,
          'completionTokens': 0,
          'credits': 0,
          'error': 'Layanan model sedang tidak tersedia (503).',
          'durationMs': 120,
        },
      ],
      'totals': {
        'requests': 4,
        'promptTokens': 1200,
        'completionTokens': 300,
        'tokens': 1500,
        'credits': 0.0012,
        'errors': 1,
      },
      'updatedAt': 1700000000000,
    });

    expect(stats.days, hasLength(2));
    expect(stats.days.first.requests, 4);
    expect(stats.days.first.tokens, 1500);
    expect(stats.days.first.errors, 1);
    expect(stats.days.first.date.year, 2026);

    expect(stats.models.single.modelId, 'uji:model:free');
    expect(stats.models.single.name, 'Model Uji');
    expect(stats.models.single.tokens, 1500);

    expect(stats.events.single.ok, isFalse);
    expect(stats.events.single.status, 503);
    expect(stats.events.single.error, contains('503'));

    expect(stats.totals.requests, 4);
    expect(stats.totals.tokens, 1500);
    expect(stats.totals.credits, closeTo(0.0012, 1e-9));
    expect(stats.totals.errors, 1);
  });

  test('UsageStats tahan respons kosong / field hilang', () {
    final stats = UsageStats.fromJson(const {});
    expect(stats.days, isEmpty);
    expect(stats.models, isEmpty);
    expect(stats.events, isEmpty);
    expect(stats.totals.requests, 0);
    expect(stats.totals.tokens, 0);
  });

  test('UsageDay menghitung total token dari prompt + completion', () {
    final day = UsageDay.fromJson({
      'date': '2026-11-17',
      'promptTokens': 90,
      'completionTokens': 10,
    });
    expect(day.tokens, 100);
    expect(day.requests, 0);
  });
}
