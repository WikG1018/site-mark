import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/domain/capture_filter.dart';
import 'package:sitemark/domain/capture_list_query.dart';
import 'package:sitemark/features/capture/capture_filter_sheet.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/shared/ui/adaptive_page_scaffold.dart';

void main() {
  testWidgets(
    'all filter actions and the last page item clear three-button navigation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 48);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: [AppStrings.delegate],
          home: AdaptivePageScaffold(
            title: 'Settings',
            body: Column(
              children: [
                SizedBox(height: 1200),
                SizedBox(key: Key('end'), height: 48),
              ],
            ),
          ),
        ),
      );
      await tester.fling(find.byType(ListView), const Offset(0, -960), 1400);
      await tester.pumpAndSettle();
      final last = tester.getBottomRight(find.byKey(const Key('end'))).dy;
      final result = showCaptureFilterSheet(
        context: tester.element(find.byType(Scaffold)),
        initial: const CaptureFilter(),
        projects: const [],
        options: const CaptureDateOptions(),
        optionsLoader: (_) async => const CaptureDateOptions(),
      );
      await tester.pumpAndSettle();
      for (final key in ['filter-apply', 'filter-cancel', 'filter-reset']) {
        final rect = tester.getRect(find.byKey(Key(key)));
        expect(rect.bottom, lessThanOrEqualTo(752), reason: key);
        expect(rect.height, greaterThanOrEqualTo(48));
      }
      await tester.tap(find.byKey(const Key('filter-cancel')));
      await tester.pumpAndSettle();
      expect(await result, isNull);
      expect(last, lessThanOrEqualTo(752));
    },
  );
}
