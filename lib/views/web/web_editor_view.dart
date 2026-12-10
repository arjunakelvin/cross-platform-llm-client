import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controllers/code_workspace_controller.dart';
import '../../core/ui.dart';
import '../../core/web_style.dart';
import '../../models/web_project_model.dart';
import '../../widgets/web/highlighted_code_controller.dart';
import '../../widgets/web/live_preview.dart';
import '../../widgets/web/web_ui.dart';
import 'web_nav_intent.dart';

/// Isi file untuk pane [pane] di proyek [project]. File bawaan (html/css/js)
/// dibaca dari slot model; file tambahan dicari dari `project.files`.
String _fileContent(WebProjectModel? project, String pane) {
  if (project == null) return '';
  switch (pane) {
    case 'html':
      return project.html;
    case 'css':
      return project.css;
    case 'js':
      return project.js;
    default:
      for (final f in project.files) {
        if (f.name.toLowerCase() == pane.toLowerCase()) return f.code;
      }
      return '';
  }
}

/// Bahasa syntax highlighting untuk [pane] (file bawaan atau tambahan).
String _syntaxLang(String pane) {
  final lower = pane.toLowerCase();
  if (lower == 'html' || lower.endsWith('.html') || lower.endsWith('.htm')) {
    return 'html';
  }
  if (lower == 'css' || lower.endsWith('.css')) return 'css';
  if (lower == 'js' || lower.endsWith('.js') || lower.endsWith('.mjs')) {
    return 'js';
  }
  return 'text';
}

/// Tab Editor web: preview live + editor file (bawaan html/css/js + file
/// tambahan yang bisa ditambah/diganti nama/dihapus).
///
/// Tab ini hanya muncul di navigasi saat ada proyek dan `isEditorTabOpen`.
class WebEditorView extends StatelessWidget {
  const WebEditorView({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<CodeWorkspaceController>();
    return Obx(() {
      final project = controller.project.value;
      if (project == null || !project.hasCode) {
        return _EmptyEditor(controller: controller);
      }
      return _EditorBody(controller: controller, project: project);
    });
  }
}

class _EmptyEditor extends StatelessWidget {
  const _EmptyEditor({required this.controller});

  final CodeWorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    return WebPage(
      title: 'Web editor',
      subtitle:
          'Minta AI membuat halaman di chat, lalu tekan View pada kartu kode '
          'untuk membukanya di sini.',
      eyebrow: 'Editor',
      child: WebCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.code_rounded, size: 28),
            const SizedBox(height: WebSpace.md),
            Text('Belum ada proyek aktif', style: WebTokens.of(context).h2),
            const SizedBox(height: WebSpace.sm),
            Text(
              'Jawaban AI dengan blok ```html, ```css, atau ```js otomatis '
              'menampilkan tombol View. Kode yang kamu edit di sini ikut '
              'dikirim sebagai konteks pada pesan chat berikutnya.',
              style: WebTokens.of(context).bodyMuted,
            ),
            const SizedBox(height: WebSpace.xl),
            Row(
              children: [
                WebButton(
                  label: 'Buka Chat',
                  icon: Icons.chat_bubble_outline_rounded,
                  onPressed: () => WebNavIntent.go(1),
                ),
                const SizedBox(width: WebSpace.sm),
                if (controller.project.value != null)
                  WebButton(
                    label: 'Hapus proyek',
                    icon: Icons.delete_outline_rounded,
                    kind: WebButtonKind.danger,
                    onPressed: controller.clearProject,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EditorBody extends StatelessWidget {
  const _EditorBody({required this.controller, required this.project});

  final CodeWorkspaceController controller;
  final WebProjectModel project;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < WebBreakpoints.tablet;
      final padding = compact ? WebSpace.lg : WebSpace.xxl;
      return Padding(
        padding: EdgeInsets.fromLTRB(padding, padding, padding, WebSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _EditorHeader(controller: controller, project: project),
            const SizedBox(height: WebSpace.md),
            _PaneTabs(controller: controller),
            const SizedBox(height: WebSpace.md),
            Expanded(
              child: Obx(() {
                // Hentikan iframe saat tab lain aktif supaya script pengguna
                // tidak jalan di background (dan console tidak menumpuk).
                if (WebNavIntent.activeTab.value != WebNavIntent.editorTab) {
                  return _PausedPane(tokens: t);
                }
                final pane = controller.activePane.value;
                if (pane == 'preview') {
                  return _PreviewPane(controller: controller, tokens: t);
                }
                final showLines = controller.showLineNumbers.value;
                final project = controller.project.value;
                final isBuiltin =
                    pane == 'html' || pane == 'css' || pane == 'js';
                return _CodePane(
                  key: ValueKey('code-$pane'),
                  language: _syntaxLang(pane),
                  value: _fileContent(project, pane),
                  showLineNumbers: showLines,
                  onChanged: (text) {
                    if (isBuiltin) {
                      controller.updateCode(pane, text);
                    } else {
                      controller.updateFileCode(pane, text);
                    }
                  },
                );
              }),
            ),
          ],
        ),
      );
    });
  }
}

class _EditorHeader extends StatelessWidget {
  const _EditorHeader({required this.controller, required this.project});

