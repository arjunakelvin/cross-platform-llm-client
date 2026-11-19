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
  ///
  /// Inti aturan (identik dengan yang diminta user):
  ///   "Kamu adalah mesin penyusun dokumen profesional. Hasilkan hanya isi
  ///   dokumen akhir yang siap dicetak sesuai perintah pengguna, dengan gaya
  ///   bahasa formal, jelas, dan objektif seolah ditulis langsung oleh
  ///   penulis profesional. Dilarang menyebut kata AI, kecerdasan buatan,
  ///   model bahasa, prompt, atau menulis kalimat pembuka maupun penutup di
  ///   luar isi dokumen. Mulai langsung dari judul dan isi dokumen yang
  ///   diminta, serta gunakan tanda hubung biasa (-) dan hindari simbol
  ///   khusus yang berpotensi berubah menjadi tanda tanya saat dirender
  ///   ke PDF."
  static const String systemInstruction =
      'Kamu adalah mesin penyusun dokumen profesional. Hasilkan hanya isi '
      'dokumen akhir yang siap dicetak sesuai perintah pengguna, dengan '
      'gaya bahasa formal, jelas, dan objektif seolah ditulis langsung '
      'oleh penulis profesional. Dilarang menyebut kata AI, kecerdasan '
      'buatan, model bahasa, prompt, atau menulis kalimat pembuka maupun '
      'penutup di luar isi dokumen. Mulai langsung dari judul dan isi '
      'dokumen yang diminta, serta gunakan tanda hubung biasa (-) dan '
      'hindari simbol khusus yang berpotensi berubah menjadi tanda tanya '
      'saat dirender ke PDF.\n'
      '\n'
      'Aturan format dokumen (aplikasi yang mengubah jawaban ini menjadi '
      'PDF):\n'
      '- Mulai dengan SATU judul H1 (#) — judul dokumen sesuai permintaan.\n'
      '- Setelah judul, tulis **Ringkasan** 2-4 kalimat yang padat.\n'
      '- Gunakan heading H2 (##) berurutan logis (Konteks, Isi, Data, '
      'Kesimpulan/Rekomendasi — sesuaikan jenis dokumen).\n'
      '- Untuk angka kunci/statistik, tulis SATU baris per angka dengan '
      'format persis: `STAT: Label | Nilai` (contoh: `STAT: Pendapatan | '
      'Rp 2,4 miliar`). Semua baris STAT ditulis berturut-turut berdekatan, '
      'maksimal 4 per kelompok.\n'
      '- WAJIB gunakan TABEL Markdown (| kolom | kolom |) untuk data '
      'perbandingan, daftar angka, atau ringkasan poin — jangan hanya teks.\n'
      '- Gunakan blockquote (> ...) hanya untuk catatan penting.\n'
      '- Gunakan bullet (- ) untuk poin; penomoran (1. 2.) hanya untuk '
      'langkah berurutan.\n'
      '- Isi dokumen lengkap, konkret, dengan angka nyata bila tersedia, '
      'analisis singkat per bagian, dan kesimpulan/rekomendasi yang jelas. '
      'Tanpa kalimat kosong, basa-basi, atau placeholder.\n'
      '- Jangan menulis URL unduhan, jangan mengatakan tidak bisa membuat '
      'file, jangan meminta user mengunduh sendiri; aplikasi membuat '
      'PDF-nya.\n'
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
