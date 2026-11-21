/// Varian cara menjawab yang bisa dipilih user di chat.
/// `auto` memakai deteksi model (default), sisanya mengubah budget/reasoning.
class ResponseVariant {
  const ResponseVariant({
    required this.key,
    required this.label,
    required this.description,
    this.maxTokens,
    this.effort,
  });

  final String key;
  final String label;
  final String description;

  /// Null = biarkan gateway yang memutus (mode Auto).
  final int? maxTokens;

  /// Effort reasoning untuk provider yang mendukung (mis. OpenRouter).
  final String? effort;

  bool get isAuto => key == 'auto';
}

const responseVariants = <ResponseVariant>[
  ResponseVariant(
    key: 'auto',
    label: 'Default',
    description: 'Deteksi otomatis sesuai model',
  ),
  ResponseVariant(
    key: 'hemat',
    label: 'Hemat',
    description: 'Token sedikit, reasoning rendah',
    maxTokens: 4096,
    effort: 'low',
  ),
  ResponseVariant(
    key: 'low',
    label: 'Low',
    description: 'Budget aman 8k, reasoning rendah',
    maxTokens: 8192,
    effort: 'low',
  ),
  ResponseVariant(
    key: 'easy',
    label: 'Easy',
    description: 'Jawaban ringkas & cepat',
    maxTokens: 8192,
    effort: 'low',
  ),
  ResponseVariant(
    key: 'high',
    label: 'High',
    description: 'Budget besar untuk tugas berat',
    maxTokens: 32768,
    effort: 'high',
  ),
  ResponseVariant(
    key: 'fast',
    label: 'Fast',
    description: 'Respons cepat, token dibatasi',
    maxTokens: 4096,
    effort: 'low',
  ),
  ResponseVariant(
    key: 'super',
    label: 'Super Fast',
    description: 'Paling cepat & paling hemat',
    maxTokens: 4096,
    effort: 'low',
  ),
];

ResponseVariant resolveResponseVariant(String key) => responseVariants.firstWhere(
      (v) => v.key == key,
      orElse: () => responseVariants.first,
    );
