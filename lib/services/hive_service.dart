import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../core/constants.dart';

class HiveService extends GetxService {
  late Box _sessionsBox;
  late Box _messagesBox;
  late Box _tasksBox;
  late Box _settingsBox;

  Box get sessionsBox => _sessionsBox;
  Box get messagesBox => _messagesBox;
  Box get tasksBox => _tasksBox;
  Box get settingsBox => _settingsBox;

  Future<HiveService> init() async {
    _sessionsBox = await Hive.openBox(AppConstants.chatSessionsBox);
    _messagesBox = await Hive.openBox(AppConstants.chatMessagesBox);
    _tasksBox = await Hive.openBox(AppConstants.tasksBox);
    _settingsBox = await Hive.openBox(AppConstants.settingsBox);
    // Preserve current local-server settings and purge obsolete provider data.
    // Any new server_* setting must be added here or it is wiped on launch.
    const currentServerKeys = {
      AppConstants.keyServerApiKey,
      AppConstants.keyServerUseApiKey,
      AppConstants.keyServerAllowNetwork,
    };
    final obsoleteServerKeys = _settingsBox.keys.where((key) =>
        key is String &&
        key.startsWith('server_') &&
        !currentServerKeys.contains(key));
    await _settingsBox.deleteAll(obsoleteServerKeys);
    // Auto-hapus media chat lama (3 hari) setiap kali app dibuka.
    try {
      await purgeExpiredMedia(maxAgeDays: 3);
    } catch (_) {
      // Jangan ganggu startup kalau purge error.
    }
    return this;
  }

  // ─── Settings helpers ───────────────────────────

  T? getSetting<T>(String key, {T? defaultValue}) {
    return _settingsBox.get(key, defaultValue: defaultValue) as T?;
  }

  Future<void> setSetting(String key, dynamic value) async {
    await _settingsBox.put(key, value);
  }

  // ─── Chat Sessions ─────────────────────────────

  List<Map<dynamic, dynamic>> getAllSessions() {
    return _sessionsBox.values
        .map((v) => Map<dynamic, dynamic>.from(v))
        .toList();
  }

  Future<void> saveSession(String id, Map<String, dynamic> data) async {
    await _sessionsBox.put(id, data);
  }

  /// Purge media (foto/video) di history chat yang lebih lama dari [maxAgeDays].
  /// Pesan tetap ada; teks-nya diberi catatan bahwa media sudah dihapus.
  /// Mengembalikan jumlah pesan yang di-update.
  Future<int> purgeExpiredMedia({int maxAgeDays = 3}) async {
    const mediaKeys = [
      'imageBase64',
      'videoPath',
      'videoBase64',
      'imagePath',
      'videoUrl'
    ];
    final cutoff = DateTime.now().subtract(Duration(days: maxAgeDays));
    var purged = 0;
    for (final key in _messagesBox.keys.toList()) {
      final raw = _messagesBox.get(key);
      if (raw is! Map) continue;
      final msg = Map<String, dynamic>.from(raw);
      final hasMedia =
          mediaKeys.any((k) => (msg[k] ?? '').toString().isNotEmpty);
      if (!hasMedia) continue;
      final ts = DateTime.tryParse((msg['timestamp'] ?? '').toString());
      if (ts != null && ts.isAfter(cutoff)) continue;
      // Bersihkan payload media.
      for (final k in mediaKeys) {
        msg.remove(k);
      }
      final note = 'Media ini sudah dihapus karena kadaluarsa.';
      final content = (msg['content'] ?? '').toString().trimRight();
      msg['content'] = content.isEmpty ? note : '$content\n\n$note';
      msg['mediaPurgedAt'] = DateTime.now().millisecondsSinceEpoch;
      try {
        await _messagesBox.put(key, msg);
        purged++;
      } catch (_) {
        // Tidak boleh menggagalkan start aplikasi.
      }
    }
    return purged;
  }

  Future<void> deleteSession(String id) async {
    await _sessionsBox.delete(id);
    // Delete all messages for this session
    final keysToDelete = <dynamic>[];
    for (var key in _messagesBox.keys) {
      final msg = _messagesBox.get(key);
      if (msg is Map && msg['chatId'] == id) {
        keysToDelete.add(key);
      }
    }
    await _messagesBox.deleteAll(keysToDelete);
  }

  // ─── Chat Messages ─────────────────────────────

  List<Map<dynamic, dynamic>> getMessagesForChat(String chatId) {
    return _messagesBox.values
        .where((v) => v is Map && v['chatId'] == chatId)
        .map((v) => Map<dynamic, dynamic>.from(v))
        .toList();
  }

  Future<void> saveMessage(String id, Map<String, dynamic> data) async {
    await _messagesBox.put(id, data);
  }

  /// Hapus semua pesan milik satu chat (dipakai saat context compaction).
  Future<void> deleteMessagesForChat(String chatId) async {
    final keys = _messagesBox.keys.where((key) {
      final value = _messagesBox.get(key);
      return value is Map && value['chatId'] == chatId;
    }).toList();
    if (keys.isNotEmpty) await _messagesBox.deleteAll(keys);
  }

  // ─── Tasks ─────────────────────────────────────

  List<Map<dynamic, dynamic>> getAllTasks() {
    return _tasksBox.values.map((v) => Map<dynamic, dynamic>.from(v)).toList();
  }

  Future<void> saveTask(String id, Map<String, dynamic> data) async {
    await _tasksBox.put(id, data);
  }

  Future<void> deleteTask(String id) async {
    await _tasksBox.delete(id);
  }
}
