import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/data/capture_query_repository.dart';
import 'package:sitemark/features/capture/capture_selection_controller.dart';

void main() {
  test(
    'reading selection reuses one immutable snapshot until the next edit',
    () {
      final selection = CaptureSelectionController();
      addTearDown(selection.dispose);
      selection.selectAll(List.generate(10000, (index) => 'id-$index'));
      final previous = selection.selectedIds;
      expect(identical(previous, selection.selectedIds), isTrue);
      expect(() => previous.clear(), throwsUnsupportedError);
      selection.toggle('id-0');
      expect(previous.length, 10000);
      expect(selection.selectedIds.length, 9999);
      selection.exit();
      expect(selection.selectedIds, isEmpty);
    },
  );

  test('filter change clears hidden selections', () {
    final controller = CaptureSelectionController()..enter();
    controller.toggle('a');
    controller.toggle('b');
    controller.clearForFilterChange();
    expect(controller.selectedIds, isEmpty);
    expect(controller.editing, isTrue);
  });

  test('select all replaces selection with visible eligible IDs', () {
    final controller = CaptureSelectionController()..enter();
    controller.selectAll(['a', 'c']);
    expect(controller.selectedIds, {'a', 'c'});
  });

  test('toggle all selects then deselects the same eligible IDs', () {
    final controller = CaptureSelectionController()..enter();

    controller.toggleAll(['a', 'b']);
    expect(controller.selectedIds, {'a', 'b'});
    expect(controller.allSelected(['a', 'b']), isTrue);

    controller.toggleAll(['a', 'b']);
    expect(controller.selectedIds, isEmpty);
    expect(controller.allSelected(['a', 'b']), isFalse);
  });

  test('an empty eligible set is never considered fully selected', () {
    final controller = CaptureSelectionController()..enter();
    expect(controller.allSelected(const []), isFalse);
  });

  test(
    'enter with selection enters editing and selects the ID in one step',
    () {
      final controller = CaptureSelectionController();
      expect(controller.editing, isFalse);

      controller.enterWithSelection('a');

      expect(controller.editing, isTrue);
      expect(controller.selectedIds, {'a'});
    },
  );

  test('enter with selection while editing keeps the existing selection', () {
    final controller = CaptureSelectionController()..enter();
    controller.toggle('a');

    controller.enterWithSelection('b');

    expect(controller.selectedIds, {'a', 'b'});
  });

  test('replaceAll owns query-wide IDs and their readiness qualification', () {
    final controller = CaptureSelectionController()..enter();

    controller.replaceAll(
      List.generate(120, (index) => 'id-$index'),
      allReady: false,
    );

    expect(controller.selectedIds, hasLength(120));
    expect(controller.allSelectedReady, isFalse);

    controller.toggleAllSnapshot(
      const CaptureSelectionSnapshot(ids: {}, allReady: false),
    );
    expect(controller.selectedIds, isEmpty);
    expect(controller.allSelectedReady, isFalse);
  });

  test('individual changes invalidate a previously ready qualification', () {
    final controller = CaptureSelectionController()..enter();
    controller.replaceAll(const ['a', 'b'], allReady: true);
    expect(controller.allSelectedReady, isTrue);

    controller.toggle('b');

    expect(controller.selectedIds, {'a'});
    expect(controller.allSelectedReady, isFalse);
  });
}
