import '../models/ai_model.dart';

/// Jenis keluaran (output) sebuah model.
///
/// Dipakai untuk mendeteksi otomatis apakah model bisa menulis teks/dokumen
/// atau hanya menghasilkan media (gambar/audio/video) - mirip label
/// "output modalities" di OpenRouter.
enum ModelOutputKind { text, image, audio, video }

/// Profil kemampuan satu model: apa yang bisa dihasilkan & diterima.
class ModelCapabilityProfile {
  const ModelCapabilityProfile({
    required this.modelName,
    required this.outputs,
    this.inputs = const <ModelOutputKind>{},
    this.source = '',
    this.explicitTransitions = const <String>{},
  });

  /// Nama model yang ditampilkan ke user (boleh kosong).
  final String modelName;

  /// Kemampuan menghasilkan teks/gambar/audio/video.
  final Set<ModelOutputKind> outputs;

  /// Kemampuan menerima input gambar/audio/video (vision, audio-in, dll).
  final Set<ModelOutputKind> inputs;

  /// Sumber deteksi: `dashboard`, `provider`, `nama model`, `lokal`, dsb.
  final String source;

  /// Transisi input->output yang ditentukan eksplisit
  /// (mis. dari metadata provider / token nama model).
  final Set<String> explicitTransitions;

  bool get canWriteText => outputs.contains(ModelOutputKind.text);
  bool get canGenerateImage => outputs.contains(ModelOutputKind.image);
  bool get canGenerateAudio => outputs.contains(ModelOutputKind.audio);
  bool get canGenerateVideo => outputs.contains(ModelOutputKind.video);

  /// Deteksi otomatis: pasangan input -> output yang terbentuk dari
  /// kombinasi inputs dan outputs. Ini juga mengikuti transisi eksplisit.
  bool get canTextToImage =>
      canGenerateImage || explicitTransitions.contains('text->image');
  bool get canImageToVideo =>
      (inputs.contains(ModelOutputKind.image) && canGenerateVideo) ||
      explicitTransitions.contains('image->video');
  bool get canTextToVoice =>
      (canGenerateAudio && !inputs.contains(ModelOutputKind.audio)) ||
      explicitTransitions.contains('text->audio');
  bool get canVideoToVoice =>
      (inputs.contains(ModelOutputKind.video) && canGenerateAudio) ||
      explicitTransitions.contains('video->audio');
  bool get canVideoToVideo =>
      (inputs.contains(ModelOutputKind.video) && canGenerateVideo) ||
      explicitTransitions.contains('video->video');

  List<String> get transitionLabels {
    final labels = <String>[];
    if (canTextToImage) labels.add('Teks -> Gambar');
    if (canImageToVideo) labels.add('Gambar -> Video');
    if (canTextToVoice) labels.add('Teks -> Suara');
    if (canVideoToVoice) labels.add('Video -> Suara');
    if (canVideoToVideo && !canImageToVideo) labels.add('Video -> Video');
    return labels;
  }

  /// Transisi sebagai token ternormalisasi, untuk ikon/badge per transisi.
  List<String> get transitionTokens {
    final tokens = <String>[];
    if (canTextToImage) tokens.add('text->image');
    if (canImageToVideo) tokens.add('image->video');
    if (canTextToVoice) tokens.add('text->audio');
    if (canVideoToVoice) tokens.add('video->audio');
    if (canVideoToVideo && !canImageToVideo) tokens.add('video->video');
    return tokens;
  }

  String get transitionLabel => transitionLabels.join(' + ');

  /// Model yang sama sekali tidak bisa menulis teks (hanya media).
  bool get isMediaOnly => !canWriteText;

  /// Label ringkas untuk UI, mis. "Teks + Gambar".
  String get outputLabel {
    if (outputs.isEmpty) return 'Tidak diketahui';
    // Urutan tampil: teks dulu, lalu media.
    const order = [
      ModelOutputKind.text,
      ModelOutputKind.image,
      ModelOutputKind.audio,
      ModelOutputKind.video,
    ];
    final labels = <String>[];
    for (final kind in order) {
      if (outputs.contains(kind)) labels.add(_kindLabel(kind));
    }
    return labels.join(' + ');
  }

  /// Penjelasan singkat untuk pesan "model tidak mendukung".
  String get unsupportedDocumentReason {
    if (canWriteText) return '';
    switch (outputs.isEmpty ? null : outputs.first) {
      case ModelOutputKind.image:
        return 'hanya bisa menghasilkan gambar';
      case ModelOutputKind.audio:
        return 'hanya bisa menghasilkan audio';
      case ModelOutputKind.video:
        return 'hanya bisa menghasilkan video';
      default:
        return 'tidak bisa menghasilkan teks';
    }
  }

