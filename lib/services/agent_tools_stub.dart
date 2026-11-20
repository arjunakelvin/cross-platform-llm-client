// Versi web dari 11 tool coding agent.
//
// Tab Code memang desktop-only, jadi semua fungsi di sini hanya mengembalikan
// pesan "khusus desktop". File ini dipakai lewat conditional import di
// `agent_tools_service.dart` sehingga build web tidak menyentuh `dart:io`.
import '../models/workspace_models.dart';
import 'agent_tools_types.dart';

const int agentMaxReadBytes = 600000;
const int agentMaxSearchHits = 200;

String? resolveAgentPath(String root, String relative) => null;

Future<String> toolListDir(String root, String path) async =>
    'Error: tool agent hanya tersedia di aplikasi desktop.';

Future<String> toolFindByName(
  String root,
  String pattern, {
  String directory = '',
}) async =>
    'Error: tool agent hanya tersedia di aplikasi desktop.';

Future<String> toolGrepSearch(
  String root,
  String query, {
  bool isRegex = false,
  String includePattern = '',
}) async =>
    'Error: tool agent hanya tersedia di aplikasi desktop.';

Future<String> toolReadFile(
  String root,
  String path, {
  int? startLine,
  int? endLine,
}) async =>
    'Error: tool agent hanya tersedia di aplikasi desktop.';

Future<String> toolViewFileOutline(String root, String path) async =>
    'Error: tool agent hanya tersedia di aplikasi desktop.';

Future<AgentFileOpResult> toolCreateFile(
  String root,
  String path,
  String content,
) async =>
    const AgentFileOpResult.failed('Error: tool agent hanya tersedia di desktop.');

Future<AgentFileOpResult> toolEditFile(
  String root,
  String path,
  String target,
  String replacement,
) async =>
    const AgentFileOpResult.failed('Error: tool agent hanya tersedia di desktop.');

Future<AgentFileOpResult> toolMultiEditFile(
  String root,
  String path,
  List<Map<String, String>> edits,
) async =>
    const AgentFileOpResult.failed('Error: tool agent hanya tersedia di desktop.');

Future<AgentFileOpResult> toolDeleteFile(String root, String path) async =>
    const AgentFileOpResult.failed('Error: tool agent hanya tersedia di desktop.');

void cancelRunningShell() {}

Future<CommandResult> toolRunShell(
  String root,
  String command, {
  String workingDir = '',
  int timeoutSeconds = 30,
  void Function(String chunk)? onOutput,
}) async =>
    CommandResult(
      command: command,
      output: 'Error: tool agent hanya tersedia di aplikasi desktop.',
      exitCode: -1,
      durationMs: 0,
    );

String detectDiagnosticsCommand(String root) => '';

bool isFetchableUrl(String url) => false;

Future<String> toolFetchUrl(
  String root,
  String url, {
  int maxChars = 40000,
}) async =>
    'Error: fetch_url hanya tersedia di aplikasi desktop.';

Future<CommandResult> toolGetDiagnostics(
  String root, {
  void Function(String chunk)? onOutput,
}) async =>
    const CommandResult(
      command: 'get_diagnostics',
      output: 'Error: tool agent hanya tersedia di aplikasi desktop.',
      exitCode: -1,
      durationMs: 0,
    );
