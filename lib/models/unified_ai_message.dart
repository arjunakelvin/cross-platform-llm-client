import 'chat_message.dart';

/// Model terpadu untuk keluaran Gemini native grounding maupun pipeline
/// lokal — supaya UI merender keduanya dengan cara yang identik.
class UnifiedAiMessage {
  const UnifiedAiMessage({
    required this.textContent,
    this.citations = const <WebCitation>[],
    this.activeEngine = '',
    this.searchStatus = '',
  });

  final String textContent;
  final List<WebCitation> citations;
  final String activeEngine; // 'gemini' | 'local' | ''
  final String searchStatus;

  bool get hasCitations => citations.isNotEmpty;
}
