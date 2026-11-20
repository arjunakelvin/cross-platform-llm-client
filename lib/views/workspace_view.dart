import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-dark.dart';
import 'package:flutter_highlight/themes/atom-one-light.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../controllers/home_controller.dart';
import '../controllers/workspace_controller.dart';
import '../core/ui.dart';
import '../services/dashboard_config_service.dart';
import '../models/workspace_models.dart';
import '../services/code_diagnostics.dart';
import '../services/workspace_agent.dart';
import '../utils/chat_links.dart';
import '../utils/math_syntax.dart';
import '../utils/thought_parser.dart';
import '../widgets/diff_code_viewer.dart';
import '../widgets/math_builder.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/thought_disclosure.dart';
import '../widgets/code_block.dart';

/// Tab **Code** (desktop): workspace ala opencode — pilih folder project,
/// jelajahi file, minta AI menganalisa/memperbaiki, setujui perubahan, lalu
/// jalankan build/test dari panel terminal.
class WorkspaceView extends StatefulWidget {
  const WorkspaceView({super.key});

  @override
  State<WorkspaceView> createState() => _WorkspaceViewState();
}

class _WorkspaceViewState extends State<WorkspaceView> {
  final WorkspaceController c = Get.find<WorkspaceController>();
  final ScrollController _chatScroll = ScrollController();
  final ScrollController _terminalScroll = ScrollController();
  late final FocusNode _composerFocus =
      FocusNode(onKeyEvent: _onComposerKey);
  final Set<String> _expandedEdits = <String>{};
  /// Folder yang di-collapse (relatif dari root workspace). Default: semua
  /// terbuka, jadi tree tampil penuh saat pertama dibuka.
  final Set<String> _collapsedDirs = <String>{};

  String _pane = 'editor';
  bool _editing = false;
  bool _terminalOpen = false;
  int _lastMessages = 0;
  int _lastStreamLen = 0;
  int _lastOutputLen = 0;
  bool _showJumpToBottom = false;

  @override
  void dispose() {
    _chatScroll.dispose();
    _terminalScroll.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  /// Enter mengirim, Shift+Enter menambah baris baru — sama seperti chat
  /// utama. Tanpa ini, TextField multiline menelan Enter dan pesan tidak
  /// pernah terkirim.
  KeyEventResult _onComposerKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (c.isThinking.value) return KeyEventResult.handled;
    c.send();
    return KeyEventResult.handled;
  }