  static String _kindLabel(ModelOutputKind kind) {
    switch (kind) {
      case ModelOutputKind.text:
        return 'Teks';
      case ModelOutputKind.image:
        return 'Gambar';
      case ModelOutputKind.audio:
        return 'Audio';
      case ModelOutputKind.video:
        return 'Video';
    }
  }
}

/// Deteksi otomatis kemampuan model dari beberapa sumber, berurutan:
///
/// 1. `outputModalities` (metadata provider, mis. OpenRouter
///    `architecture.output_modalities`).
/// 2. `capabilities` dari dashboard admin (`text`, `image`, `vision`,
///    `file`, `pdf`, `tools`, `audio`, `video`).
/// 3. Nama/ID model & runtime (fallback untuk model text-to-image populer
///    seperti FLUX, DALLA-E, Stable Diffusion, Imagen, Seedream, dsb).
/// 4. Default: model teks (model chat biasa).
ModelCapabilityProfile detectModelCapability({
  String id = '',
  String name = '',
  String runtime = '',
  List<String> capabilities = const <String>[],
  List<String> outputModalities = const <String>[],
  List<String> inputModalities = const <String>[],
  List<String> transitions = const <String>[],
}) {
  final haystack = '$id $name'.toLowerCase();
  final caps = capabilities
      .map((value) => value.trim().toLowerCase())
      .where((value) => value.isNotEmpty)
      .toSet();
  final outs = outputModalities
      .map((value) => value.trim().toLowerCase())
      .where((value) => value.isNotEmpty)
      .toSet();
  final ins = inputModalities
      .map((value) => value.trim().toLowerCase())
      .where((value) => value.isNotEmpty)
      .toSet();

  final outputs = <ModelOutputKind>{};
  final inputs = <ModelOutputKind>{};
  final explicitTransitions = transitions
      .map(_normalizeTransition)
      .where((value) => value.isNotEmpty)
      .toSet();
  // Transisi eksplisit juga bisa berasal dari token capability
  // seperti `text-to-image`, `image-to-video`, `text-to-voice`, `video-to-voice`.
  for (final cap in caps) {
    final t = _transitionFromToken(cap);
    if (t != null) explicitTransitions.add(t);
  }
  // Transisi eksplisit juga bisa berasal dari nama model, mis.
  // `some-model-text-to-image` atau `image-to-video`.
  for (final token in _transitionsFromHaystack(haystack)) {
    explicitTransitions.add(token);
  }

  var source = '';

  if (ins.contains('image')) {
    inputs.add(ModelOutputKind.image);
  }
  if (ins.contains('video')) {
    inputs.add(ModelOutputKind.video);
  }
  if (ins.contains('audio')) inputs.add(ModelOutputKind.audio);
  if (caps.contains('vision')) inputs.add(ModelOutputKind.image);
  if (caps.contains('audio')) inputs.add(ModelOutputKind.audio);

  if (outs.isNotEmpty) {
    source = 'metadata provider';
    if (outs.contains('text')) outputs.add(ModelOutputKind.text);
    if (outs.contains('image')) outputs.add(ModelOutputKind.image);
    if (outs.contains('audio')) outputs.add(ModelOutputKind.audio);
    if (outs.contains('video')) outputs.add(ModelOutputKind.video);
  }

  // Capability eksplisit dari dashboard. `image` = model menghasilkan gambar;
  // `vision` = model bisa membaca gambar (input), bukan output.
  if (outputs.isEmpty) {
    final hasMediaCap = caps.contains('image') ||
        caps.contains('audio') ||
        caps.contains('video');
    if (hasMediaCap) {
      source = 'dashboard';
      if (caps.contains('text')) outputs.add(ModelOutputKind.text);
      if (caps.contains('image')) outputs.add(ModelOutputKind.image);
      if (caps.contains('audio')) outputs.add(ModelOutputKind.audio);
      if (caps.contains('video')) outputs.add(ModelOutputKind.video);
    }
  }

  // Runtime Stable Diffusion / file bobot gambar selalu menghasilkan gambar.
  if (outputs.isEmpty &&
      (runtime == AiModel.runtimeSd ||
          runtime == 'sd' ||
          haystack.endsWith('.safetensors') ||
          haystack.endsWith('.ckpt'))) {
    source = 'lokal';
    outputs.add(ModelOutputKind.image);
  }

  // Gemini Hydrogen multi-modal (teks + gambar + video) sudah diketahui.
  if (outputs.isEmpty && haystack.contains('hydrogen')) {
    source = source.isEmpty ? 'nama model' : source;
    outputs.add(ModelOutputKind.text);
    outputs.add(ModelOutputKind.image);
    outputs.add(ModelOutputKind.video);
  }

  // Fallback nama/ID model populer - ini yang membuat model text-to-image
  // tetap terdeteksi walau dashboard belum mengisi capabilities.
  if (outputs.isEmpty) {
    final media = _mediaKindFromName(haystack);
    if (media != null) {
      source = source.isEmpty ? 'nama model' : source;
      outputs.add(media);
    }
  }

  if (outputs.isEmpty) {
    // Model chat biasa (termasuk yang punya tools/file/pdf) bisa menulis teks.
    source = source.isEmpty ? 'default teks' : source;
    outputs.add(ModelOutputKind.text);
  }

  return ModelCapabilityProfile(
    modelName: name.trim(),
    outputs: outputs,
    inputs: inputs,
    source: source,
    explicitTransitions: explicitTransitions,
  );
}

