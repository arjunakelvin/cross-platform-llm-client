/// Plain-Dart placeholder — only compiled on web, where the desktop
/// loopback flow is not available.
class DiscordLoopback {
  DiscordLoopback._();

  static const int preferredPort = 8318;

  static Future<bool> start(String expectedState) async => false;

  static Future<Map<String, String>?> wait({
    required String expectedState,
    required Duration timeout,
  }) async =>
      null;

  static Future<void> close() async {}
}
