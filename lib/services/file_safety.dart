// Validasi isi berkas gambar/video sebelum dikirim/diunggah.
//
// Tidak percaya klaim MIME / ekstensi dari user — dicek ke magic bytes,
// bukan nama file. Dipakai untuk attachment chat dan bukti pembayaran.

import 'dart:typed_data';

/// Mengembalikan true kalau [bytes] menyerupai gambar/video yang valid dan
/// tidak mengandung skrip / marker PHP polyglot.
///
/// `video = true` → cek WebM/MP4. `video = false` → cek JPEG/PNG/WebP.
bool isSafeMediaBytes(Uint8List bytes, {required bool video}) {
  if (bytes.length < 16) return false;
  final isJpeg =
      bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
  final isPng = bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E &&
      bytes[3] == 0x47 && bytes[4] == 0x0D && bytes[5] == 0x0A &&
      bytes[6] == 0x1A && bytes[7] == 0x0A;
  final isWebp = bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 &&
      bytes[3] == 0x46 && bytes.length >= 16 && bytes[8] == 0x57 &&
      bytes[9] == 0x45 && bytes[10] == 0x42 && bytes[11] == 0x50;
  final isWebm = bytes[0] == 0x1A && bytes[1] == 0x45 && bytes[2] == 0xDF &&
      bytes[3] == 0xA3;
  final isMp4 = bytes.length >= 12 && bytes[4] == 0x66 && bytes[5] == 0x74 &&
      bytes[6] == 0x79 && bytes[7] == 0x70;

  final okType =
      video ? (isWebm || isMp4) : (isJpeg || isPng || isWebp);
  if (!okType) return false;

  // Tolak PHP/skrip tersemat (polyglot): periksa kepala dan ekor file.
  final head = String.fromCharCodes(
          bytes.take(8192).where((b) => b >= 0x20 && b <= 0x7E))
      .toLowerCase();
  final tail = bytes.length > 4096
      ? String.fromCharCodes(
              bytes.sublist(bytes.length - 4096).where((b) => b >= 0x20 && b <= 0x7E))
          .toLowerCase()
      : head;
  const markers = [
    '<?php',
    '<?=',
    '<script',
    '</script',
    '<iframe',
    '<svg',
    '<html',
    'javascript:',
    'http-equiv',
    'onerror=',
    'onload=',
  ];
  for (final marker in markers) {
    if (head.contains(marker) || tail.contains(marker)) return false;
  }
  return true;
}
