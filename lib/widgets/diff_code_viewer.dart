/// Viewer diff kode (unified) untuk perubahan yang dilakukan agent.
///
/// Menampilkan:
/// - baris dihapus: latar merah transparan, tanda `-`, nomor baris lama;
/// - baris ditambah / menggantikan: latar hijau transparan, tanda `+`,
///   nomor baris baru;
/// - floating action bar: Accept (Ctrl+Enter), Reject / Undo, ringkasan
///   `+n` / `-n`.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/ui.dart';
import '../services/diff_tracker_service.dart';

class DiffCodeViewer extends StatelessWidget {
  const DiffCodeViewer({
    super.key,
    required this.change,
    required this.onAccept,
    required this.onReject,
    this.maxHeight = 300,
    this.title,
  });

  final FileChangeRecord change;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final double maxHeight;

  /// Judul opsional (default: path file).
  final String? title;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final added = change.hunks
        .where((h) => h.kind == DiffLineKind.added)
        .length;
    final removed = change.hunks
        .where((h) => h.kind == DiffLineKind.removed)
        .length;
    final label = switch (change.changeType) {
      DiffChangeType.created => 'file baru',
      DiffChangeType.deleted => 'dihapus',
      DiffChangeType.modified => 'diubah',
    };

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            onAccept,
        const SingleActivator(LogicalKeyboardKey.escape): onReject,
      },
      child: Focus(
        autofocus: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          decoration: BoxDecoration(
            color: t.isDark ? const Color(0xFF151517) : t.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.accent.withValues(alpha: 0.35)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _actionBar(context, t, label, added, removed),
              Container(height: 0.5, color: t.hairline),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxHeight),
                child: Scrollbar(
                  child: SingleChildScrollView(
                    primary: false,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      primary: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final hunk in change.hunks)
                            _diffLine(context, t, hunk),
                          if (change.hunks.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text('Tidak ada perbedaan baris.',
                                  style: t.small.copyWith(color: t.faint)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionBar(
    BuildContext context,
    AppTokens t,
    String label,
    int added,
    int removed,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(
        children: [
          Icon(Icons.difference_rounded, size: 16, color: t.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              title ?? change.filePath,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.mono.copyWith(fontSize: 11.5, color: t.text),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: t.accent.withValues(alpha: t.isDark ? 0.18 : 0.10),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(label,
                style: t.small.copyWith(fontSize: 9.5, color: t.accent)),
          ),
          const SizedBox(width: 8),
          Text('+$added',
              style: t.mono.copyWith(fontSize: 10.5, color: t.green)),
          const SizedBox(width: 4),
          Text('-$removed',
              style: t.mono.copyWith(fontSize: 10.5, color: t.red)),
          const Spacer(),
          _MiniButton(
            label: 'Reject',
            icon: Icons.undo_rounded,
            color: t.red,
            onPressed: onReject,
            tooltip: 'Kembalikan file (Esc)',
          ),
          const SizedBox(width: 6),
          _MiniButton(
            label: 'Accept',
            icon: Icons.check_rounded,
            color: t.green,
            filled: true,
            onPressed: onAccept,
            tooltip: 'Pertahankan perubahan (Ctrl+Enter)',
          ),
        ],
      ),
    );
  }

  Widget _diffLine(BuildContext context, AppTokens t, DiffHunk hunk) {
    final isAdded = hunk.kind == DiffLineKind.added;
    final isRemoved = hunk.kind == DiffLineKind.removed;
    final background = isAdded
        ? t.green.withValues(alpha: t.isDark ? 0.16 : 0.12)
        : isRemoved
            ? t.red.withValues(alpha: t.isDark ? 0.16 : 0.10)
            : Colors.transparent;
    final sign = isAdded ? '+' : (isRemoved ? '-' : ' ');
    final number = isAdded
        ? (hunk.newLineNumber?.toString() ?? '')
        : (hunk.oldLineNumber?.toString() ?? '');
    return Container(
      color: background,
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 42,
            child: Text(
              number,
              textAlign: TextAlign.right,
              style: t.mono.copyWith(fontSize: 10.5, color: t.faint),
            ),
          ),
          SizedBox(
            width: 20,
            child: Text(
              sign,
              textAlign: TextAlign.center,
              style: t.mono.copyWith(
                fontSize: 11,
                color: isAdded ? t.green : (isRemoved ? t.red : t.faint),
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              hunk.content.isEmpty ? ' ' : hunk.content,
              style: t.mono.copyWith(
                fontSize: 11.5,
                color: isAdded || isRemoved ? t.text : t.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.onPressed,
    this.filled = false,
    this.tooltip = '',
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onPressed;
  final bool filled;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final child = InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: filled ? color.withValues(alpha: 0.18) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: t.small.copyWith(
                  fontSize: 10.5, color: color, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
    if (tooltip.isEmpty) return child;
    return Tooltip(message: tooltip, child: child);
  }
}
