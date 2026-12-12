/// Metadata satu API key gateway milik akun (tanpa nilai key mentah).
class ApiKeyInfo {
  const ApiKeyInfo({
    required this.id,
    required this.name,
    required this.prefix,
    required this.createdAt,
    required this.expiresAt,
    required this.allowedModels,
  });

  final String id;
  final String name;
  final String prefix;
  final int createdAt;

  /// Waktu kedaluwarsa (ms since epoch). 0 = tidak pernah kedaluwarsa.
  final int expiresAt;

  /// Model yang diizinkan untuk key ini. Kosong = semua model.
  final List<String> allowedModels;

  bool get neverExpires => expiresAt <= 0;

  bool get isExpired =>
      expiresAt > 0 && DateTime.now().millisecondsSinceEpoch >= expiresAt;

  DateTime? get expiresDate => expiresAt > 0
      ? DateTime.fromMillisecondsSinceEpoch(expiresAt)
      : null;

  DateTime? get createdDate =>
      createdAt > 0 ? DateTime.fromMillisecondsSinceEpoch(createdAt) : null;

  factory ApiKeyInfo.fromJson(Map<dynamic, dynamic> json) {
    final models = json['allowedModels'];
    return ApiKeyInfo(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      prefix: (json['prefix'] ?? 'pb_...').toString(),
      createdAt: (json['createdAt'] is num)
          ? (json['createdAt'] as num).toInt()
          : 0,
      expiresAt: (json['expiresAt'] is num)
          ? (json['expiresAt'] as num).toInt()
          : 0,
      allowedModels: models is List
          ? models.map((m) => m.toString()).where((m) => m.isNotEmpty).toList()
          : const <String>[],
    );
  }
}