  /// Auto-scroll ke bawah **hanya** kalau user sedang berada di bawah.
  /// Sebelumnya setiap token memaksa lompat ke dasar, jadi bubble lama
  /// seolah hilang saat user mencoba membaca ke atas.
  void _scrollChatToEnd({bool force = false}) {
    if (!_chatScroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScroll.hasClients) return;
      final position = _chatScroll.position;
      final distanceToBottom = position.maxScrollExtent - position.pixels;
      if (!force && distanceToBottom > 160) return;
      _chatScroll.jumpTo(position.maxScrollExtent);
    });
  }

  void _scrollTerminalToEnd() {
    if (!_terminalScroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_terminalScroll.hasClients) return;
      _terminalScroll.jumpTo(_terminalScroll.position.maxScrollExtent);
    });
  }

  Future<void> _openFile(String path) async {
    await c.openFileAt(path);
    if (!mounted) return;
    if (c.activePath.value == path) {
      setState(() {
        _pane = 'editor';
        _editing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      appBar: appScreenBar(
        context,
        title: 'Code',
        actions: [
          Obx(() {
            if (!c.hasWorkspace) return const SizedBox.shrink();
            final busy =
                c.isRunningCommand.value || c.isThinking.value;
            return AppBarIcon(
              icon: Icons.build_circle_outlined,
              tooltip: 'Build + Fix (jalan otomatis, AI perbaiki error)',
              onPressed: busy ? null : c.buildAndFix,
            );
          }),
          Obx(() {
            if (!c.hasWorkspace) return const SizedBox.shrink();
            return AppBarIcon(
              icon: Icons.refresh_rounded,
              tooltip: 'Pindai ulang folder',
              onPressed: c.isScanning.value ? null : c.refreshFiles,
            );
          }),
          Obx(() {
            if (c.recentRoots.isEmpty) return const SizedBox.shrink();
            return PopupMenuButton<String>(
              tooltip: 'Workspace terakhir',
              icon: Icon(Icons.history_rounded, size: 22, color: t.text),
              onSelected: c.openWorkspace,
              itemBuilder: (_) => [
                for (final path in c.recentRoots)
                  PopupMenuItem<String>(
                    value: path,
                    child: Text(path,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body),
                  ),
              ],
            );
          }),
          AppBarIcon(
            icon: Icons.folder_open_rounded,
            tooltip: 'Buka folder project',
            onPressed: c.chooseWorkspace,
          ),
        ],
      ),
      body: Obx(() {
        if (!c.hasWorkspace) return _buildEmpty(context);
        return LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1140;
          if (wide) {
            return Row(children: [
              SizedBox(
                  width: 290, child: Obx(() => _buildFilesPane(context))),
              _divider(t),
              Expanded(child: Obx(() => _buildEditorPane(context))),
              _divider(t),
              SizedBox(
                  width: 400, child: Obx(() => _buildAgentPane(context))),
            ]);
          }
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: AppSegmented<String>(
                items: const [
                  ('files', 'Berkas'),
                  ('editor', 'Editor'),
                  ('agent', 'Agent'),
                ],
                selected: _pane,
                onChanged: (value) => setState(() => _pane = value),
              ),
            ),
            Expanded(
              child: Obx(() => switch (_pane) {
                    'files' => _buildFilesPane(context),
                    'agent' => _buildAgentPane(context),
                    _ => _buildEditorPane(context),
                  }),
            ),
          ]);
        });
      }),
    );
  }

  Widget _divider(AppTokens t) => Container(
        width: 0.5,
        color: t.hairline,
      );

  // ── Empty / welcome ───────────────────────────────────────────────────

  Widget _buildEmpty(BuildContext context) {
    final t = AppTokens.of(context);
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: t.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(Icons.code_rounded, size: 32, color: t.accent),
              ),
              const SizedBox(height: 18),
              Text('Workspace project',
                  style: GoogleFonts.inter(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      color: t.text)),
              const SizedBox(height: 8),
              Text(
                'Pilih folder project di komputer ini. AI bisa membaca file '
                'yang kamu pilih, menjelaskan kode, mencari bug, dan menulis '
                'perbaikan — setiap perubahan menunggu persetujuanmu.',
                textAlign: TextAlign.center,
                style: t.caption.copyWith(height: 1.5),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Buka folder project',
                icon: Icons.folder_open_rounded,
                onPressed: c.chooseWorkspace,
                expand: false,
              ),
              if (c.recentRoots.isNotEmpty) ...[
                SectionHeader('Terakhir dibuka',
                    padding: const EdgeInsets.fromLTRB(4, 24, 4, 8)),
                AppGroup(children: [
                  for (final path in c.recentRoots.take(5))
                    AppRow(
                      icon: Icons.folder_rounded,
                      title: path.split(RegExp(r'[\\/]')).last,
                      subtitle: path,
                      chevron: true,
                      onTap: () => c.openWorkspace(path),
                    ),
                ]),
              ],
              const SizedBox(height: 14),
              Text(
                'Build & test dijalankan lewat panel Terminal (cmd.exe) di '
                'dalam folder project.',
                textAlign: TextAlign.center,
                style: t.small.copyWith(color: t.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Files pane ────────────────────────────────────────────────────────

  /// Path breadcrumb ala VS Code — menampilkan lokasi file yang sedang
  /// dibuka supaya pengguna tahu persis di mana file tersebut berada.
  Widget _breadcrumbBar(BuildContext context) {
    final t = AppTokens.of(context);
    return Obx(() {
      final p = c.activePath.value;
      if (p == null || p.isEmpty) return const SizedBox.shrink();
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: t.hairline, width: 0.5),
          ),
        ),
        child: Row(
          children: [
            Icon(Icons.folder_open_outlined, size: 12, color: t.faint),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                p,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.small.copyWith(
                  fontSize: 10.5,
                  fontFamily: 'monospace',
                  color: t.faint,
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  /// Garis vertikal pemandu (indent guide) ala VS Code.
  Widget _indentGuides(BuildContext context, int depth) {
    final t = AppTokens.of(context);
    if (depth <= 0) return const SizedBox.shrink();
    final color = t.faint.withValues(alpha: 0.30);
    return Row(
      children: List.generate(
        depth,
        (i) => Padding(
          padding: const EdgeInsets.only(left: 8, right: 4),
          child: SizedBox(
            width: 1,
            height: double.infinity,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    );
  }

  Widget _withIndent(BuildContext context, int depth, Widget child) {
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          child: _indentGuides(context, depth),
        ),
        child,
      ],
    );
  }

  Widget _buildFilesPane(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      color: t.isDark ? const Color(0xFF0C0C0D) : t.surface.withValues(alpha: 0.4),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 4),
          child: Row(children: [
            Icon(Icons.folder_special_rounded, size: 18, color: t.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_folderName(c.root.value ?? ''),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStrong.copyWith(fontSize: 14)),
                  Text(
                    [
                      c.projectLabel,
                      c.workspaceSummary,
                    ].where((e) => e.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'File baru',
              icon: Icon(Icons.note_add_outlined, size: 17, color: t.muted),
              onPressed: () => _showNewFileSheet(context),
            ),
            IconButton(
              tooltip: 'Salin ringkasan project',
              icon: Icon(Icons.content_copy_rounded, size: 16, color: t.muted),
              onPressed: c.copyDigest,
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: TextField(
            onChanged: c.setFileQuery,
            style: t.body.copyWith(fontSize: 13),
            decoration: appInputDecoration(
              context,
              hint: 'Cari file…',
              prefix: Icon(Icons.search_rounded, size: 17, color: t.muted),
            ),
          ),
        ),
        _breadcrumbBar(context),
        Expanded(
          child: c.isScanning.value
              ? Center(
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.2, color: t.accent),
                  ),
                )
              : c.visibleFiles.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          c.fileQuery.value.isEmpty
                              ? 'Folder ini kosong.'
                              : 'Tidak ada file yang cocok.',
                          textAlign: TextAlign.center,
                          style: t.small,
                        ),
                      ),
                    )
                  : _filePaneBody(context),
        ),
        Container(height: 0.5, color: t.hairline),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(children: [
            Expanded(
              child: PillButton(
                label: 'Analisa project',
                icon: Icons.auto_awesome_rounded,
                primary: true,
                onPressed: c.isThinking.value ? null : c.analyzeProject,
              ),
            ),
            const SizedBox(width: 6),
            IconButton(
              tooltip: 'Ganti folder',
              icon: Icon(Icons.swap_horiz_rounded, size: 20, color: t.muted),
              onPressed: c.chooseWorkspace,
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _fileRow(BuildContext context, WorkspaceFile file) {
    final t = AppTokens.of(context);
    final selected = c.activePath.value == file.relativePath;
    final inContext = c.contextPaths.contains(file.relativePath);
    return InkWell(
      onTap: () => _openFile(file.relativePath),
      child: Container(
        color: selected ? t.accent.withValues(alpha: 0.10) : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        child: Row(children: [
          Icon(_fileIcon(file),
              size: 15, color: selected ? t.accent : t.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(file.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                        fontSize: 12.5,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? t.accent : t.text)),
                if (file.directory.isNotEmpty)
                  Text(file.directory,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.small.copyWith(fontSize: 10.5, color: t.faint)),
              ],
            ),
          ),
          IconButton(
            tooltip: inContext
                ? 'Hapus dari konteks AI'
                : 'Selalu kirim file ini ke AI',
            icon: Icon(
              inContext
                  ? Icons.bookmark_added_rounded
                  : Icons.bookmark_add_outlined,
              size: 16,
              color: inContext ? t.accent : t.faint,
            ),
            onPressed: () => c.toggleContext(file.relativePath),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ]),
      ),
    );
  }

  /// Body panel file: tree folder bersarang (expand/collapse) saat kosong;
  /// list datar saat sedang search.
  Widget _filePaneBody(BuildContext context) {
    final t = AppTokens.of(context);
    final query = c.fileQuery.value.trim();
    if (query.isNotEmpty) {
      return ListView.builder(
        primary: false,
        padding: const EdgeInsets.only(bottom: 10),
        itemCount: c.visibleFiles.length,
        itemBuilder: (_, index) =>
            _fileRow(context, c.visibleFiles[index]),
      );
    }
    final items = _buildTreeItems(c.visibleFiles);
    return ListView.builder(
      primary: false,
      padding: const EdgeInsets.only(bottom: 10),
      itemCount: items.length,
      itemBuilder: (_, index) {
        final item = items[index];
        return item.file != null
            ? _treeFileRow(context, item.file!, item.depth)
            : _folderRow(context, item, t);
      },
    );
  }

  /// Flatten daftar file menjadi baris tree (folder dulu, lalu file, antre).
  List<_TreeItem> _buildTreeItems(List<WorkspaceFile> files) {
    final root = _TreeNode.root();
    for (final file in files) {
      if (file.directory.isEmpty) {
        root.files.add(file);
        continue;
      }
      final parts = file.directory.split('/');
      var node = root;
      for (final part in parts) {
        final parent = node;
        final path = parent.relPath.isEmpty
            ? part
            : '${parent.relPath}/$part';
        node = node.dirs.putIfAbsent(part, () => _TreeNode(part, path));
      }
      node.files.add(file);
    }
    // Urut folder A-Z, lalu file A-Z.
    final items = <_TreeItem>[];
    void walk(_TreeNode node, int depth) {
      final dirNames = node.dirs.keys.toList()..sort();
      for (final name in dirNames) {
        final child = node.dirs[name]!;
        items.add(_TreeItem.folder(child.name, child.relPath, depth + 1,
            _countTree(child)));
        if (!_collapsedDirs.contains(child.relPath)) {
          walk(child, depth + 1);
        }
      }
      final dirFiles = [...node.files]
        ..sort((a, b) =>
            a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      for (final file in dirFiles) {
        items.add(_TreeItem.file(file, depth + 1));
      }
    }

    walk(root, -1);
    return items;
  }

  int _countTree(_TreeNode node) {
    var count = node.files.length;
    for (final child in node.dirs.values) {
      count += _countTree(child);
    }
    return count;
  }

  Widget _folderRow(BuildContext context, _TreeItem item, AppTokens t) {
    final relPath = item.folderPath ?? '';
    final collapsed = _collapsedDirs.contains(relPath);
    final row = Container(
      padding: EdgeInsets.only(
          left: 10.0 + item.depth * 14, right: 8, top: 5, bottom: 5),
      child: Row(children: [
        Icon(
          collapsed
              ? Icons.chevron_right_rounded
              : Icons.expand_more_rounded,
          size: 16,
          color: t.muted,
        ),
        const SizedBox(width: 2),
        Icon(
          collapsed ? Icons.folder_rounded : Icons.folder_open_rounded,
          size: 15,
          color: const Color(0xFFE3B341),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(item.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.body.copyWith(
                  fontSize: 13, fontWeight: FontWeight.w600)),
        ),
        Text('${item.childCount}',
            style: t.small.copyWith(fontSize: 10.5, color: t.faint)),
      ]),
    );
    return InkWell(
      onTap: () => setState(() {
        if (collapsed) {
          _collapsedDirs.remove(relPath);
        } else {
          _collapsedDirs.add(relPath);
        }
      }),
      child: _withIndent(context, item.depth + 1, row),
    );
  }

  Widget _treeFileRow(BuildContext context, WorkspaceFile file, int depth) {
    final t = AppTokens.of(context);
    final selected = c.activePath.value == file.relativePath;
    final inContext = c.contextPaths.contains(file.relativePath);
    final row = InkWell(
      onTap: () => _openFile(file.relativePath),
      child: Container(
        color: selected ? t.accent.withValues(alpha: 0.10) : Colors.transparent,
        padding: EdgeInsets.only(
            left: 10.0 + depth * 14 + 16,
            right: 6,
            top: 6,
            bottom: 6),
        child: Row(children: [
          Icon(_fileIcon(file),
              size: 15, color: selected ? t.accent : t.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body.copyWith(
                    fontSize: 12.5,
                    fontWeight:
                        selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? t.accent : t.text)),
          ),
          IconButton(
            tooltip: inContext
                ? 'Hapus dari konteks AI'
                : 'Selalu kirim file ini ke AI',
            icon: Icon(
              inContext
                  ? Icons.bookmark_added_rounded
                  : Icons.bookmark_add_outlined,
              size: 16,
              color: inContext ? t.accent : t.faint,
            ),
            onPressed: () => c.toggleContext(file.relativePath),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ]),
      ),
    );
    return _withIndent(context, depth + 1, row);
  }

  // ── Editor pane ───────────────────────────────────────────────────────

  Widget _buildEditorPane(BuildContext context) {
    final t = AppTokens.of(context);
    final path = c.activePath.value;
    return Column(children: [
      if (path == null)
        Expanded(
          child: EmptyState(
            icon: Icons.description_outlined,
            title: 'Belum ada file dibuka',
            message: 'Pilih file di panel Berkas untuk melihat isinya, '
                'minta penjelasan, atau memperbaikinya dengan AI.',
            action: PillButton(
              label: 'Buka folder lain',
              icon: Icons.folder_open_rounded,
              onPressed: c.chooseWorkspace,
            ),
          ),
        )
      else ...[
        _editorTabBar(context),
        _editorHeader(context, path),
        Obx(() {
          c.diffTick.value;
          final change = c.diffTracker.changeFor(path);
          if (change == null || !change.pending) {
            return const SizedBox.shrink();
          }
          return DiffCodeViewer(
            change: change,
            maxHeight: 260,
            onAccept: () => c.acceptDiff(change.id),
            onReject: () => c.rejectDiff(change.id),
          );
        }),
        Container(height: 0.5, color: t.hairline),
        Obx(() {
          final applying = c.isApplyingEdits.value;
          if (!applying) return const SizedBox.shrink();
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 7, 14, 8),
            color: t.accent.withValues(alpha: t.isDark ? 0.14 : 0.07),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 1.8, color: t.accent),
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
                  const SizedBox(height: 6),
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
        }),
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            decoration: BoxDecoration(
              border: Border.all(
                color: c.isApplyingEdits.value
                    ? t.accent.withValues(alpha: 0.45)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            child: Column(
              children: [
                Expanded(
                  child: _editing
                      ? _editorField(context)
                      : _codeView(context, path),
                ),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: c.editorController,
                  builder: (context, value, _) {
                    final diags = diagnoseCode(
                        value.text, c.activeLanguage.toLowerCase());
                    return _DiagnosticBanner(diagnostics: diags);
                  },
                ),
              ],
            ),
          ),
        ),
      ],
      _terminalBar(context),
      if (_terminalOpen) _terminalPanel(context),
    ]);
  }

  // ── Tab strip (VS Code–style) ───────────────────────────────────────────
  Widget _editorTabBar(BuildContext context) {
    final t = AppTokens.of(context);
    return Obx(() {
      final tabs = c.openTabs;
      final activePath = c.activePath.value;
      if (tabs.isEmpty) return const SizedBox.shrink();
      return ColoredBox(
        color: t.isDark ? const Color(0xFF131315) : t.surface,
        child: SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            itemCount: tabs.length,
            separatorBuilder: (_, __) =>
                Container(width: 0.5, color: t.hairline),
            itemBuilder: (_, i) {
              final path = tabs[i];
              final isActive = path == activePath;
              final name = path.split('/').last;
              final file = c.openTabFile(path);
              return InkWell(
                onTap: () => c.switchTab(path),
                child: Padding(
                  padding: EdgeInsets.only(
                      left: isActive ? 10 : 12,
                      right: isActive ? 4 : 6,
                      top: 7,
                      bottom: 7),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(file == null ? Icons.description_outlined : _fileIcon(file),
                        size: 14, color: isActive ? t.accent : t.faint),
                    const SizedBox(width: 6),
                    Text(name,
                        style: t.small.copyWith(
                            color: isActive ? t.text : t.muted,
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w500)),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () => c.closeTab(path),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(Icons.close_rounded,
                            size: 14, color: t.faint),
                      ),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      );
    });
  }

  Widget _editorHeader(BuildContext context, String path) {
    final t = AppTokens.of(context);
    final file = c.activeFile;
    final inContext = c.contextPaths.contains(path);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(children: [
        Icon(file == null ? Icons.description_outlined : _fileIcon(file),
            size: 18, color: t.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(
                  child: Text(path,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.bodyStrong.copyWith(fontSize: 13.5)),
                ),
                if (c.isEditorDirty.value) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                        color: t.orange, shape: BoxShape.circle),
                  ),
                ],
              ]),
              Text(
                [
                  c.activeLanguage.toUpperCase(),
                  if (file != null) _formatBytes(file.size),
                  if (c.isEditorDirty.value) 'belum disimpan',
                ].join(' · '),
                style: t.small.copyWith(fontSize: 11, color: t.faint),
              ),
            ],
          ),
        ),
        Obx(() {
          final models = Get.find<DashboardConfigService>().models;
          final selected = c.codeModel.value;
          String labelFor(String id) {
            for (final m in models) {
              if (m.modelId == id && m.name.trim().isNotEmpty) return m.name;
            }
            return id;
          }

          final isDark = t.isDark;
          const pillDark = Color(0xFF2B2D31);
          const pillLight = Color(0xFFF0F0F1);
          final pillBg = isDark ? pillDark : pillLight;
          final textColor =
              isDark ? const Color(0xFFCECECE) : const Color(0xFF4B4B4E);
          final iconColor =
              isDark ? const Color(0xFF8B949E) : const Color(0xFF7A7A7E);
          return PopupMenuButton<String>(
            tooltip: 'Model untuk aksi AI',
            position: PopupMenuPosition.under,
            color: isDark ? const Color(0xFF26282C) : const Color(0xFFF2F2F3),
            shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(14))),
            padding: EdgeInsets.zero,
            offset: const Offset(0, 8),
            itemBuilder: (context) => [
              for (final model in models)
                PopupMenuItem<String>(
                  value: model.modelId,
                  height: 42,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (selected == model.modelId) ...[
                        Icon(Icons.check_rounded, size: 16, color: textColor),
                        const SizedBox(width: 6),
                      ] else
                        const SizedBox(width: 22),
                      Text(
                        model.name.trim().isEmpty ? model.modelId : model.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: textColor),
                      ),
                    ],
                  ),
                ),
            ],
            onSelected: (value) => c.setCodeModel(value),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: t.hairline, width: 0.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.smart_toy_rounded, size: 14, color: iconColor),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: Text(
                      selected.isEmpty ? 'Model' : labelFor(selected),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: textColor),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more_rounded, size: 16, color: iconColor),
                ],
              ),
            ),
          );
        }),
        const SizedBox(width: 6),
        IconButton(
          tooltip: 'Tampilkan kode di samping chat',
          icon: Icon(Icons.vertical_split_rounded, size: 18, color: t.muted),
          onPressed: () {
            if (!c.chatPanelOpen.value) c.chatPanelOpen.value = true;
            Get.find<HomeController>().changeTab(HomeController.chatTab);
          },
        ),
        IconButton(
          tooltip: inContext ? 'Hapus dari konteks' : 'Selalu kirim ke AI',
          icon: Icon(
            inContext
                ? Icons.bookmark_added_rounded
                : Icons.bookmark_add_outlined,
            size: 18,
            color: inContext ? t.accent : t.muted,
          ),
          onPressed: () => c.toggleContext(path),
        ),
        PillButton(
          label: _editing ? 'Pratinjau' : 'Edit',
          icon: _editing ? Icons.visibility_outlined : Icons.edit_outlined,
          onPressed: () => setState(() => _editing = !_editing),
        ),
        const SizedBox(width: 6),
        PillButton(
          label: 'Simpan',
          icon: Icons.save_outlined,
          primary: true,
          onPressed: c.isEditorDirty.value ? c.saveEditor : null,
        ),
        PopupMenuButton<String>(
          tooltip: 'Aksi AI',
          icon: Icon(Icons.more_horiz_rounded, color: t.muted),
          onSelected: (value) {
            switch (value) {
              case 'explain':
                c.explainActive();
              case 'review':
                c.reviewActive();
              case 'fix':
                c.fixActive();
              case 'copy':
                c.copyActivePath();
              case 'reveal':
                c.revealActive();
              case 'delete':
                _confirmDeleteActive(context);
              case 'close':
                c.closeFile();
            }
            if (value == 'explain' || value == 'review' || value == 'fix') {
              setState(() => _pane = 'agent');
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'explain', child: Text('Jelaskan file')),
            PopupMenuItem(value: 'review', child: Text('Review bug')),
            PopupMenuItem(value: 'fix', child: Text('Perbaiki file')),
            PopupMenuDivider(),
            PopupMenuItem(value: 'copy', child: Text('Salin path')),
            PopupMenuItem(value: 'reveal', child: Text('Buka di Explorer')),
            PopupMenuDivider(),
            PopupMenuItem(value: 'delete', child: Text('Hapus file')),
            PopupMenuItem(value: 'close', child: Text('Tutup file')),
          ],
        ),
      ]),
    );
  }

  Widget _editorField(BuildContext context) {
    final t = AppTokens.of(context);
    // Gaya editor ala VS Code: background lembap + monospace, tanpa border.
    final background = t.isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF7F7F8);
    // Mode edit: teks putih (dark) / gelap (light) — konsisten dengan tema
    // coding VS Code, plus gutter berisi line number.
    final editorColor =
        t.isDark ? const Color(0xFFFFFFFF) : const Color(0xFF3B3B3B);
    final language = c.activeLanguage.toLowerCase();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.hairline, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: c.editorController,
          builder: (context, value, _) {
            final text = value.text;
            final lineCount = text.isEmpty ? 1 : text.split('\n').length;
            final diagnostics = diagnoseCode(text, language);
            final errorLines =
                diagnostics.map((d) => d.line).toSet();
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _EditorLineNumbers(
                    lineCount: lineCount,
                    isDark: t.isDark,
                    errorLines: errorLines),
                Expanded(
                  child: TextField(
                    controller: c.editorController,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    keyboardType: TextInputType.multiline,
                    style: GoogleFonts.firaCode(
                      fontSize: 12.5,
                      height: 1.55,
                      color: editorColor,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      isCollapsed: true,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _codeView(BuildContext context, String path) {
    final t = AppTokens.of(context);
    final isDark = t.isDark;
    final code = c.prettyActiveContent();
    final lineCount = code.isEmpty ? 1 : code.split('\n').length;
    final language = c.activeLanguage.toLowerCase();
    final background =
        isDark ? const Color(0xFF1E1E1E) : const Color(0xFFF7F7F8);
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.hairline, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _EditorLineNumbers(
              lineCount: lineCount,
              isDark: isDark,
              errorLines: diagnoseCode(code, language)
                  .map((d) => d.line)
                  .toSet(),
            ),
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                child: SingleChildScrollView(
                  primary: false,
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: HighlightView(
                      code,
                      language: _highlightLanguage(c.activeLanguage),
                      theme: isDark ? atomOneDarkTheme : atomOneLightTheme,
                      padding: EdgeInsets.zero,
                      textStyle:
                          GoogleFonts.firaCode(fontSize: 12.5, height: 1.55),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Terminal ──────────────────────────────────────────────────────────

  Widget _terminalBar(BuildContext context) {
    final t = AppTokens.of(context);
    final last = c.lastCommand.value;
    return InkWell(
      onTap: () => setState(() => _terminalOpen = !_terminalOpen),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: t.hairline, width: 0.5)),
        ),
        child: Row(children: [
          Icon(Icons.terminal_rounded, size: 16, color: t.muted),
          const SizedBox(width: 8),
          Text('Terminal', style: t.label.copyWith(fontSize: 12)),
          if (c.isRunningCommand.value) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 1.8, color: t.accent),
            ),
          ] else if (last != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '${last.command} · ${last.ok ? 'OK' : 'exit ${last.exitCode}'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.small.copyWith(
                    fontSize: 11, color: last.ok ? t.green : t.red),
              ),
            ),
          ],
          const Spacer(),
          if (c.lastCommand.value != null && !c.lastCommand.value!.ok)
            TextButton(
              onPressed: c.fixBuildErrors,
              child: Text('Minta AI perbaiki',
                  style: TextStyle(fontSize: 12, color: t.accent)),
            ),
          Icon(_terminalOpen
              ? Icons.keyboard_arrow_down_rounded
              : Icons.keyboard_arrow_up_rounded,
              size: 18, color: t.muted),
        ]),
      ),
    );
  }

  Widget _terminalPanel(BuildContext context) {
    final t = AppTokens.of(context);
    if (c.isRunningCommand.value || c.commandOutput.value.length > _lastOutputLen) {
      _lastOutputLen = c.commandOutput.value.length;
      _scrollTerminalToEnd();
    }
    final suggestions = c.commandSuggestions;
    return Container(
      height: 268,
      decoration: BoxDecoration(
        color: t.isDark ? const Color(0xFF0B0B0C) : const Color(0xFFF7F7F9),
        border: Border(top: BorderSide(color: t.hairline, width: 0.5)),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Row(children: [
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final suggestion in suggestions) ...[
                    PillButton(
                      label: suggestion.label,
                      onPressed: c.isRunningCommand.value
                          ? null
                          : () => c.runCommand(suggestion.command),
                    ),
                    const SizedBox(width: 6),
                  ],
                ]),
              ),
            ),
            IconButton(
              tooltip: 'Bersihkan output',
              icon: Icon(Icons.delete_outline_rounded, size: 17, color: t.muted),
              onPressed: c.clearCommandOutput,
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 8, 6),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: c.commandInput,
                style: t.mono.copyWith(fontSize: 12),
                onSubmitted: (value) => c.runCommand(value),
                decoration: appInputDecoration(
                  context,
                  hint: 'Perintah, mis. flutter analyze',
                  prefix: Text('> ',
                      style: TextStyle(
                          fontFamily: 'monospace', color: t.muted)),
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (c.isRunningCommand.value)
              PillButton(
                label: 'Stop',
                icon: Icons.stop_rounded,
                destructive: true,
                onPressed: c.cancelAgentShell,
              )
            else
              PillButton(
                label: 'Jalankan',
                icon: Icons.play_arrow_rounded,
                primary: true,
                onPressed: () => c.runCommand(),
              ),
          ]),
        ),
        Expanded(
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: t.isDark ? Colors.black : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.hairline),
            ),
            child: SingleChildScrollView(
              controller: _terminalScroll,
              child: SelectableText(
                c.commandOutput.value.isEmpty
                    ? 'Output build / test muncul di sini.'
                    : c.commandOutput.value,
                style: GoogleFonts.firaCode(
                  fontSize: 11.5,
                  height: 1.5,
                  color: c.commandOutput.value.isEmpty
                      ? t.faint
                      : (t.isDark
                          ? const Color(0xFFE6E6E6)
                          : const Color(0xFF222222)),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  // ── Agent pane ────────────────────────────────────────────────────────

  Widget _buildAgentPane(BuildContext context) {
    final t = AppTokens.of(context);
    final messageCount = c.messages.length;
    final thinking = c.isThinking.value;
    final hasEdits = c.pendingEdits.isNotEmpty;
    final hasCommands = c.suggestedCommands.isNotEmpty;
    final hasPlan = c.agentPlan.isNotEmpty;
    final extraCount =
        (hasPlan ? 1 : 0) + (thinking ? 1 : 0) + (hasEdits ? 1 : 0) + (hasCommands ? 1 : 0);
    if (messageCount != _lastMessages ||
        c.streamingReply.value.length != _lastStreamLen) {
      final newMessage = messageCount != _lastMessages;
      _lastMessages = messageCount;
      _lastStreamLen = c.streamingReply.value.length;
      _scrollChatToEnd(force: newMessage);
    }

    Widget itemAt(int index) {
      if (index < messageCount) {
        final list = c.messages;
        if (index >= list.length) return const SizedBox.shrink();
        return _messageBubble(context, list[index]);
      }
      final extras = <Widget>[
        if (hasPlan) _planCard(context),
        if (thinking) _streamingBubble(context),
        if (hasEdits) _pendingEditsCard(context),
        if (hasCommands) _suggestedCommandsCard(context),
      ];
      final slot = index - messageCount;
      if (slot < 0 || slot >= extras.length) return const SizedBox.shrink();
      return extras[slot];
    }
    return Container(
      decoration: BoxDecoration(
        color: t.isDark ? const Color(0xFF0C0C0D) : Colors.white,
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
          child: Row(children: [
            Icon(Icons.auto_awesome_rounded, size: 18, color: t.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AI Agent', style: t.bodyStrong.copyWith(fontSize: 14)),
                  Text(
                    c.isThinking.value
                        ? (c.agentRound.value > 1
                            ? 'Langkah ${c.agentRound.value} · '
                                '${c.agentActivity.isEmpty ? 'bekerja…' : c.agentActivity.last}'
                            : 'Menganalisa workspace…')
                        : 'Konteks: ${c.contextPaths.length} file + file aktif',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(fontSize: 11),
                  ),
                ],
              ),
            ),
            if (c.isThinking.value)
              IconButton(
                tooltip: 'Hentikan agent',
                icon: Icon(Icons.stop_circle_rounded, size: 18, color: t.red),
                onPressed: c.stopAgent,
              ),
            Obx(() => Tooltip(
                  message: c.autoRunCommands.value
                      ? 'Agent boleh menjalankan perintah build/test otomatis'
                      : 'Perintah agent hanya diantrikan. Klik untuk izinkan '
                          'dijalankan otomatis.',
                  child: InkWell(
                    onTap: () =>
                        c.setAutoRunCommands(!c.autoRunCommands.value),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(
                          c.autoRunCommands.value
                              ? Icons.terminal_rounded
                              : Icons.terminal_outlined,
                          size: 15,
                          color:
                              c.autoRunCommands.value ? t.accent : t.faint,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Auto-run',
                          style: t.small.copyWith(
                            fontSize: 10.5,
                            color:
                                c.autoRunCommands.value ? t.accent : t.faint,
                            fontWeight: c.autoRunCommands.value
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ]),
                    ),
                  ),
                )),
            IconButton(
              tooltip: 'Sesi baru',
              icon: Icon(Icons.restart_alt_rounded, size: 18, color: t.muted),
              onPressed: c.isThinking.value ? null : c.resetConversation,
            ),
          ]),
        ),
        Container(height: 0.5, color: t.hairline),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (note) {
              final metrics = note.metrics;
              final shouldShow =
                  metrics.maxScrollExtent - metrics.pixels > 240;
              if (shouldShow != _showJumpToBottom) {
                setState(() => _showJumpToBottom = shouldShow);
              }
              return false;
            },
            child: Stack(children: [
              ListView.builder(
                controller: _chatScroll,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                itemCount: messageCount + extraCount,
                itemBuilder: (_, index) => itemAt(index),
              ),
              if (_showJumpToBottom)
                Positioned(
                  right: 12,
                  bottom: 8,
                  child: Material(
                    color: t.accent,
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        setState(() => _showJumpToBottom = false);
                        _scrollChatToEnd(force: true);
                      },
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.arrow_downward_rounded,
                            size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        _composer(context),
      ]),
    );
  }

  Widget _messageBubble(BuildContext context, WorkspaceMessage message) {
    final t = AppTokens.of(context);
    if (message.role == 'system') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: t.fill.withValues(alpha: t.isDark ? 0.5 : 0.6),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, size: 14, color: t.muted),
            const SizedBox(width: 7),
            Expanded(
              child: Text(message.text,
                  style: t.small.copyWith(fontSize: 11.5, height: 1.45)),
            ),
          ]),
        ),
      );
    }
    final isUser = message.role == 'user';
    if (isUser) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(48, 14, 16, 4),
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.of(context).size.width * 0.8),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: t.isDark ? const Color(0xFF1E1E21) : const Color(0xFFF0F0F2),
                borderRadius: BorderRadius.circular(20),
              ),
              child: SelectableText(message.text,
                  style: GoogleFonts.inter(
                      fontSize: 15.5, height: 1.45, color: t.text)),
            ),
          ),
        ),
      );
    }
    final parts = splitThoughtTags(
      stripAgentPatches(
          stripAgentFileBlocks(stripAgentToolCalls(message.text))),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (message.isError)
          Row(children: [
            Icon(Icons.error_outline_rounded, size: 15, color: t.red),
            const SizedBox(width: 6),
            Text('Gagal', style: t.small.copyWith(color: t.red)),
          ]),
        if (message.isError)
          const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (parts.hasThought)
              ThoughtDisclosure(
                thought: parts.thought,
                styleSheet: ChatBubble.answerStyle(context),
              ),
            if (parts.answer.trim().isNotEmpty)
              MarkdownBody(
                data: unwrapUrlCode(parts.answer.trim()),
                selectable: true,
                styleSheet: ChatBubble.answerStyle(context),
                extensionSet: piercingExtensionSet,
                onTapLink: (text, href, title) => openChatLink(context, href),
                builders: {
                  'pre': CodeBlockBuilder(t.isDark),
                  'math': MathInlineBuilder(),
                },
              ),
          ]),
        ),
        const SizedBox(height: 2),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => c.copyMessage(message),
            icon: Icon(Icons.copy_rounded, size: 13, color: t.faint),
            label: Text('Salin',
                style: TextStyle(fontSize: 11, color: t.faint)),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
      ]),
    );
  }

  Widget _streamingBubble(BuildContext context) {
    final t = AppTokens.of(context);
    final isDark = t.isDark;
    return Obx(() {
      final live = c.streamingReply.value;
      final parts = splitThoughtTags(live);
      final answer = stripAgentFileBlocks(
              stripAgentPatches(stripAgentToolCalls(parts.answer)))
          .trimLeft();
      final activity = c.agentActivity.toList();
      final round = c.agentRound.value;
      final waiting = answer.isEmpty && !parts.hasThought;
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (activity.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in activity)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Icon(Icons.chevron_right_rounded,
                                size: 13, color: t.accent.withValues(alpha: 0.8)),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text(
                              line,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.small.copyWith(
                                fontSize: 11.5,
                                fontFamily: 'monospace',
                                color: t.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (parts.hasThought)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              child: ThoughtDisclosure(
                thought: parts.thought,
                isThinking: parts.isThinking,
                styleSheet: ChatBubble.answerStyle(context),
              ),
            ),
          if (waiting)
            Row(children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: t.accent),
              ),
              const SizedBox(width: 8),
              Text(
                round > 1
                    ? 'Langkah $round · agent masih bekerja…'
                    : 'Membaca file & menyusun jawaban…',
                style: t.small,
              ),
            ])
          else if (answer.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: MarkdownBody(
                data: unwrapUrlCode(answer),
                selectable: true,
                styleSheet: ChatBubble.answerStyle(context),
                extensionSet: piercingExtensionSet,
                onTapLink: (text, href, title) => openChatLink(context, href),
                builders: {
                  'pre': CodeBlockBuilder(isDark),
                  'math': MathInlineBuilder(),
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Opacity(
                opacity: 0.75,
                child: Text('▍',
                    style: t.body.copyWith(
                      fontSize: 18, height: 1, color: t.accent)),
              ),
            ),
          ],
        ]),
      );
    });
  }

  Widget _pendingEditsCard(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: t.accent.withValues(alpha: t.isDark ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.accent.withValues(alpha: 0.35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.edit_note_rounded, size: 18, color: t.accent),
          const SizedBox(width: 6),
          Expanded(
            child: Text('Usulan perubahan (${c.pendingEdits.length})',
                style: t.bodyStrong.copyWith(fontSize: 13)),
          ),
        ]),
        const SizedBox(height: 8),
        for (final edit in c.pendingEdits) _editRow(context, edit),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: PillButton(
              label: 'Terapkan semua',
              icon: Icons.check_rounded,
              primary: true,
              onPressed: c.applyEdits,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: PillButton(
              label: 'Batal',
              destructive: true,
              onPressed: c.discardEdits,
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          'File asli dibackup ke .piercingblow/backups sebelum ditimpa.',
          style: t.small.copyWith(fontSize: 10.5, color: t.faint),
        ),
      ]),
    );
  }

  Widget _editRow(BuildContext context, WorkspaceEdit edit) {
    final t = AppTokens.of(context);
    final expanded = _expandedEdits.contains(edit.path);
    return Column(children: [
      InkWell(
        onTap: () => setState(() {
          if (expanded) {
            _expandedEdits.remove(edit.path);
          } else {
            _expandedEdits.add(edit.path);
          }
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Icon(expanded
                ? Icons.keyboard_arrow_down_rounded
                : Icons.keyboard_arrow_right_rounded,
                size: 16, color: t.muted),
            Expanded(
              child: Text(edit.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.mono.copyWith(fontSize: 11.5)),
            ),
            if (edit.isNew)
              AppTag('baru')
            else ...[
              Text('+${edit.added}',
                  style: t.small.copyWith(fontSize: 10.5, color: t.green)),
              const SizedBox(width: 4),
              Text('-${edit.removed}',
                  style: t.small.copyWith(fontSize: 10.5, color: t.red)),
            ],
          ]),
        ),
      ),
      if (expanded)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: CodeBlock(
            code: edit.content.length > 20000
                ? '${edit.content.substring(0, 20000)}\n… (dipotong)'
                : edit.content,
            language: edit.language,
            isDark: t.isDark,
          ),
        ),
    ]);
  }

  Widget _suggestedCommandsCard(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.fill.withValues(alpha: t.isDark ? 0.4 : 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Perintah dari AI', style: t.label.copyWith(fontSize: 11)),
        const SizedBox(height: 6),
        for (final command in c.suggestedCommands)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Expanded(
                child: SelectableText(command,
                    style: t.mono.copyWith(fontSize: 11.5)),
              ),
              IconButton(
                tooltip: 'Jalankan',
                icon: Icon(Icons.play_arrow_rounded,
                    size: 16, color: t.accent),
                onPressed: () {
                  setState(() => _terminalOpen = true);
                  c.runCommand(command);
                },
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints:
                    const BoxConstraints(minWidth: 26, minHeight: 26),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _planCard(BuildContext context) {
    final t = AppTokens.of(context);
    final plan = <AgentPlanStep>[...c.agentPlan];
    if (plan.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.accent.withValues(alpha: t.isDark ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.accent.withValues(alpha: 0.30)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.checklist_rounded, size: 16, color: t.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Rencana agent',
                    style: t.bodyStrong.copyWith(fontSize: 13)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: t.accent.withValues(alpha: t.isDark ? 0.20 : 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text('${plan.where((s) => s.isDone).length}/${plan.length} selesai',
                    style: t.small.copyWith(
                        fontSize: 10.5, color: t.accent, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final step in plan) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Icon(
                    step.isDone
                        ? Icons.check_circle_rounded
                        : (step.status == AgentPlanStatus.inProgress
                            ? Icons.autorenew_rounded
                            : Icons.circle_outlined),
                    size: 14,
                    color: step.isDone
                        ? t.green
                        : (step.status == AgentPlanStatus.inProgress
                            ? t.accent
                            : t.faint),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      step.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.small.copyWith(
                        fontSize: 12,
                        color: step.isDone ? t.muted : t.text,
                        fontWeight: step.status == AgentPlanStatus.inProgress
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
          ],
        ],
      ),
    );
  }

  Widget _composer(BuildContext context) {
    final t = AppTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.hairline, width: 0.5)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            PillButton(
              label: 'Analisa',
              icon: Icons.insights_rounded,
              onPressed: c.isThinking.value ? null : c.analyzeProject,
            ),
            const SizedBox(width: 5),
            PillButton(
              label: 'Perbaiki file',
              onPressed: c.isThinking.value ? null : c.fixActive,
            ),
            const SizedBox(width: 5),
            PillButton(
              label: 'Review',
              onPressed: c.isThinking.value ? null : c.reviewActive,
            ),
            if (c.lastCommand.value != null &&
                !c.lastCommand.value!.ok) ...[
              const SizedBox(width: 5),
              PillButton(
                label: 'Fix build',
                onPressed: c.isThinking.value ? null : c.fixBuildErrors,
              ),
            ],
          ]),
        ),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: c.chatInput,
              focusNode: _composerFocus,
              minLines: 1,
              maxLines: 5,
              style: t.body.copyWith(fontSize: 13.5),
              decoration: appInputDecoration(
                context,
                hint: 'Minta AI memperbaiki kode… (@file.dart atau @folders ikut jadi konteks)',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: c.isThinking.value ? t.accent.withValues(alpha: 0.4) : t.accent,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: c.isThinking.value ? null : c.send,
              child: const SizedBox(
                width: 44,
                height: 44,
                child:
                    Icon(Icons.arrow_upward_rounded, color: Colors.white, size: 20),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          'Enter mengirim · Shift+Enter baris baru · perubahan file tidak '
          'pernah otomatis tanpa persetujuan.',
          style: t.small.copyWith(fontSize: 10, color: t.faint),
        ),
      ]),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  Future<void> _showNewFileSheet(BuildContext context) async {
    final field = TextEditingController();
    final path = await showAppSheet<String>(
      context,
      title: 'File baru',
      subtitle: 'Path relatif dari root project',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: field,
            autofocus: true,
            textInputAction: TextInputAction.done,
            style: AppTokens.of(ctx).body,
            decoration: appInputDecoration(ctx, hint: 'lib/fitur_baru.dart'),
            onSubmitted: (value) => Navigator.pop(ctx, value),
          ),
          const SizedBox(height: 14),
          PrimaryButton(
            label: 'Buat file',
            onPressed: () => Navigator.pop(ctx, field.text),
          ),
        ],
      ),
    );
    if (path != null && path.trim().isNotEmpty) {
      await c.createFile(path);
    }
  }

  Future<void> _confirmDeleteActive(BuildContext context) async {
    final path = c.activePath.value;
    if (path == null) return;
    final ok = await confirmSheet(
      context,
      title: 'Hapus file?',
      message: '$path akan dihapus dari disk. Tindakan ini tidak bisa '
          'dibatalkan (backup hanya dibuat saat menimpa file).',
      confirmLabel: 'Hapus',
      destructive: true,
    );
    if (ok) await c.deleteFile(path);
  }

  String _folderName(String path) {
    final parts = path
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.trim().isNotEmpty)
        .toList();
    return parts.isEmpty ? path : parts.last;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  IconData _fileIcon(WorkspaceFile file) {
    final ext = file.extension;
    if (['png', 'jpg', 'jpeg', 'gif', 'webp', 'ico', 'svg'].contains(ext)) {
      return Icons.image_outlined;
    }
    if (['json', 'yaml', 'yml', 'toml', 'xml', 'ini', 'env', 'plist']
        .contains(ext)) {
      return Icons.data_object_rounded;
    }
    if (['md', 'markdown', 'txt', 'rst'].contains(ext)) {
      return Icons.article_outlined;
    }
    if (['dart', 'js', 'ts', 'tsx', 'jsx', 'py', 'go', 'rs', 'java', 'kt',
            'swift', 'c', 'h', 'cpp', 'hpp', 'cs', 'php', 'rb', 'sh', 'bat',
            'ps1']
        .contains(ext)) {
      return Icons.code_rounded;
    }
    if (['lock', 'gitignore', 'editorconfig'].contains(file.name)) {
      return Icons.lock_outline_rounded;
    }
    return Icons.insert_drive_file_outlined;
  }

  String _highlightLanguage(String ext) {
    const map = {
      'dart': 'dart',
      'js': 'javascript',
      'mjs': 'javascript',
      'cjs': 'javascript',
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
      'zsh': 'bash',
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
      'c++': 'cpp',
      'h': 'cpp',
      'hpp': 'cpp',
      'json': 'json',
      'xml': 'xml',
      'css': 'css',
      'php': 'php',
      'sql': 'sql',
      'toml': 'ini',
      'ini': 'ini',
      'conf': 'ini',
    };
    return map[ext] ?? ext;
  }
}

