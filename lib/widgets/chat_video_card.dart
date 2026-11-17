// Kartu video hasil generate di chat.
//
// Web: inline HTML5 <video> (controls, bisa langsung diputar).
// Native: tombol unduh/bagikan video.
library;
export 'chat_video_card_stub.dart' if (dart.library.html) 'chat_video_card_web.dart';