/// Deteksi transisi eksplisit dari nama model, mis. `text-to-image`,
/// `txt to voice`, `image-to-video`, `video-to-voice`.
List<String> _transitionsFromHaystack(String haystack) {
  final tokens = <String>[];
  if (RegExp(r'text[- ]?to[- ]?image|t2i').hasMatch(haystack)) {
    tokens.add('text->image');
  }
  if (RegExp(r'image[- ]?to[- ]?video|img2vid|i2v').hasMatch(haystack)) {
    tokens.add('image->video');
  }
  if (RegExp(r'text[- ]?to[- ]?voice|txt[- ]?to[- ]?voice').hasMatch(haystack)) {
    tokens.add('text->audio');
  }
  if (RegExp(r'video[- ]?to[- ]?voice|v2v').hasMatch(haystack)) {
    tokens.add('video->audio');
  }
  if (RegExp(r'video[- ]?to[- ]?video').hasMatch(haystack)) {
    tokens.add('video->video');
  }
  return tokens;
}

/// Normalisasi string transisi seperti `text-to-image`, `txt to voice`,
/// `image to video`, `video-to-voice`, `text->image`.
String _normalizeTransition(String raw) {
  final v = raw.trim().toLowerCase();
  final parts = v
      .split(RegExp(r'->|to'))
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.length != 2) return '';
  final from = _transitionSide(parts[0]);
  final to = _transitionSide(parts[1]);
  if (from == null || to == null) return '';
  return '$from->$to';
}

String? _transitionSide(String s) {
  if (s.contains('text') || s.contains('txt')) return 'text';
  if (s.contains('image') || s.contains('img')) return 'image';
  if (s.contains('video') || s.contains('vid')) return 'video';
  if (s.contains('voice') || s.contains('audio') || s.contains('tts')) {
    return 'audio';
  }
  return null;
}

/// Token capability khusus transisi, mis. `text-to-image`.
String? _transitionFromToken(String token) {
  final normalized = _normalizeTransition(token);
  return normalized.isEmpty ? null : normalized;
}

/// Pola nama model media-only yang umum dipakai provider.
ModelOutputKind? _mediaKindFromName(String haystack) {
  const video = [
    'sora',
    'veo',
    'kling',
    'klingai',
    'seedance',
    'hailuo',
    'minimax-video',
    'runway',
    'luma-ray',
    'pika',
    'hunyuan-video',
    'cogvideo',
    'mochi-video',
    'wan-t2v',
    'wan2.1-t2v',
    'wan2.2-t2v',
    'ltxv',
    'ltx-video',
    'vidu',
    'gen-3',
    'gen3',
  ];
  const audio = [
    'suno',
    'lyria',
    'elevenlabs',
    'musicgen',
    'stable-audio',
    'whisper',
    'tts-1',
    'gpt-4o-mini-tts',
    'speech-02',
  ];
  const image = [
    'flux',
    'stable-diffusion',
    'stable_diffusion',
    'sdxl',
    'sd3',
    'sd-turbo',
    'dall-e',
    'dalle',
    'gpt-image',
    'imagen',
    'seedream',
    'seededit',
    'recraft',
    'ideogram',
    'midjourney',
    'kolors',
    'playground-v2',
    'hunyuan-image',
    'qwen-image',
    'grok-2-image',
    'grok-image',
    'luma-photon',
  ];
  bool has(List<String> needles) => needles.any(haystack.contains);

  // Gemini "flash image" juga bisa menulis teks, jadi jangan dikunci.
  if (haystack.contains('gemini')) return null;
  if (has(video)) return ModelOutputKind.video;
  if (has(audio)) return ModelOutputKind.audio;
  if (has(image)) return ModelOutputKind.image;
  return null;
}