/// Gutter berisi line number ala VS Code untuk editor kode.
class _EditorLineNumbers extends StatelessWidget {
  const _EditorLineNumbers({
    required this.lineCount,
    required this.isDark,
    this.errorLines = const <int>{},
  });

  final int lineCount;
  final bool isDark;

  /// Nomor baris (1-based) yang bermasalah — ditampilkan merah.
  final Set<int> errorLines;

  @override
  Widget build(BuildContext context) {
    final errorColor = isDark ? const Color(0xFFFF453A) : const Color(0xFFE5342B);
    final muted = isDark ? const Color(0xFF8A8A8A) : const Color(0xFF8A8A8A);
    return Container(
      width: 46,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < lineCount; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 1.5),
              child: Text(
                '${i + 1}',
                style: GoogleFonts.firaCode(
                  fontSize: 12,
                  height: 1.55,
                  color: errorLines.contains(i + 1) ? errorColor : muted,
                  fontWeight:
                      errorLines.contains(i + 1) ? FontWeight.w700 : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}


/// Banner diagnosa sintaks di bawah editor / preview.
class _DiagnosticBanner extends StatelessWidget {
  const _DiagnosticBanner({required this.diagnostics});

  final List<Diagnostic> diagnostics;

  @override
  Widget build(BuildContext context) {
    if (diagnostics.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = AppTokens.of(context);
    final first = diagnostics.first;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF3A2E22) : const Color(0xFFFFF4E0),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: t.orange.withValues(alpha: 0.35), width: 0.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 15, color: t.orange),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${diagnostics.length} peringatan: baris ${first.line} — ${first.message}'
              '${diagnostics.length > 1 ? ' (+${diagnostics.length - 1} lainnya)' : ''}',
              style: t.small.copyWith(
                fontSize: 11.5,
                color: isDark ? const Color(0xFFE6C07B) : const Color(0xFF7A5200),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Node internal untuk menyusun folder tree dari daftar file rata.
class _TreeNode {
  _TreeNode(this.name, this.relPath);

  factory _TreeNode.root() => _TreeNode('', '');

  final String name;
  final String relPath;
  final Map<String, _TreeNode> dirs = <String, _TreeNode>{};
  final List<WorkspaceFile> files = <WorkspaceFile>[];
}

/// Satu baris yang ditampilkan di file pane (folder atau file).
class _TreeItem {
  const _TreeItem.folder(this.name, this.folderPath, this.depth, this.childCount)
      : file = null;

  _TreeItem.file(WorkspaceFile file, this.depth)
      : name = file.name,
        folderPath = null,
        childCount = 0,
        file = file;

  final String name;
  final String? folderPath;
  final int depth;
  final int childCount;
  final WorkspaceFile? file;
}