  final CodeWorkspaceController controller;
  final WebProjectModel project;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.accentSoft,
            borderRadius: WebRadius.control,
          ),
          child: Icon(Icons.code_rounded, size: 19, color: t.accentText),
        ),
        const SizedBox(width: WebSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TitleField(
                value: project.title,
                onSubmitted: controller.setTitle,
              ),
              Text(
                '${project.files.length + 3} file · '
                '${project.html.length} HTML · ${project.css.length} CSS · '
                '${project.js.length} JS',
                style: t.tiny,
              ),
            ],
          ),
        ),
        const SizedBox(width: WebSpace.sm),
        WebButton(
          label: 'Salin halaman',
          icon: Icons.copy_rounded,
          kind: WebButtonKind.secondary,
          compact: true,
          onPressed: () {
            Clipboard.setData(
              ClipboardData(text: controller.previewDocument.value),
            );
            showToast('Disalin', 'Dokumen preview disalin ke clipboard.',
                tone: ToastTone.success);
          },
        ),
        const SizedBox(width: WebSpace.sm),
        WebIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Tutup tab Editor',
          tiny: true,
          onPressed: () {
            controller.closeTab();
            WebNavIntent.go(1);
          },
        ),
      ],
    );
  }
}

class _TitleField extends StatefulWidget {
  const _TitleField({required this.value, required this.onSubmitted});

  final String value;
  final ValueChanged<String> onSubmitted;

  @override
  State<_TitleField> createState() => _TitleFieldState();
}

class _TitleFieldState extends State<_TitleField> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);
  final FocusNode _focus = FocusNode();
  String _committed = '';

  @override
  void initState() {
    super.initState();
    _committed = widget.value;
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(covariant _TitleField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _committed && !_focus.hasFocus) {
      _committed = widget.value;
      _controller.text = widget.value;
    }
  }

  void _commit() {
    final next = _controller.text.trim();
    if (next.isEmpty || next == _committed) {
      _controller.text = _committed;
      return;
    }
    _committed = next;
    widget.onSubmitted(next);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return TextField(
      controller: _controller,
      focusNode: _focus,
      onSubmitted: (_) => _commit(),
      textInputAction: TextInputAction.done,
      maxLines: 1,
      style: t.title,
      decoration: const InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        hintText: 'Nama proyek',
      ),
    );
  }
}

class _PaneTabs extends StatelessWidget {
  const _PaneTabs({required this.controller});

