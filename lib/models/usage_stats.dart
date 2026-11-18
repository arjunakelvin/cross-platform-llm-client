/// Statistik & log pemakaian AI milik satu akun.
///
/// Sumbernya `GET /api/auth/usage` di worker (chart harian, ringkasan per
/// model, dan log request terakhir). Semua angka berasal dari server supaya
/// pemakaian terhitung walaupun user memakai beberapa perangkat.
library;

class UsageDay {
  const UsageDay({
    required this.date,
    this.requests = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.credits = 0,
    this.errors = 0,
  });

  final DateTime date;
  final int requests;
  final int promptTokens;
  final int completionTokens;
  final double credits;
  final int errors;

  int get tokens => promptTokens + completionTokens;

  factory UsageDay.fromJson(Map<dynamic, dynamic> json) {
    final raw = (json['date'] ?? '').toString();
    return UsageDay(
      date: DateTime.tryParse(raw) ?? DateTime.now(),
      requests: _int(json['requests']),
      promptTokens: _int(json['promptTokens']),
      completionTokens: _int(json['completionTokens']),
      credits: _double(json['credits']),
      errors: _int(json['errors']),
    );
  }
}

class UsageModelStat {
  const UsageModelStat({
    required this.modelId,
    required this.name,
    this.requests = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.credits = 0,
    this.errors = 0,
    this.lastUsedAt = 0,
  });

  final String modelId;
  final String name;
  final int requests;
  final int promptTokens;
  final int completionTokens;
  final double credits;
  final int errors;
  final int lastUsedAt;

  int get tokens => promptTokens + completionTokens;

  factory UsageModelStat.fromJson(Map<dynamic, dynamic> json) {
    final id = (json['modelId'] ?? '').toString();
    return UsageModelStat(
      modelId: id,
      name: (json['name'] ?? id).toString(),
      requests: _int(json['requests']),
      promptTokens: _int(json['promptTokens']),
      completionTokens: _int(json['completionTokens']),
      credits: _double(json['credits']),
      errors: _int(json['errors']),
      lastUsedAt: _int(json['lastUsedAt']),
    );
  }
}

class UsageEvent {
  const UsageEvent({
    required this.at,
    required this.modelId,
    required this.modelName,
    required this.ok,
    this.status = 0,
    this.mode = '',
    this.stream = false,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.credits = 0,
    this.error = '',
    this.durationMs = 0,
    this.rpmLimit = 0,
    this.rpmUsed = 0,
  });

  final int at;
  final String modelId;
  final String modelName;
  final bool ok;
  final int status;
  final String mode;
  final bool stream;
  final int promptTokens;
  final int completionTokens;
  final double credits;
  final String error;
  final int durationMs;

  /// RPM dipakai saat request (0 = RPM tidak aktif/dibebaskan).
  final int rpmLimit;
  final int rpmUsed;

  int get tokens => promptTokens + completionTokens;
  DateTime get time => DateTime.fromMillisecondsSinceEpoch(at);

  factory UsageEvent.fromJson(Map<dynamic, dynamic> json) {
    final id = (json['modelId'] ?? '').toString();
    return UsageEvent(
      at: _int(json['at']),
      modelId: id,
      modelName: (json['modelName'] ?? id).toString(),
      ok: json['ok'] != false && (json['error'] ?? '').toString().isEmpty,
      status: _int(json['status']),
      mode: (json['mode'] ?? '').toString(),
      stream: json['stream'] == true,
      promptTokens: _int(json['promptTokens']),
      completionTokens: _int(json['completionTokens']),
      credits: _double(json['credits']),
      error: (json['error'] ?? '').toString(),
      durationMs: _int(json['durationMs']),
      rpmLimit: _int(json['rpmLimit']),
      rpmUsed: _int(json['rpmUsed']),
    );
  }
}

class UsageTotals {
  const UsageTotals({
    this.requests = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
    this.tokens = 0,
    this.credits = 0,
    this.errors = 0,
  });

  final int requests;
  final int promptTokens;
  final int completionTokens;
  final int tokens;
  final double credits;
  final int errors;

  factory UsageTotals.fromJson(Map<dynamic, dynamic> json) {
    final prompt = _int(json['promptTokens']);
    final completion = _int(json['completionTokens']);
    return UsageTotals(
      requests: _int(json['requests']),
      promptTokens: prompt,
      completionTokens: completion,
      tokens:
          _int(json['tokens']) > 0 ? _int(json['tokens']) : prompt + completion,
      credits: _double(json['credits']),
      errors: _int(json['errors']),
    );
  }
}

class UsageStats {
  const UsageStats({
    this.days = const [],
    this.models = const [],
    this.events = const [],
    this.totals = const UsageTotals(),
    this.updatedAt = 0,
  });

  final List<UsageDay> days;
  final List<UsageModelStat> models;
  final List<UsageEvent> events;
  final UsageTotals totals;
  final int updatedAt;

  factory UsageStats.fromJson(Map<dynamic, dynamic> json) {
    List<T> listOf<T>(Object? value, T Function(Map<dynamic, dynamic>) parse) {
      if (value is! List) return <T>[];
      return value.whereType<Map>().map((item) => parse(item)).toList();
    }

    final totalsRaw = json['totals'];
    return UsageStats(
      days: listOf(json['days'], UsageDay.fromJson),
      models: listOf(json['models'], UsageModelStat.fromJson),
      events: listOf(json['events'], UsageEvent.fromJson),
      totals: totalsRaw is Map
          ? UsageTotals.fromJson(totalsRaw)
          : const UsageTotals(),
      updatedAt: _int(json['updatedAt']),
    );
  }
}

int _int(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

double _double(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}
