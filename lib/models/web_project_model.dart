/// Proyek web kecil yang diedit di tab Editor (HTML/CSS/JS).
///
/// Satu proyek = satu dokumen halaman. Kode disimpan per bahasa supaya blok
/// dari AI bisa digabung sebagian: blok `css` baru tidak menghapus `html`
/// atau `js` yang sudah ada.
class WebProjectModel {
  const WebProjectModel({
    required this.id,
    this.title = 'Untitled project',
    this.html = '',
    this.css = '',
    this.js = '',
    required this.updatedAt,
    this.isEditorTabOpen = false,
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

  bool get hasCode =>
      html.trim().isNotEmpty || css.trim().isNotEmpty || js.trim().isNotEmpty;

  /// Jumlah karakter per bahasa (dipakai badge di kartu AI).
  int get totalLength => html.length + css.length + js.length;

  WebProjectModel copyWith({
    String? id,
    String? title,
    String? html,
    String? css,
    String? js,
    DateTime? updatedAt,
    bool? isEditorTabOpen,
  }) {
    return WebProjectModel(
      id: id ?? this.id,
      title: title ?? this.title,
      html: html ?? this.html,
      css: css ?? this.css,
      js: js ?? this.js,
      updatedAt: updatedAt ?? this.updatedAt,
      isEditorTabOpen: isEditorTabOpen ?? this.isEditorTabOpen,
    );
  }

  /// Gabung sebagian. Bahasa yang tidak dikirim (null) atau kosong tidak
  /// menyentuh isi lama. Ini yang membuat permintaan seperti "ganti CSS-nya
  /// saja" tidak menghapus HTML/JS yang sudah dibuat.
  WebProjectModel mergePartial({
    String? html,
    String? css,
    String? js,
    String? title,
    bool? isEditorTabOpen,
  }) {
    final nextHtml =
        (html != null && html.trim().isNotEmpty) ? html : this.html;
    final nextCss = (css != null && css.trim().isNotEmpty) ? css : this.css;
    final nextJs = (js != null && js.trim().isNotEmpty) ? js : this.js;
    return copyWith(
      title: (title != null && title.trim().isNotEmpty) ? title.trim() : null,
      html: nextHtml,
      css: nextCss,
      js: nextJs,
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
    };
  }

  static WebProjectModel? fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return null;
    final id = (map['id'] ?? '').toString();
    if (id.isEmpty) return null;
    return WebProjectModel(
      id: id,
      title: (map['title'] ?? 'Untitled project').toString(),
      html: (map['html'] ?? '').toString(),
      css: (map['css'] ?? '').toString(),
      js: (map['js'] ?? '').toString(),
      updatedAt: DateTime.tryParse((map['updatedAt'] ?? '').toString()) ??
          DateTime.now(),
      isEditorTabOpen: map['isEditorTabOpen'] == true,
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