  final CodeWorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final pane = controller.activePane.value;
      final project = controller.project.value;
      final files = project?.files ?? const <WebProjectFile>[];
      return Wrap(
        spacing: WebSpace.sm,
        runSpacing: WebSpace.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          WebFilterChip(
            label: 'Preview',
            icon: Icons.play_circle_outline_rounded,
            selected: pane == 'preview',
            onTap: () => controller.activePane.value = 'preview',
          ),
          WebFilterChip(
            label: 'index.html',
            icon: Icons.html_rounded,
            selected: pane == 'html',
            onTap: () => controller.activePane.value = 'html',
          ),
          WebFilterChip(
            label: 'styles.css',
            icon: Icons.brush_outlined,
            selected: pane == 'css',
            onTap: () => controller.activePane.value = 'css',
          ),
          WebFilterChip(
            label: 'app.js',
            icon: Icons.javascript_rounded,
            selected: pane == 'js',
            onTap: () => controller.activePane.value = 'js',
          ),
          for (final f in files)
            WebFilterChip(
              label: f.name,
              icon: Icons.insert_drive_file_outlined,
              selected: pane.toLowerCase() == f.name.toLowerCase(),
              onTap: () => controller.activePane.value = f.name,
            ),
          // Tambah file baru.
          WebIconButton(
            icon: Icons.add_rounded,
            tooltip: 'Tambah file',
            tiny: true,
            onPressed: () => _promptAddFile(context, controller),
          ),
          // Ganti nama file aktif (hanya file tambahan).
          if (pane != 'preview' && _isExtraFile(pane, files))
            WebIconButton(
              icon: Icons.edit_rounded,
              tooltip: 'Ganti nama file',
              tiny: true,
              onPressed: () => _promptRenameFile(context, controller, pane),
            ),
          // Hapus file aktif (hanya file tambahan).
          if (pane != 'preview' && _isExtraFile(pane, files))
            WebIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Hapus file',
              tiny: true,
              onPressed: () => controller.deleteFile(pane),
            ),
          if (pane != 'preview')
            WebFilterChip(
              label: 'Nomor baris',
              icon: Icons.format_list_numbered_rounded,
              selected: controller.showLineNumbers.value,
              onTap: () => controller.showLineNumbers.toggle(),
            ),
          if (pane == 'preview') ...[
            WebFilterChip(
              label: 'Console',
              icon: Icons.terminal_rounded,
              count: controller.consoleEntries.length,
              selected: controller.showConsole.value,
              onTap: () => controller.showConsole.toggle(),
            ),
            WebIconButton(
              icon: Icons.refresh_rounded,
              tooltip: 'Muat ulang preview',
              tiny: true,
              onPressed: () => controller.refreshPreview(immediate: true),
            ),
          ],
        ],
      );
    });
  }

  bool _isExtraFile(String pane, List<WebProjectFile> files) {
    final lower = pane.toLowerCase();
    return files.any((f) => f.name.toLowerCase() == lower);
  }

  Future<void> _promptAddFile(
      BuildContext context, CodeWorkspaceController controller) {
    final t = WebTokens.of(context);
    final controller2 = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Tambah file', style: t.title),
          content: TextField(
            controller: controller2,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) {
              Navigator.of(dialogContext).pop(v);
            },
            decoration: const InputDecoration(
              hintText: 'mis. about.html, theme.css, utils.js',
              isCollapsed: true,
              border: InputBorder.none,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            WebButton(
              label: 'Tambah',
              compact: true,
              onPressed: () => Navigator.of(dialogContext).pop(
                    controller2.text,
                  ),
            ),
          ],
        );
      },
    ).then((value) {
      if (value == null || value.trim().isEmpty) return;
      final name = controller.addFile(value);
      if (name == null) {
        showToast(
          'Nama file tidak valid',
          'Nama tidak boleh kosong, bentrok dengan file lain, atau nama file bawaan.',
          tone: ToastTone.warning,
        );
      }
    });
  }

  Future<void> _promptRenameFile(
      BuildContext context, CodeWorkspaceController controller, String oldName) {
    final t = WebTokens.of(context);
    final controller2 = TextEditingController(text: oldName);
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text('Ganti nama file', style: t.title),
          content: TextField(
            controller: controller2,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (v) {
              Navigator.of(dialogContext).pop(v);
            },
            decoration: const InputDecoration(
              isCollapsed: true,
              border: InputBorder.none,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            WebButton(
              label: 'Simpan',
              compact: true,
              onPressed: () => Navigator.of(dialogContext).pop(
                    controller2.text,
                  ),
            ),
          ],
        );
      },
    ).then((value) {
      if (value == null || value.trim().isEmpty) return;
      final newFile = controller.renameFile(oldName, value);
      if (newFile == null) {
        showToast(
          'Nama file tidak valid',
          'Nama tidak boleh kosong, bentrok dengan file lain, atau nama file bawaan.',
          tone: ToastTone.warning,
        );
      }
    });
  }
}

class _PreviewPane extends StatelessWidget {
  const _PreviewPane({required this.controller, required this.tokens});

  final CodeWorkspaceController controller;
  final WebTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final showConsole = controller.showConsole.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: WebRadius.card,
                border: Border.all(color: tokens.border),
              ),
              child: ClipRRect(
                borderRadius: WebRadius.card,
                child: LivePreviewFrame(
                  document: controller.previewDocument.value,
                  backgroundColor: Colors.white,
                  onConsole: controller.pushConsole,
                ),
              ),
            ),
          ),
          if (showConsole) ...[
            const SizedBox(height: WebSpace.md),
            _ConsolePanel(controller: controller),
          ],
        ],
      );
    });
  }
}

class _ConsolePanel extends StatelessWidget {
  const _ConsolePanel({required this.controller});

  final CodeWorkspaceController controller;

