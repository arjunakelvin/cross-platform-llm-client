import '../utils/ai_code_parser.dart';

/// Proyek web kecil yang diedit di tab Editor.
///
/// Satu proyek = satu grup file. File bawaan tetap `index.html`, `styles.css`,
/// dan `app.js` (supaya preview live bekerja tanpa konfigurasi). Pengguna bisa
/// menambah file baru, mengganti namanya, dan menghapus file yang bukan file
/// bawaan.
class WebProjectModel {
  const WebProjectModel({
    required this.id,
    this.title = 'Untitled project',
    this.html = '',
    this.css = '',
    this.js = '',
    required this.updatedAt,
    this.isEditorTabOpen = false,
    this.files = const <WebProjectFile>[],
  });

  factory WebProjectModel.empty({String id = 'web-project'}) {
    return WebProjectModel(id: id, updatedAt: DateTime.now());
  }

  final String id;
  final String title;
  final String html;
  final String css;
  final String js;
  final DateTime updatedAt;

  /// Apakah tab Editor sedang dibuka untuk proyek ini. Tab di navigasi hanya
  /// tampil selama nilainya `true`.
  final bool isEditorTabOpen;

  /// File tambahan yang bukan file bawaan (html/css/js tetap terpisah).
  final List<WebProjectFile> files;

  bool get hasCode =>
      html.trim().isNotEmpty ||
      css.trim().isNotEmpty ||
      js.trim().isNotEmpty ||
      files.any((f) => f.code.trim().isNotEmpty);

  /// Jumlah karakter seluruh isi (file bawaan + file tambahan).
  int get totalLength {
    int total = html.length + css.length + js.length;
    for (final f in files) {
      total += f.code.length;
    }
    return total;
  }

  /// Nama file yang dipakai di prompt model (urutan: html, css, js, file
  /// tambahan). Dipakai model untuk menyebut file mana yang sedang diedit.
  List<String> get fileNames {
    final names = <String>[
      'index.html' /* html */,
      'styles.css' /* css */,
      'app.js' /* js */,
    ];
    for (final f in files) {
      names.add(f.name);
    }
    return names;
  }

  WebProjectModel copyWith({
    String? id,
    String? title,
    String? html,
    String? css,
    String? js,
    DateTime? updatedAt,
    bool? isEditorTabOpen,
    List<WebProjectFile>? files,
  }) {
    return WebProjectModel(
      id: id ?? this.id,
      title: title ?? this.title,
      html: html ?? this.html,
      css: css ?? this.css,
      js: js ?? this.js,
      updatedAt: updatedAt ?? this.updatedAt,
      isEditorTabOpen: isEditorTabOpen ?? this.isEditorTabOpen,
      files: files ?? this.files,
    );
  }

  /// Gabung sebagian dan inkremental. Bahasa yang tidak dikirim (null) atau
  /// kosong tidak menyentuh isi lama. Untuk bahasa yang dikirim, hanya baris
  /// yang benar-benar berubah/ditambah yang dipakai — baris awal/akhir yang
  /// sama dipertahankan, sehingga kode yang tidak diminta edit tidak hilang
  /// walau model mengirim potongan, bukan file lengkap.
  WebProjectModel mergePartial({
    String? html,
    String? css,
    String? js,
    String? title,
    bool? isEditorTabOpen,
  }) {
    String next(String oldCode, String? incoming) =>
        (incoming != null && incoming.trim().isNotEmpty)
            ? AiCodeParser.mergeFragments(oldCode, incoming)
            : oldCode;

    return copyWith(
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : null,
      html: next(this.html, html),
      css: next(this.css, css),
      js: next(this.js, js),
      updatedAt: DateTime.now(),
      isEditorTabOpen: isEditorTabOpen,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'html': html,
      'css': css,
      'js': js,
      'updatedAt': updatedAt.toIso8601String(),
      'isEditorTabOpen': isEditorTabOpen,
      'files': files.map((f) => f.toMap()).toList(),
    };
  }

  static WebProjectModel? fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return null;
    final id = (map['id'] ?? '').toString();
    if (id.isEmpty) return null;
    final rawFiles = map['files'];
    final files = <WebProjectFile>[];
    if (rawFiles is List) {
      for (final raw in rawFiles) {
        if (raw is Map) {
          final f = WebProjectFile.fromMap(raw);
          if (f != null) files.add(f);
        }
      }
    }
    return WebProjectModel(
      id: id,
      title: (map['title'] ?? 'Untitled project').toString(),
      html: (map['html'] ?? '').toString(),
      css: (map['css'] ?? '').toString(),
      js: (map['js'] ?? '').toString(),
      updatedAt: DateTime.tryParse((map['updatedAt'] ?? '').toString()) ??
          DateTime.now(),
      isEditorTabOpen: map['isEditorTabOpen'] == true,
      files: files,
    );
  }
}

/// Satu file tambahan di proyek web (selain file bawaan html/css/js).
class WebProjectFile {
  const WebProjectFile({required this.name, required this.code});

  final String name;
  final String code;

  Map<String, dynamic> toMap() => {
        'name': name,
        'code': code,
      };

  static WebProjectFile? fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return null;
    final name = (map['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;
    return WebProjectFile(
      name: name,
      code: (map['code'] ?? '').toString(),
    );
  }
}

/// Satu entri console dari live preview.
class PreviewConsoleEntry {
  const PreviewConsoleEntry({
    required this.level,
    required this.text,
    required this.at,
  });

  final String level;
  final String text;
  final DateTime at;

  bool get isError => level == 'error';
  bool get isWarning => level == 'warn';
}
