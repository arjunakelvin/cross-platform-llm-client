import 'dart:convert';
import 'dart:typed_data';

/// Satu sumber web yang dipakai model saat menjawab (ditampilkan sebagai
/// tautan/kutipan bergaya Gemini di bawah jawaban).
class WebCitation {
  const WebCitation({
    required this.title,
    required this.url,
    this.snippet = '',
  });

  final String title;
  final String url;
  final String snippet;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'title': title,
        'url': url,
        'snippet': snippet,
      };

  factory WebCitation.fromMap(Map<dynamic, dynamic> map) => WebCitation(
        title: (map['title'] ?? '').toString(),
        url: (map['url'] ?? '').toString(),
        snippet: (map['snippet'] ?? '').toString(),
      );
}

class ChatMessage {
  final String id;
  final String chatId;
  final String role; // 'user', 'assistant', 'system', 'cmd'
  final String content;
  final String? imageBase64; // For multimodal
  final String? videoBase64; // Video yang dihasilkan model (data URI/base64)
  final String? imagePath;
  final String? fileName;
  final String? fileContent;
  final String? filePath;
  final String? fileType;
  final int? fileSize;
  final String? cmdOutput; // Result of CMD: execution
  final bool isCommand;
  final double? tokensPerSec;
  final int? thoughtDurationSeconds;
  final int? imageGenDurationMs; // Time taken to generate image locally
  final int? responseDurationMs; // Durasi dari kirim → selesai dijawab (ms)
  final String? usedModel; // Model yang menjawab (untuk ditampilkan di footer)
  final String? pdfSource; // Teks penuh dokumen (isi PDF) — tidak ditampilkan
  final List<WebCitation>? webSources; // Sumber web (kutipan [1], [2], …)
  final DateTime timestamp;

  // Cache decoded bytes to prevent flickering on re-build
  Uint8List? _decodedImageBytes;
  Uint8List? get decodedImageBytes {
    if (imageBase64 == null) return null;
    _decodedImageBytes ??= base64Decode(imageBase64!);
    return _decodedImageBytes;
  }

  ChatMessage({
    required this.id,
    required this.chatId,
    required this.role,
    required this.content,
    this.imageBase64,
    this.videoBase64,
    this.imagePath,
    this.fileName,
    this.fileContent,
    this.filePath,
    this.fileType,
    this.fileSize,
    this.cmdOutput,
    this.isCommand = false,
    this.tokensPerSec,
    this.thoughtDurationSeconds,
    this.imageGenDurationMs,
    this.responseDurationMs,
    this.usedModel,
    this.pdfSource,
    this.webSources,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  Map<String, dynamic> toMap() => {
        'id': id,
        'chatId': chatId,
        'role': role,
        'content': content,
        'imageBase64': imageBase64,
        'imagePath': imagePath,
        'fileName': fileName,
        'fileContent': fileContent,
        'filePath': filePath,
        'fileType': fileType,
        'fileSize': fileSize,
        'cmdOutput': cmdOutput,
        'isCommand': isCommand,
        'tokensPerSec': tokensPerSec,
        'thoughtDurationSeconds': thoughtDurationSeconds,
        'imageGenDurationMs': imageGenDurationMs,
        'responseDurationMs': responseDurationMs,
        'usedModel': usedModel,
        'pdfSource': pdfSource,
        'videoBase64': videoBase64,
        'webSources': webSources?.map((s) => s.toMap()).toList(),
        'timestamp': timestamp.toIso8601String(),
      };

  factory ChatMessage.fromMap(Map<dynamic, dynamic> map) => ChatMessage(
        id: map['id'] ?? '',
        chatId: map['chatId'] ?? '',
        role: map['role'] ?? 'user',
        content: map['content'] ?? '',
        imageBase64: map['imageBase64'],
        imagePath: map['imagePath'],
        fileName: map['fileName'],
        fileContent: map['fileContent'],
        filePath: map['filePath'],
        fileType: map['fileType'],
        fileSize:
            map['fileSize'] != null ? (map['fileSize'] as num).toInt() : null,
        cmdOutput: map['cmdOutput'],
        isCommand: map['isCommand'] ?? false,
        tokensPerSec: map['tokensPerSec'] != null
            ? (map['tokensPerSec'] as num).toDouble()
            : null,
        thoughtDurationSeconds: map['thoughtDurationSeconds'] != null
            ? (map['thoughtDurationSeconds'] as num).toInt()
            : null,
        imageGenDurationMs: map['imageGenDurationMs'] != null
            ? (map['imageGenDurationMs'] as num).toInt()
            : null,
        responseDurationMs: map['responseDurationMs'] != null
            ? (map['responseDurationMs'] as num).toInt()
            : null,
        usedModel: (map['usedModel']?.toString().trim().isEmpty ?? true)
            ? null
            : map['usedModel'].toString(),
        pdfSource: map['pdfSource']?.toString(),
        videoBase64: map['videoBase64']?.toString(),
        webSources: (map['webSources'] as List?) == null
            ? null
            : (map['webSources'] as List)
                .whereType<Map>()
                .map((m) => WebCitation.fromMap(m))
                .toList(growable: false),
        timestamp: DateTime.tryParse(map['timestamp'] ?? '') ?? DateTime.now(),
      );
}