  static const Color _background = Color(0xFF070B12);
  static const Color _muted = Color(0xFF94A3B8);

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 156,
      decoration: BoxDecoration(
        color: _background,
        borderRadius: WebRadius.card,
        border: Border.all(color: const Color(0xFF1B2635)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 4),
            child: Row(
              children: [
                const Icon(Icons.terminal_rounded, size: 14, color: _muted),
                const SizedBox(width: 6),
                Text(
                  'Console',
                  style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _muted),
                ),
                const Spacer(),
                Obx(() => Text(
                      '${controller.consoleEntries.length} entri',
                      style: GoogleFonts.inter(fontSize: 11, color: _muted),
                    )),
                IconButton(
                  tooltip: 'Bersihkan console',
                  onPressed: controller.clearConsole,
                  icon: const Icon(Icons.delete_sweep_outlined,
                      size: 16, color: _muted),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
                IconButton(
                  tooltip: 'Sembunyikan console',
                  onPressed: () => controller.showConsole.value = false,
                  icon:
                      const Icon(Icons.close_rounded, size: 16, color: _muted),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          Expanded(
            child: Obx(() {
              final entries = controller.consoleEntries;
              if (entries.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'console.log(), console.error, dan error runtime dari '
                    'preview muncul di sini.',
                    style: GoogleFonts.firaCode(
                        fontSize: 11.5, color: _muted, height: 1.4),
                  ),
                );
              }
              return ListView.builder(
                reverse: true,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final entry = entries[entries.length - 1 - index];
                  final color = entry.isError
                      ? const Color(0xFFFF7B72)
                      : entry.isWarning
                          ? const Color(0xFFF2CC60)
                          : const Color(0xFFA5D6FF);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 46,
                          child: Text(
                            entry.level.toUpperCase(),
                            style: GoogleFonts.firaCode(
                                fontSize: 10,
                                color: color.withValues(alpha: 0.85),
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                        Expanded(
                          child: SelectableText(
                            entry.text,
                            style: GoogleFonts.firaCode(
                                fontSize: 11.5, color: color, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _PausedPane extends StatelessWidget {
  const _PausedPane({required this.tokens});

  final WebTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.surfaceAlt,
        borderRadius: WebRadius.card,
        border: Border.all(color: tokens.border),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(WebSpace.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pause_circle_outline_rounded,
                  size: 26, color: tokens.textFaint),
              const SizedBox(height: WebSpace.sm),
              Text('Preview dijeda saat tab lain aktif',
                  style: tokens.bodyMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _CodePane extends StatefulWidget {
  const _CodePane({
    super.key,
    required this.language,
    required this.value,
    required this.showLineNumbers,
    required this.onChanged,
  });

  final String language;
  final String value;
  final bool showLineNumbers;
  final ValueChanged<String> onChanged;

  @override
  State<_CodePane> createState() => _CodePaneState();
}

class _CodePaneState extends State<_CodePane> {
  static const double _fontSize = 12.5;
  static const double _lineHeight = 1.55;
  static const double _padding = 12;

  late final HighlightedCodeController _controller;
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final ScrollController _gutter = ScrollController();
  bool _programmatic = false;

  @override
  void initState() {
    super.initState();
    _controller = HighlightedCodeController(
      language: widget.language,
      text: widget.value,
    );
    _controller.addListener(_onChanged);
    _scroll.addListener(_syncGutter);
  }

  void _onChanged() {
    if (_programmatic) return;
    widget.onChanged(_controller.text);
  }

  void _syncGutter() {
    if (!_gutter.hasClients || !_scroll.hasClients) return;
    final max = _gutter.position.maxScrollExtent;
    _gutter.jumpTo(_scroll.offset.clamp(0.0, max).toDouble());
  }

  @override
  void didUpdateWidget(covariant _CodePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _controller.text && !_focus.hasFocus) {
      _programmatic = true;
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
      _programmatic = false;
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    _gutter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final background =
        t.isDark ? const Color(0xFF0A1018) : const Color(0xFFFAFBFC);
    final gutterColor =
        t.isDark ? const Color(0xFF0E1621) : const Color(0xFFF1F5F9);
    return Container(
      decoration: BoxDecoration(
        color: background,
        borderRadius: WebRadius.card,
        border: Border.all(color: t.border),
      ),
      child: ClipRRect(
        borderRadius: WebRadius.card,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showLineNumbers)
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: _controller,
                builder: (context, value, _) {
                  final lines = value.text.isEmpty
                      ? 1
                      : '\n'.allMatches(value.text).length + 1;
                  return Container(
                    width: 48,
                    color: gutterColor,
                    child: ListView.builder(
                      controller: _gutter,
                      physics: const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(
                          vertical: _padding, horizontal: 8),
                      itemExtent: _fontSize * _lineHeight,
                      itemCount: lines,
                      itemBuilder: (context, index) => Text(
                        '${index + 1}',
                        textAlign: TextAlign.right,
                        style: GoogleFonts.firaCode(
                          fontSize: 11,
                          height: _lineHeight,
                          color: t.textFaint,
                        ),
                      ),
                    ),
                  );
                },
              ),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                scrollController: _scroll,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                autocorrect: false,
                enableSuggestions: false,
                smartDashesType: SmartDashesType.disabled,
                smartQuotesType: SmartQuotesType.disabled,
                style: GoogleFonts.firaCode(
                  fontSize: _fontSize,
                  height: _lineHeight,
                  color: t.text,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.all(_padding),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
