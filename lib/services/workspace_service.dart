// Facade Workspace: memilih implementasi file-system sesuai platform.
//
// - Desktop/native → `workspace_files_io.dart` (baca/tulis file, cari teks,
//   jalankan perintah build).
// - Web → `workspace_files_stub.dart` (tidak melakukan apa pun; tab Code
//   memang tidak ditampilkan di web).
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:get/get.dart';

import '../models/workspace_models.dart';
import 'workspace_files_stub.dart'
    if (dart.library.io) 'workspace_files_io.dart' as fs;

export 'workspace_files_stub.dart'
    if (dart.library.io) 'workspace_files_io.dart';

/// Layanan tipis di atas operasi file workspace.
///
/// Semua pemanggilan berat tetap di `fs.*`, sehingga controller mudah diuji
/// dan web tidak pernah menyentuh `dart:io`.
class WorkspaceService extends GetxService {
  bool get isSupported => !kIsWeb && fs.workspaceIOAvailable;

  /// Dialog pilih folder project (hanya desktop).
  Future<String?> pickFolder() async {
    if (!isSupported) return null;
    try {
      final path = await FilePicker.getDirectoryPath(
        dialogTitle: 'Pilih folder project',
        lockParentWindow: true,
      );
      if (path == null || path.trim().isEmpty) return null;
      return path;
    } catch (_) {
      return null;
    }
  }

  Future<List<WorkspaceFile>> listFiles(String root) =>
      fs.listWorkspaceFiles(root);

  Future<String?> readText(String absolutePath, {int maxBytes = 400000}) =>
      fs.readWorkspaceText(absolutePath, maxBytes: maxBytes);

  Future<void> writeText(String absolutePath, String content) =>
      fs.writeWorkspaceText(absolutePath, content);

  Future<void> deletePath(String absolutePath) =>
      fs.deleteWorkspacePath(absolutePath);

  Future<String?> backup(String root, String relativePath) =>
      fs.backupWorkspaceFile(root, relativePath);

  Future<List<WorkspaceSearchHit>> search(String root, String query) =>
      fs.searchWorkspaceFiles(root, query);

  Future<CommandResult> run(
    String root,
    String command, {
    void Function(String chunk)? onOutput,
  }) =>
      fs.runWorkspaceCommand(root, command, onOutput: onOutput);

  String absolute(String root, String relativePath) =>
      fs.joinWorkspacePath(root, relativePath);
}
