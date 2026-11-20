import 'package:flutter_test/flutter_test.dart';
import 'package:privatelm/services/diff_tracker_service.dart';

void main() {
  group('DiffTrackerService', () {
    test('mencatat perubahan modified beserta hunk added/removed', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'lib/a.dart',
        changeType: DiffChangeType.modified,
        originalContent: 'a\nb\nc',
        updatedContent: 'a\nB\nc',
      );

      expect(tracker.pendingCount, 1);
      final change = tracker.changeFor('lib/a.dart')!;
      expect(change.changeType, DiffChangeType.modified);
      expect(change.pending, isTrue);

      final removed = change.hunks
          .where((h) => h.kind == DiffLineKind.removed)
          .map((h) => h.content)
          .toList();
      final added = change.hunks
          .where((h) => h.kind == DiffLineKind.added)
          .map((h) => h.content)
          .toList();
      final unchanged = change.hunks
          .where((h) => h.kind == DiffLineKind.unchanged)
          .map((h) => h.content)
          .toList();
      expect(removed, ['b']);
      expect(added, ['B']);
      expect(unchanged, containsAll(<String>['a', 'c']));
    });

    test('acceptChange menghapus status pending', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'lib/a.dart',
        changeType: DiffChangeType.modified,
        originalContent: 'x',
        updatedContent: 'y',
      );
      final id = tracker.changes.single.id;

      tracker.acceptChange(id);

      expect(tracker.pendingCount, 0);
      expect(tracker.changeById(id)!.pending, isFalse);
      expect(tracker.changeById(id)!.updatedContent, 'y');
    });

    test('rejectChange mengembalikan isi asli (modified)', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'lib/a.dart',
        changeType: DiffChangeType.modified,
        originalContent: 'lama',
        updatedContent: 'baru',
      );
      final id = tracker.changes.single.id;

      tracker.rejectChange(id);

      final change = tracker.changeById(id)!;
      expect(change.updatedContent, 'lama');
      expect(change.pending, isFalse);
      expect(
        change.hunks.every((h) => h.kind == DiffLineKind.unchanged),
        isTrue,
      );
    });

    test('created: semua baris added, reject mengosongkan file', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'lib/baru.dart',
        changeType: DiffChangeType.created,
        originalContent: '',
        updatedContent: 'a\nb',
      );
      final id = tracker.changes.single.id;
      expect(
        tracker.changeById(id)!.hunks.every(
              (h) => h.kind == DiffLineKind.added,
            ),
        isTrue,
      );

      tracker.rejectChange(id);
      expect(tracker.changeById(id)!.updatedContent, isEmpty);
    });

    test('deleted: reject memulihkan isi asli', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'lib/hapus.dart',
        changeType: DiffChangeType.deleted,
        originalContent: 'isi\nasli',
        updatedContent: '',
      );
      final id = tracker.changes.single.id;
      expect(
        tracker.changeById(id)!.hunks.every(
              (h) => h.kind == DiffLineKind.removed,
            ),
        isTrue,
      );

      tracker.rejectChange(id);
      expect(tracker.changeById(id)!.updatedContent, 'isi\nasli');
    });

    test('perubahan baru pada file yang sama menandai yang lama selesai', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'lib/a.dart',
        changeType: DiffChangeType.modified,
        originalContent: 'a',
        updatedContent: 'b',
      );
      tracker.recordChange(
        filePath: 'lib/a.dart',
        changeType: DiffChangeType.modified,
        originalContent: 'b',
        updatedContent: 'c',
      );

      expect(tracker.changes, hasLength(2));
      expect(tracker.changes.first.pending, isFalse);
      expect(tracker.changeFor('lib/a.dart')!.pending, isTrue);
      expect(tracker.pendingCount, 1);
    });

    test('clear membuang semua catatan', () {
      final tracker = DiffTrackerService();
      tracker.recordChange(
        filePath: 'a.txt',
        changeType: DiffChangeType.created,
        originalContent: '',
        updatedContent: 'x',
      );
      tracker.clear();
      expect(tracker.changes, isEmpty);
      expect(tracker.pendingCount, 0);
    });
  });
}
