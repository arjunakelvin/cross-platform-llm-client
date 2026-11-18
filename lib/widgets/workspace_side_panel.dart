import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/atom-one-light.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/home_controller.dart';
import '../controllers/workspace_controller.dart';
import '../core/ui.dart';
import '../models/workspace_models.dart';

/// Panel kode yang tampil **di samping chat** (khusus desktop).
///
/// Memakai [WorkspaceController] yang sama dengan tab Code, jadi file yang
/// sedang diedit AI langsung terlihat di sini tanpa membuka aplikasi lain.
class WorkspaceSidePanel extends StatefulWidget {
  const WorkspaceSidePanel({super.key});

  @override
  State<WorkspaceSidePanel> createState() => _WorkspaceSidePanelState();
}

class _WorkspaceSidePanelState extends State<WorkspaceSidePanel> {
  final WorkspaceController c = Get.find<WorkspaceController>();
  final ScrollController _codeScroll = ScrollController();
  final ScrollController _shellScroll = ScrollController();
  final TextEditingController _search = TextEditingController();
  StreamSubscription<int>? _flashSub;
  Timer? _flashTimer;
  bool _editing = false;
  bool _flash = false;
  bool _shellOpen = false;
  int _lastTick = 0;
  int _lastShellLen = 0;

  @override
  void initState() {
    super.initState();
    _lastTick = c.editFlashTick.value;
    _flashSub = c.editFlashTick.listen((tick) {
      if (tick == _lastTick) return;
      _lastTick = tick;
      if (!mounted) return;
      setState(() => _flash = true);
      _flashTimer?.cancel();
      _flashTimer = Timer(const Duration(milliseconds: 1100), () {
        if (mounted) setState(() => _flash = false);
      });
    });
  }

  @override
  void dispose() {
    _flashSub?.cancel();
    _flashTimer?.cancel();
    _codeScroll.dispose();
    _shellScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.isDark ? const Color(0xFF0C0C0D) : const Color(0xFFFAFAFB),
        border: Border(
          right: BorderSide(color: t.hairline, width: 0.5),
        ),
      ),
      child: Obx(() {
        return Column(children: [
          _header(context),
          _editingBanner(context),
          Container(height: 0.5, color: t.hairline),
          Expanded(child: _body(context)),
          _shellSection(context),
          _pendingBar(context),
          _footer(context),
        ]);
      }),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────

