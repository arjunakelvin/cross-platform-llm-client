/// Deteksi permintaan dokumen PDF dari pesan user, plus instruksi sistem
/// supaya model menulis isi dokumen (bukan menolak karena "tidak bisa
/// membuat file"). Aplikasi yang mengubah jawaban menjadi berkas PDF asli.
class PdfIntent {
  const PdfIntent._();

  /// Apakah pesan user meminta dibuatkan dokumen PDF.
  ///
  /// Sengaja konservatif: harus menyebut "pdf", atau menyebut "file" +
  /// kata dokumen + kata aksi. Rangkuman biasa tanpa kata "file/pdf" tidak
  /// otomatis dijadikan PDF.
  static bool detect(String text) {
    final value = text.toLowerCase();
    if (value.trim().isEmpty) return false;
    final action = RegExp(r'\b(buat|buatkan|bikin|kirim|kirimkan|generate|'
        r'create|unduh|download|simpan|export|ekspor|jadikan|ubah|convert|'
        r'tolong|minta|susun|tulis)\b');
    if (RegExp(r'\bpdf\b').hasMatch(value)) {
      // "apa itu PDF?" bukan permintaan membuat dokumen.
      return action.hasMatch(value) ||
          value.contains('file pdf') ||
          value.contains('dokumen pdf');
    }
    if (RegExp(r'\b(file|berkas|document|dokumen)\b').hasMatch(value) &&
        RegExp(r'\b(rangkum|rangkuman|ringkas|ringkasan|resume|summary|'
                r'laporan|report|makalah|proposal|surat|artikel|catatan|'
                r'dokumen|document|modul|e-?book)\b')
            .hasMatch(value)) {
      return true;
    }
    return false;
  }

  /// Instruksi sistem tambahan saat user meminta PDF.
  static const String systemInstruction =
      'PERMINTAAN DOKUMEN: User meminta sebuah dokumen PDF. Tulis SELURUH ISI '
      'dokumen langsung di balasanmu dalam format Markdown yang rapi (judul, '
      'ringkasan/rangkuman, poin-poin, tabel bila perlu). JANGAN membuat '
      'tautan unduhan palsu, JANGAN mengatakan bahwa kamu tidak bisa membuat '
      'atau mengirim file, dan JANGAN meminta user mengunduh sendiri. '
      'Aplikasi akan otomatis mengubah balasanmu menjadi berkas PDF asli dan '
      'menyediakan tombol unduh. Mulai langsung dengan judul dokumen, tanpa '
      'pembuka Basa-basi. Jika user meminta ringkasan percakapan, rangkum '
      'percakapan di atas secara lengkap dan terstruktur.';

  /// Balasan model yang menolak membuat file (bukan isi dokumen).
  static bool looksLikeRefusal(String answer) {
    final value = answer.toLowerCase().trim();
    if (value.isEmpty) return false;
    // Jawaban panjang biasanya sudah berisi dokumen; jangan dianggap tolakan.
    if (value.length > 1100) return false;
    const patterns = <String>[
      'tidak bisa membuat file',
      'tidak dapat membuat file',
      'tidak bisa membuat berkas',
      'tidak dapat membuat berkas',
      'tidak bisa membuat pdf',
      'tidak dapat membuat pdf',
      'tidak bisa mengirim file',
      'tidak dapat mengirim file',
      'tidak bisa mengirim berkas',
      'tidak punya akses untuk membuat file',
      'cannot create file',
      "can't create file",
      'cannot create a file',
      'unable to create file',
      'cannot generate pdf',
      "can't generate pdf",
      'unable to generate pdf',
      'cannot send files',
      "can't send files",
      'as an ai language model',
      'sebagai model bahasa ai',
      'sebagai ai, saya tidak',
      'maaf, saya tidak bisa membuat',
      'maaf saya tidak bisa membuat',
    ];
    return patterns.any(value.contains);
  }
}
