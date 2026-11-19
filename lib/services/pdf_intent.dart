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
      'PERMINTAAN DOKUMEN: User meminta sebuah dokumen PDF profesional. '
      'Tulis SELURUH ISI dokumen langsung di balasanmu dalam format Markdown '
      'yang rapi, siap dijadikan PDF. Aturan dokumen:\n'
      '- Mulai dengan SATU judul H1 (#) — judul dokumen, singkat dan spesifik.\n'
      '- Setelah judul, tulis **Ringkasan** 2-4 kalimat yang padat.\n'
      '- Gunakan heading H2 (##) berurutan logis: Konteks, Isi utama, Data, '
      'Rekomendasi/Kesimpulan (sesuaikan dengan jenis dokumen).\n'
      '- Untuk angka kunci / statistik, tulis SATU baris per angka dengan '
      'format persis: `STAT: Label | Nilai` (contoh: `STAT: Pendapatan | '
      'Rp 2,4 miliar`). Tulis semua baris STAT berturut-turut berdekatan, '
      'maksimal 4 per kelompok — aplikasi mengubahnya menjadi kartu '
      'statistik profesional.\n'
      '- WAJIB gunakan TABEL Markdown (| kolom | kolom |) untuk data '
      'perbandingan, daftar angka, atau ringkasan poin — jangan hanya '
      'menulis teks. Kolom pertama = label/nama.\n'
      '- Gunakan blockquote (> ...) hanya untuk catatan penting, peringatan, '
      'atau catatan kaki yang menonjol.\n'
      '- Gunakan bullet (- ) untuk poin-poin; penomoran (1. 2.) hanya untuk '
      'langkah yang berurutan.\n'
      '- Isi dokumen harus lengkap, konkret, dan profesional: angka nyata '
      'bila tersedia, analisis singkat per bagian, dan rekomendasi/'
      'kesimpulan yang jelas di akhir. Tanpa kalimat kosong, basa-basi, '
      'atau placeholder (seperti "...", "xx", "lorem ipsum").\n'
      '- JANGAN menulis tautan unduhan palsu, JANGAN mengatakan bahwa kamu '
      'tidak bisa membuat atau mengirim file, dan JANGAN meminta user '
      'mengunduh sendiri. Aplikasi otomatis mengubah balasanmu menjadi '
      'berkas PDF asli dengan tombol unduh.\n'
      '- Bahasa Indonesia formal dan profesional. Mulai langsung dengan '
      'judul dokumen, tanpa pembuka. Panjang dokumen disesuaikan dengan '
      'kebutuhan — jangan terlalu pendek untuk laporan yang diminta '
      'lengkap.\n'
      '- Jika user meminta ringkasan percakapan, rangkum percakapan di atas '
      'secara lengkap dan terstruktur dengan judul, ringkasan, poin-poin, '
      'dan (bila ada) tabel keputusan.';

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