  Widget _header(BuildContext context) {
    final t = AppTokens.of(context);
    final path = c.activePath.value;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(children: [
        Icon(Icons.code_rounded, size: 17, color: t.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                path ?? 'Panel kode',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.bodyStrong.copyWith(fontSize: 12.5),
              ),
              Text(
                c.hasWorkspace
                    ? '${_folderName(c.root.value ?? '')} · ${c.files.length} file'
                    : 'Belum ada workspace',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.small.copyWith(fontSize: 10.5, color: t.faint),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Buka tab Code',
          icon: Icon(Icons.open_in_new_rounded, size: 16, color: t.muted),
          onPressed: () =>
              Get.find<HomeController>().changeTab(HomeController.codeTab),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          tooltip: 'Tutup panel',
          icon: Icon(Icons.close_rounded, size: 17, color: t.muted),
          onPressed: () => c.chatPanelOpen.value = false,
          visualDensity: VisualDensity.compact,
        ),
      ]),
    );
  }

  // ── Animasi edit ──────────────────────────────────────────────────────

  Widget _editingBanner(BuildContext context) {
    final t = AppTokens.of(context);
    final applying = c.isApplyingEdits.value;
    if (applying) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        color: t.accent.withValues(alpha: t.isDark ? 0.14 : 0.07),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.8, color: t.accent),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Mengedit ${c.applyingPath.value}…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.small.copyWith(fontSize: 11, color: t.accent),
              ),
            ),
          ]),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: t.accent.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation<Color>(t.accent),
            ),
          ),
        ]),
      );
    }
    if (_flash) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        color: t.green.withValues(alpha: t.isDark ? 0.16 : 0.10),
        child: Row(children: [
          Icon(Icons.check_circle_rounded, size: 14, color: t.green),
          const SizedBox(width: 6),
          Text('Perubahan file diterapkan',
              style: t.small.copyWith(fontSize: 11, color: t.green)),
        ]),
      );
    }
    return const SizedBox.shrink();
  }

  // ── Body ──────────────────────────────────────────────────────────────

  Widget _body(BuildContext context) {
    final t = AppTokens.of(context);
    if (!c.hasWorkspace) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.folder_open_rounded, size: 30, color: t.faint),
            const SizedBox(height: 10),
            Text('Belum ada workspace',
                style: t.bodyStrong.copyWith(fontSize: 13)),
            const SizedBox(height: 4),
            Text(
              'Buka folder project untuk melihat kode yang diedit AI '
              'langsung di samping chat.',
              textAlign: TextAlign.center,
              style: t.small.copyWith(fontSize: 11.5, height: 1.45),
            ),
            const SizedBox(height: 12),
            PillButton(
              label: 'Buka folder',
              icon: Icons.folder_open_rounded,
              primary: true,
              onPressed: c.chooseWorkspace,
            ),
          ]),
        ),
      );
    }
    final path = c.activePath.value;
    if (path == null) return _filePicker(context);
    return Column(children: [
      Expanded(
        child: _editing
            ? Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: TextField(
                  controller: c.editorController,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  style: GoogleFonts.firaCode(
                      fontSize: 11.8, height: 1.55, color: t.text),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                  ),
                ),
              )
            : _codeView(context),
      ),
    ]);
  }

  Widget _codeView(BuildContext context) {
    final t = AppTokens.of(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      margin: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _flash
              ? t.green.withValues(alpha: 0.55)
              : c.isApplyingEdits.value
                  ? t.accent.withValues(alpha: 0.45)
                  : Colors.transparent,
          width: 1.2,
        ),
      ),
      child: SingleChildScrollView(
        controller: _codeScroll,
        child: SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: HighlightView(
              c.prettyActiveContent(),
              language: _highlightLanguage(c.activeLanguage),
              theme: t.isDark ? atomOneDarkTheme : atomOneLightTheme,
              padding: EdgeInsets.zero,
              textStyle:
                  GoogleFonts.firaCode(fontSize: 11.8, height: 1.55),
            ),
          ),
        ),
      ),
    );
  }

  Widget _filePicker(BuildContext context) {
    final t = AppTokens.of(context);
    final query = _search.text.trim().toLowerCase();
    final files = c.files
        .where((file) =>
            query.isEmpty || file.relativePath.toLowerCase().contains(query))
        .take(120)
        .toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          style: t.body.copyWith(fontSize: 12),
          decoration: appInputDecoration(
            context,
            hint: 'Cari file untuk ditampilkan…',
            prefix: Icon(Icons.search_rounded, size: 15, color: t.muted),
          ),
        ),
      ),
      Expanded(
        child: files.isEmpty
            ? Center(child: Text('Tidak ada file.', style: t.small))
            : ListView.builder(
              primary: false,
                itemCount: files.length,
                itemBuilder: (_, index) {
                  final file = files[index];
                  return InkWell(
                    onTap: () => c.openFileAt(file.relativePath, force: true),
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(children: [
                        Icon(_fileIcon(file), size: 13, color: t.muted),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(file.relativePath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.mono.copyWith(fontSize: 11)),
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }

  // ── Shell ─────────────────────────────────────────────────────────────

  Widget _shellSection(BuildContext context) {
    final t = AppTokens.of(context);
    final running = c.isRunningCommand.value;
    final last = c.lastCommand.value;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.hairline, width: 0.5)),
        color: t.isDark ? const Color(0xFF0B0B0C) : const Color(0xFFF7F7F9),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        InkWell(
          onTap: () => setState(() => _shellOpen = !_shellOpen),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
            child: Row(children: [
              Icon(Icons.terminal_rounded, size: 15, color: t.muted),
              const SizedBox(width: 7),
              Text('Shell', style: t.label.copyWith(fontSize: 11.5)),
              if (running) ...[
                const SizedBox(width: 8),
                SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                      strokeWidth: 1.6, color: t.accent),
                ),
              ] else if (last != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${last.ok ? 'OK' : 'exit ${last.exitCode}'} · ${last.command}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(
                        fontSize: 10.5,
                        color: last.ok ? t.green : t.red),
                  ),
                ),
              ],
              const Spacer(),
              Icon(
                _shellOpen
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_up_rounded,
                size: 17,
                color: t.muted,
              ),
            ]),
          ),
        ),
        if (_shellOpen) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 8, 4),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: c.commandInput,
                  style: t.mono.copyWith(fontSize: 11.5),
                  decoration: appInputDecoration(
                    context,
                    hint: 'Perintah shell, mis. flutter analyze',
                    prefix: Text('> ',
                        style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: t.muted)),
                  ),
                  onSubmitted: (value) {
                    if (running) return;
                    c.runCommand(value);
                  },
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Jalankan',
                icon: Icon(Icons.play_arrow_rounded,
                    size: 19, color: running ? t.faint : t.accent),
                onPressed: running ? null : () => c.runCommand(),
                visualDensity: VisualDensity.compact,
              ),
            ]),
          ),
          SizedBox(
            height: 118,
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(10, 0, 10, 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: t.isDark ? Colors.black : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: t.hairline),
              ),
              child: Obx(() {
                final text = c.commandOutput.value;
                if (text.length > _lastShellLen) {
                  _lastShellLen = text.length;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (_shellScroll.hasClients) {
                      _shellScroll
                          .jumpTo(_shellScroll.position.maxScrollExtent);
                    }
                  });
                }
                if (text.trim().isEmpty) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      'Belum ada output. Jalankan perintah shell di sini.',
                      style: t.small.copyWith(fontSize: 10.5, color: t.faint),
                    ),
                  );
                }
                return SingleChildScrollView(
                  controller: _shellScroll,
                  child: SizedBox(
                    width: double.infinity,
                    child: SelectableText(
                      text,
                      style: t.mono.copyWith(fontSize: 10.5, height: 1.45),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ]),
    );
  }

  // ── Pending edits + footer ────────────────────────────────────────────

  Widget _pendingBar(BuildContext context) {
    final t = AppTokens.of(context);
    if (c.pendingEdits.isEmpty || c.isApplyingEdits.value) {
      return const SizedBox.shrink();
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(10, 4, 10, 0),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: t.accent.withValues(alpha: t.isDark ? 0.12 : 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.accent.withValues(alpha: 0.30)),
      ),
      child: Row(children: [
        Icon(Icons.edit_note_rounded, size: 16, color: t.accent),
        const SizedBox(width: 6),
        Expanded(
          child: Text('${c.pendingEdits.length} file diusulkan AI',
              style: t.small.copyWith(fontSize: 11.5, color: t.text)),
        ),
        PillButton(
          label: 'Terapkan',
          primary: true,
          onPressed: c.applyEdits,
        ),
        const SizedBox(width: 4),
        IconButton(
          tooltip: 'Batalkan usulan',
          icon: Icon(Icons.close_rounded, size: 15, color: t.muted),
          onPressed: c.discardEdits,
          visualDensity: VisualDensity.compact,
        ),
      ]),
    );
  }

  Widget _footer(BuildContext context) {
    final t = AppTokens.of(context);
    final hasFile = c.activePath.value != null;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Row(children: [
        if (hasFile) ...[
          IconButton(
            tooltip: _editing ? 'Pratinjau' : 'Edit manual',
            icon: Icon(
              _editing ? Icons.visibility_outlined : Icons.edit_outlined,
              size: 16,
              color: t.muted,
            ),
            onPressed: () => setState(() => _editing = !_editing),
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Simpan file',
            icon: Icon(Icons.save_outlined,
                size: 16,
                color: c.isEditorDirty.value ? t.accent : t.faint),
            onPressed: c.isEditorDirty.value ? c.saveEditor : null,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            tooltip: 'Kirim file ini sebagai konteks AI',
            icon: Icon(
              c.contextPaths.contains(c.activePath.value)
                  ? Icons.bookmark_added_rounded
                  : Icons.bookmark_add_outlined,
              size: 16,
              color: c.contextPaths.contains(c.activePath.value)
                  ? t.accent
                  : t.muted,
            ),
            onPressed: () => c.toggleContext(c.activePath.value!),
            visualDensity: VisualDensity.compact,
          ),
        ],
        const Spacer(),
        if (c.isEditorDirty.value)
          Text('Belum disimpan',
              style: t.small.copyWith(fontSize: 10, color: t.orange)),
      ]),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  String _folderName(String path) {
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.trim().isNotEmpty)
        .toList();
    return parts.isEmpty ? path : parts.last;
  }

  IconData _fileIcon(WorkspaceFile file) {
    final ext = file.extension;
    if (['dart', 'js', 'ts', 'tsx', 'jsx', 'py', 'go', 'rs', 'java', 'kt']
        .contains(ext)) {
      return Icons.code_rounded;
    }
    if (['json', 'yaml', 'yml', 'toml', 'xml'].contains(ext)) {
      return Icons.data_object_rounded;
    }
    if (['md', 'txt'].contains(ext)) return Icons.article_outlined;
    return Icons.insert_drive_file_outlined;
  }

  String _highlightLanguage(String ext) {
    const map = {
      'dart': 'dart',
      'js': 'javascript',
      'mjs': 'javascript',
      'jsx': 'javascript',
      'ts': 'typescript',
      'tsx': 'typescript',
      'py': 'python',
      'rb': 'ruby',
      'rs': 'rust',
      'kt': 'kotlin',
      'kts': 'kotlin',
      'sh': 'bash',
      'bash': 'bash',
      'bat': 'dos',
      'cmd': 'dos',
      'ps1': 'powershell',
      'yml': 'yaml',
      'yaml': 'yaml',
      'md': 'markdown',
      'html': 'xml',
      'htm': 'xml',
      'svg': 'xml',
      'cs': 'cs',
      'h': 'cpp',
      'hpp': 'cpp',
      'json': 'json',
      'xml': 'xml',
      'css': 'css',
      'php': 'php',
      'sql': 'sql',
      'toml': 'ini',
      'ini': 'ini',
    };
    return map[ext] ?? ext;
  }
}
