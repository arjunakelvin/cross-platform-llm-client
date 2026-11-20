/// Terjemahan UI PiercingBlow AI (id / en).
///
/// GetX `.tr` dipakai di titik-titik yang sebelumnya masih hardcoded Inggris
/// (halaman Chat, drawer, empty state, navigasi, Settings). Bahasa default
/// adalah Bahasa Indonesia agar seluruh aplikasi konsisten.
library;

import 'dart:ui' show Locale;

import 'package:get/get.dart';

/// Selalu sertakan country code: GetX `.tr` melakukan interpolasi
/// `locale.countryCode`; pada web, `null` menyebabkan `null.toString()` error.
Locale appLocaleFromCode(String code) => code == 'en'
    ? const Locale('en', 'US')
    : const Locale('id', 'ID');

class AppTranslations extends Translations {
  @override
  Map<String, Map<String, String>> get keys => <String, Map<String, String>>{
        'id': _id,
        'en': _en,
      };

  static const Map<String, String> _id = <String, String>{
    // Navigasi & umum
    'nav.chats': 'Chat',
    'nav.code': 'Code',
    'nav.models': 'Model',
    'nav.newChat': 'Chat baru',
    'nav.subscribe': 'Berlangganan',
    'nav.settings': 'Pengaturan',
    'common.search': 'Cari',
    'common.cancel': 'Batal',
    'common.delete': 'Hapus',
    'common.continue': 'Lanjutkan',
    'common.dismiss': 'Tutup',
    'common.saveAll': 'Simpan semua',
    'common.clear': 'Bersihkan',
    'common.change': 'Ubah',
    'common.switch': 'Ganti',
    'common.ready': 'Siap',
    'common.online': 'Online',
    'common.busy': 'Sibuk',
    'common.maintenance': 'Maintenance',
    'common.today': 'Hari ini',
    'common.yesterday': 'Kemarin',
    'common.previous7': '7 hari sebelumnya',
    'common.previous30': '30 hari sebelumnya',
    'common.older': 'Lebih lama',

    // Empty state / greeting
    'greeting.late': 'Masih melek?',
    'greeting.morning': 'Selamat pagi,',
    'greeting.afternoon': 'Selamat siang,',
    'greeting.evening': 'Selamat malam,',
    'greeting.prompt': 'ada yang bisa dibantu?',
    'empty.noConversations': 'Belum ada percakapan',
    'empty.noConversationsHint': 'Chat kamu akan muncul di sini.',
    'empty.noMatches': 'Tidak ada hasil',
    'empty.noMatchesHint': 'Coba kata kunci lain.',
    'empty.longPressDelete': 'Tekan lama chat untuk menghapus',
    'empty.deleteConfirm':
        'Percakapan ini akan dihapus secara permanen.',
    'getting.started': 'Mulai dari sini',
    'getting.pickModel': 'Pilih model',
    'getting.download': 'Unduh sekali',
    'getting.chatOffline': 'Chat offline',
    'getting.how': 'Cara kerja',

    // Model / status
    'status.noModel': 'Model belum dipilih',
    'status.loadingModel': 'Memuat model…',
    'status.noModelLoaded': 'Model belum dimuat',
    'status.loadModel': 'Muat model untuk mulai chat',
    'status.load': 'Muat',
    'status.noModelDevice': 'Tidak ada model di perangkat ini',
    'status.downloadHint': 'Unduh satu model untuk chat offline',
    'label.model': 'Model',
    'label.context': 'Konteks',
    'label.tokens': 'token',
    'status.contextFull':
        'Hampir penuh. Mulai chat baru untuk hasil terbaik.',
    'action.switchModel': 'Ganti model',
    'action.unload': 'Lepaskan',
    'status.localAi': 'AI lokal',
    'status.cloud': 'Cloud',

    // Chat
    'chat.askAnything': 'Tanya apa saja',
    'chat.readingImage': 'Membaca gambar…',
    'chat.listeningAudio': 'Mendengarkan audio…',
    'chat.searchingWeb': 'Mencari di web…',
    'chat.listeningMic': 'Mendengarkan… ketuk mikrofon untuk berhenti',
    'chat.camera': 'Kamera',
    'chat.photos': 'Foto',
    'chat.files': 'Berkas',
    'chat.needsVision': 'Butuh model vision',
    'chat.testMode': 'Mode uji',
    'chat.batchLimit': 'Batas batch',
    'chat.batchGeneration': 'Generasi batch',
    'chat.secondsLeft': '~{n} dtk tersisa',
    'chat.elapsed': 'Berlalu: {t}',
    'chat.vaeDecode': 'Dekode VAE berlangsung…',
    'chat.stepOf': 'Langkah {step} dari {total}',

    // Settings
    'settings.general': 'Umum',
    'settings.language': 'Bahasa',
    'settings.appearance': 'Tampilan',
    'settings.haptics': 'Umpan balik getar',
    'settings.chat': 'Chat',
    'settings.servers': 'Server AI',
    'settings.about': 'Tentang',
    'settings.social': 'Media sosial',
    'settings.light': 'Terang',
    'settings.dark': 'Gelap',
    'settings.system': 'Sistem',
    'settings.indonesian': 'Indonesia',
    'settings.english': 'English',
  };

