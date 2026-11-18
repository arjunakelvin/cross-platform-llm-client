// Stub Workspace untuk web: fitur Code hanya tersedia di aplikasi desktop,
// jadi semua operasi file mengembalikan nilai kosong dan tidak menyentuh
// filesystem. Build web tetap aman tanpa `dart:io`.
import '../models/workspace_models.dart';

bool get workspaceIOAvailable => false;

String get workspacePathSeparator => '/';

String joinWorkspacePath(String root, String relative) {
  final cleaned = relative.replaceAll('\\', '/');
  return root.endsWith('/') ? '$root$cleaned' : '$root/$cleaned';
}

Future<List<WorkspaceFile>> listWorkspaceFiles(
  String root, {
  int maxFiles = 6000,
}) async {
  return const <WorkspaceFile>[];
}

Future<String?> readWorkspaceText(String path, {int maxBytes = 400000}) async {
  return null;
}

Future<int> workspaceFileSize(String path) async => -1;

Future<void> writeWorkspaceText(String path, String content) async {}

Future<void> deleteWorkspacePath(String path) async {}

Future<String?> backupWorkspaceFile(String root, String relativePath) async {
  return null;
}

Future<List<WorkspaceSearchHit>> searchWorkspaceFiles(
  String root,
  String query, {
  int maxResults = 120,
  int maxFileBytes = 600000,
}) async {
  return const <WorkspaceSearchHit>[];
}

Future<CommandResult> runWorkspaceCommand(
  String cwd,
  String command, {
  Duration timeout = const Duration(minutes: 6),
  void Function(String chunk)? onOutput,
}) async {
  return CommandResult(
    command: command,
    output: 'Fitur Code hanya tersedia di aplikasi desktop.',
    exitCode: -1,
    durationMs: 0,
  );
}
