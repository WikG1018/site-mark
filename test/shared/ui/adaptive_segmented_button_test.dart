import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/shared/ui/adaptive_segmented_button.dart';

void main() {
  for (final reduce in [true, false]) {
    testWidgets(
      'horizontal selection slides with stable bounds (reduce=$reduce)',
      (tester) async {
        var selected = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduce),
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 320,
                    child: StatefulBuilder(
                      builder: (_, setState) => AdaptiveSegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('成片')),
                          ButtonSegment(value: 1, label: Text('原图')),
                        ],
                        selected: {selected},
                        onSelectionChanged: (v) =>
                            setState(() => selected = v.single),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final thumb = find.byKey(const Key('segment-highlight'));
        expect(find.byKey(const Key('glass-lens-fill')), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        final start = tester.getRect(thumb);
        final labels = [find.text('成片'), find.text('原图')];
        final centers = labels.map((l) => tester.getCenter(l).dx).toList();
        await tester.tap(find.text('原图'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final middle = tester.getRect(thumb);
        await tester.pumpAndSettle();
        final end = tester.getRect(thumb);
        expect(
          labels.map((l) => tester.getCenter(l).dx),
          centers,
          reason: 'Only the lens moves, never the labels.',
        );
        expect(start.size, end.size);
        expect(end.left - start.left, closeTo(157, .1));
        if (reduce) {
          expect(middle, end);
        } else {
          expect(middle.left, inExclusiveRange(start.left, end.left));
        }
      },
    );
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'segmented choices fit narrow screens and large text on $platform',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        try {
          tester.view.physicalSize = const Size(320, 800);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          var selected = 'auto';
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(36),
                  child: StatefulBuilder(
                    builder: (context, setState) =>
                        AdaptiveSegmentedButton<String>(
                          segments: const [
                            ButtonSegment(
                              value: 'auto',
                              label: Text('Automatic'),
                            ),
                            ButtonSegment(
                              value: 'official',
                              label: Text('Official only'),
                            ),
                            ButtonSegment(
                              value: 'mirror',
                              label: Text('Mirror first'),
                            ),
                          ],
                          selected: {selected},
                          onSelectionChanged: (value) =>
                              setState(() => selected = value.single),
                        ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (platform == TargetPlatform.android) {
            expect(find.byType(ListTile), findsNWidgets(3));
            expect(find.byIcon(Icons.check_rounded), findsOneWidget);
            expect(tester.getSize(find.byType(ListTile).first).width, 248);
          }
          for (final label in ['Automatic', 'Official only', 'Mirror first']) {
            final rect = tester.getRect(find.text(label));
            expect(rect.left, greaterThanOrEqualTo(36));
            expect(rect.right, lessThanOrEqualTo(284));
          }
          await tester.tap(find.text('Official only'));
          await tester.pumpAndSettle();
          expect(selected, 'official');
          expect(tester.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }
}
