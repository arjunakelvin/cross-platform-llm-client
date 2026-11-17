// Deteksi intent "minta dibuatkan gambar/video" dari teks user.
//
// Dipakai agar model hanya menghasilkan media saat memang diminta, bukan
// seketika untuk setiap pesan (mis. "say hello"). Penalaran dilakukan per
// kata (bukan substring) supaya "menjelaskan cara membuat gambar" tidak
// dikira permintaan generate.
library;

/// Kata kunci (Indonesia & Inggris) yang menandakan user MEMINTA model
/// membuat gambar/ilustrasi/logo/poster.
const _imagePhrases = <String>[
  'buat gambar',
  'buatkan gambar',
  'bikin gambar',
  'buat ilustrasi',
  'buatkan ilustrasi',
  'bikin ilustrasi',
  'buat logo',
  'buatkan logo',
  'bikin logo',
  'buat poster',
  'bikin poster',
  'buat wallpaper',
  'bikin wallpaper',
  'edit gambar',
  'edit foto',
  'ubah gambar',
  'ubah foto',
  'generate gambar',
  'generate image',
  'generate ilustrasi',
  'create image',
  'generate a image',
  'generate an image',
  'text to image',
  'text-to-image',
  'prompt gambar',
  'lukiskan',
  'gambarin',
  'lukis',
  'draw a',
  'draw me',
  'paint a',
  'sketch a',
];

/// Kata kunci yang menandakan user MEMINTA model membuat video/animasi.
const _videoPhrases = <String>[
  'buat video',
  'buatkan video',
  'bikin video',
  'buat animasi',
  'buatkan animasi',
  'bikin animasi',
  'generate animasi',
  'generate video',
  'create video',
  'generate a video',
  'create a video',
  'text to video',
  'text-to-video',
  'text to animation',
  'buat klip',
  'bikin klip',
  'buat film',
  'bikin film',
  'animasikan',
  'video ai',
];

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9- ]+'), ' ').trim();

bool _hasPhrase(List<String> tokens, List<String> phrases) {
  for (final phrase in phrases) {
    final parts = _normalize(phrase).split(' ');
    for (var i = 0; i + parts.length <= tokens.length; i++) {
      var ok = true;
      for (var j = 0; j < parts.length; j++) {
        if (tokens[i + j] != parts[j]) {
          ok = false;
          break;
        }
      }
      if (ok) return true;
    }
  }
  return false;
}

/// Apakah [text] menyatakan permintaan membuat gambar/ilustrasi?
bool wantsImage(String text) {
  final tokens = _normalize(text).split(' ').where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty) return false;
  return _hasPhrase(tokens, _imagePhrases);
}

/// Apakah [text] menyatakan permintaan membuat video/animasi?
bool wantsVideo(String text) {
  final tokens = _normalize(text).split(' ').where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty) return false;
  return _hasPhrase(tokens, _videoPhrases);
}