  static const Map<String, String> _en = <String, String>{
    'nav.chats': 'Chats',
    'nav.code': 'Code',
    'nav.models': 'Models',
    'nav.newChat': 'New chat',
    'nav.subscribe': 'Subscribe',
    'nav.settings': 'Settings',
    'common.search': 'Search',
    'common.cancel': 'Cancel',
    'common.delete': 'Delete',
    'common.continue': 'Continue',
    'common.dismiss': 'Dismiss',
    'common.saveAll': 'Save All',
    'common.clear': 'Clear',
    'common.change': 'Change',
    'common.switch': 'Switch',
    'common.ready': 'Ready',
    'common.online': 'Online',
    'common.busy': 'Busy',
    'common.maintenance': 'Maintenance',
    'common.today': 'Today',
    'common.yesterday': 'Yesterday',
    'common.previous7': 'Previous 7 days',
    'common.previous30': 'Previous 30 days',
    'common.older': 'Older',

    'greeting.late': 'Up late?',
    'greeting.morning': 'Good morning,',
    'greeting.afternoon': 'Good afternoon,',
    'greeting.evening': 'Good evening,',
    'greeting.prompt': "what's on your mind?",
    'empty.noConversations': 'No conversations yet',
    'empty.noConversationsHint': 'Your chats will show up here.',
    'empty.noMatches': 'No matches',
    'empty.noMatchesHint': 'Try a different word.',
    'empty.longPressDelete': 'Long-press a chat to delete it',
    'empty.deleteConfirm': 'This conversation will be permanently deleted.',
    'getting.started': 'Getting started',
    'getting.pickModel': 'Pick a model',
    'getting.download': 'Download it once',
    'getting.chatOffline': 'Chat offline',
    'getting.how': 'How it works',

    'status.noModel': 'No model selected',
    'status.loadingModel': 'Loading model…',
    'status.noModelLoaded': 'No model loaded',
    'status.loadModel': 'Load a model to continue this chat',
    'status.load': 'Load',
    'status.noModelDevice': 'No model on this device',
    'status.downloadHint': 'Download one to chat offline',
    'label.model': 'Model',
    'label.context': 'Context',
    'label.tokens': 'tokens',
    'status.contextFull': 'Almost full. Start a new chat for best results.',
    'action.switchModel': 'Switch model',
    'action.unload': 'Unload',
    'status.localAi': 'Local AI',
    'status.cloud': 'Cloud',

    'chat.askAnything': 'Ask anything',
    'chat.readingImage': 'Reading image…',
    'chat.listeningAudio': 'Listening to audio…',
    'chat.searchingWeb': 'Searching the web…',
    'chat.listeningMic': 'Listening… tap mic to stop',
    'chat.camera': 'Camera',
    'chat.photos': 'Photos',
    'chat.files': 'Files',
    'chat.needsVision': 'Needs a vision model',
    'chat.testMode': 'Test mode',
    'chat.batchLimit': 'Batch limit',
    'chat.batchGeneration': 'Batch generation',
    'chat.secondsLeft': '~{n}s remaining',
    'chat.elapsed': 'Elapsed: {t}',
    'chat.vaeDecode': 'VAE decode in progress…',
    'chat.stepOf': 'Step {step} of {total}',

    'settings.general': 'General',
    'settings.language': 'Language',
    'settings.appearance': 'Appearance',
    'settings.haptics': 'Haptic feedback',
    'settings.chat': 'Chat',
    'settings.servers': 'AI servers',
    'settings.about': 'About',
    'settings.social': 'Social media',
    'settings.light': 'Light',
    'settings.dark': 'Dark',
    'settings.system': 'System',
    'settings.indonesian': 'Indonesia',
    'settings.english': 'English',
  };
}
