// One-off helper: ganti string UI hardcoded dengan kunci terjemahan GetX.
import 'dart:io';

void main() {
  void patch(String path, Map<String, String> replacements) {
    final file = File(path);
    if (!file.existsSync()) return;
    var text = file.readAsStringSync();
    replacements.forEach((from, to) {
      text = text.replaceAll("'$from'", "'$to'.tr");
      text = text.replaceAll('"$from"', "'$to'.tr");
    });
    // `.tr` bukan konstanta — hapus `const` pada Text yang terdampak.
    text = text.replaceAll("const Text('", "Text('");
    file.writeAsStringSync(text);
    stdout.writeln('patched $path');
  }

  patch('lib/views/chat_view.dart', <String, String>{
    'New chat': 'nav.newChat',
    'Searching the web…': 'chat.searchingWeb',
    'Ask anything': 'chat.askAnything',
    'Reading image…': 'chat.readingImage',
    'Listening to audio…': 'chat.listeningAudio',
    'Listening… tap mic to stop': 'chat.listeningMic',
    'No model selected': 'status.noModel',
    'Loading model…': 'status.loadingModel',
    'No model loaded': 'status.noModelLoaded',
    'Load a model to continue this chat': 'status.loadModel',
    'Switch model': 'action.switchModel',
    'Cancel': 'common.cancel',
    'Model': 'label.model',
    'Context': 'label.context',
    'tokens': 'label.tokens',
    'Camera': 'chat.camera',
    'Photos': 'chat.photos',
    'Files': 'chat.files',
    'Needs a vision model': 'chat.needsVision',
    'Dismiss': 'common.dismiss',
    'Save All': 'common.saveAll',
    'Clear': 'common.clear',
  });

  patch('lib/widgets/chat_drawer.dart', <String, String>{
    'This conversation will be permanently deleted.': 'empty.deleteConfirm',
    'Cancel': 'common.cancel',
    'Delete': 'common.delete',
    'Today': 'common.today',
    'Yesterday': 'common.yesterday',
    'Previous 7 days': 'common.previous7',
    'Previous 30 days': 'common.previous30',
    'Older': 'common.older',
    'Chats': 'nav.chats',
    'New chat': 'nav.newChat',
    'Search': 'common.search',
    'No conversations yet': 'empty.noConversations',
    'No matches': 'empty.noMatches',
    'Your chats will show up here.': 'empty.noConversationsHint',
    'Try a different word.': 'empty.noMatchesHint',
    'Long-press a chat to delete it': 'empty.longPressDelete',
  });
}
