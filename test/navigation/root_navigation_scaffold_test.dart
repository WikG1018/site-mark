import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/data/app_database.dart';
import 'package:sitemark/features/capture/all_captures_screen.dart';
import 'package:sitemark/features/projects/project_detail_screen.dart';
import 'package:sitemark/features/projects/project_list_screen.dart';
import 'package:sitemark/features/settings/global_settings_screen.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/navigation/root_chrome_controller.dart';
import 'package:sitemark/navigation/root_navigation_dock.dart';
import 'package:sitemark/navigation/root_navigation_scaffold.dart';

void main() {
  late AppDatabase database;
  late ProviderContainer container;

  setUp(() async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    await database.createProject(id: 'project-1', name: 'Project 1');
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(database)],
    );
  });

  Future<GoRouter> pumpRouter(WidgetTester tester) async {
    final router = container.read(routerProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          routerConfig: router,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(AppMotion.pageTransition);
    await tester.pump();
    return router;
  }

  Future<void> runWithRouter(
    WidgetTester tester,
    Future<void> Function(GoRouter router) body,
  ) async {
    GoRouter? router;
    try {
      router = await pumpRouter(tester);
      await body(router);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      container.dispose();
      // Drift schedules a zero-duration cleanup timer when the last watched
      // query is cancelled. Flush it before Flutter checks test invariants.
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(database.close);
    }
  }

  testWidgets('real shell preserves the moving lens when the FAB changes', (
    tester,
  ) async {
    await runWithRouter(tester, (_) async {
      final dock = find.byType(RootNavigationDock);
      final lens = find.byKey(const Key('root-dock-glass-indicator'));
      final state = tester.state(dock);
      for (final name in ['records', 'settings', 'projects']) {
        final before = tester.getCenter(lens).dx;
        final button = find.byKey(Key('root-destination-$name'));
        final target = tester.getCenter(button).dx;
        await tester.tap(button);
        await tester.pump();
        expect(tester.state(dock), same(state));
        expect(tester.getCenter(lens).dx, closeTo(before, .1));
        await tester.pump(const Duration(milliseconds: 100));
        final during = tester.getCenter(lens).dx;
        expect(
          during,
          inExclusiveRange(
            before < target ? before : target,
            before > target ? before : target,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.getCenter(lens).dx, closeTo(target, .1));
      }
    });
  });

  Widget buildBranchContainer(
    int currentIndex, {
    bool disableAnimations = false,
  }) => MaterialApp(
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(disableAnimations: disableAnimations),
      child: child!,
    ),
    home: RootBranchContainer(
      currentIndex: currentIndex,
      children: const [
        SizedBox(key: Key('indexed-branch-0')),
        SizedBox(key: Key('indexed-branch-1')),
        SizedBox(key: Key('indexed-branch-2')),
      ],
    ),
  );

  Offstage branchOffstage(WidgetTester tester, int index) =>
      tester.widget<Offstage>(
        find.byKey(Key('root-branch-offstage-$index'), skipOffstage: false),
      );

  FractionalTranslation branchTranslation(WidgetTester tester, int index) =>
      tester.widget<FractionalTranslation>(
        find.byKey(Key('root-branch-translation-$index'), skipOffstage: false),
      );

  /// Asserts the viewport [0, 1] is fully covered by the union of all visible
  /// branch page spans. Each visible page covers [translation.dx,
  /// translation.dx + 1] in screen-width fractions. A gap between adjacent
  /// pages (union does not contain [0, 1]) would show the scaffold background.
  void assertViewportCovered(WidgetTester tester, {required String label}) {
    final intervals = <(double, double)>[];
    for (var i = 0; i < 3; i++) {
      if (branchOffstage(tester, i).offstage) continue;
      final dx = branchTranslation(tester, i).translation.dx;
      intervals.add((dx, dx + 1));
    }
    intervals.sort((a, b) => a.$1.compareTo(b.$1));
    // Merge overlapping/adjacent intervals, then check for gaps inside [0, 1].
    var coverageStart = intervals.first.$1;
    var coverageEnd = intervals.first.$2;
    for (final (start, end) in intervals.skip(1)) {
      if (start > coverageEnd) {
        // Gap between [coverageEnd, start]. If it intersects [0, 1] and is
        // wider than a float-precision epsilon, fail.
        if (start > 0 && coverageEnd < 1) {
          final gapWidth = start - coverageEnd;
          if (gapWidth > 1e-9) {
            fail(
              '$label: viewport gap detected [$coverageEnd, $start] '
              '(width $gapWidth). Visible intervals: $intervals. '
              'The union must contain [0, 1].',
            );
          }
        }
      }
      if (end > coverageEnd) coverageEnd = end;
    }
    expect(
      coverageStart,
      lessThanOrEqualTo(0),
      reason: '$label: leftmost page must start at or before viewport left.',
    );
    expect(
      coverageEnd,
      greaterThanOrEqualTo(1),
      reason: '$label: rightmost page must end at or after viewport right.',
    );
  }

  void expectRecordsBranchOffstage(WidgetTester tester) {
    expect(find.byType(AllCapturesScreen, skipOffstage: false), findsOneWidget);
    expect(branchOffstage(tester, 1).offstage, isTrue);
  }

  Future<void> expectDirectionalBranchSwitch(
    WidgetTester tester, {
    required int fromIndex,
    required int toIndex,
  }) async {
    await runWithRouter(tester, (_) async {
      await tester.pumpWidget(buildBranchContainer(fromIndex));
      await tester.pumpWidget(buildBranchContainer(toIndex));
      // Emphasized curve front-loads motion; sample early while both pages
      // still share the viewport under a partial travel pan.
      await tester.pump(const Duration(milliseconds: 16));

      final direction = toIndex > fromIndex ? 1 : -1;
      final fromDx =
          branchTranslation(tester, fromIndex).translation.dx * direction;
      final toDx =
          branchTranslation(tester, toIndex).translation.dx * direction;

      // Source slides opposite the switch direction; destination enters with it.
      expect(fromDx, lessThan(0));
      expect(toDx, greaterThan(0));
      // Partial travel pan: translation is a fraction of one screen width.
      expect(fromDx.abs(), lessThanOrEqualTo(RootBranchContainer.branchTravel));
      expect(toDx, lessThanOrEqualTo(RootBranchContainer.branchTravel));
      // Outgoing and incoming stay edge-to-edge (one continuous take).
      // from = -travel * progress, to = travel * (1 - progress)
      // => |from| + |to| == branchTravel.
      expect(
        fromDx.abs() + toDx,
        closeTo(RootBranchContainer.branchTravel, 0.001),
      );

      await tester.pumpAndSettle();
      expect(branchOffstage(tester, fromIndex).offstage, isTrue);
      expect(branchOffstage(tester, toIndex).offstage, isFalse);
      expect(branchTranslation(tester, toIndex).translation, Offset.zero);
    });
  }

  // Regression: rapid dock switching (0→1→2) must not snap the intermediate
  // page back to center, and must not leave a background gap on the left.
  // Before the fix, _controller.forward(from: 0) reset the animation, causing
  // branch 1 to jump from its mid-slide offset to 0 before branch 2 began
  // entering; branch 0 was also offstaged immediately even though it still
  // covered the left half of the viewport, briefly exposing the scaffold
  // background. The interruptible animation continues each page from its
  // actual on-screen position and keeps on-screen pages visible until they
  // exit.
  testWidgets(
    'rapid dock switch keeps viewport covered and does not snap to center',
    (tester) async {
      await tester.pumpWidget(buildBranchContainer(0));
      await tester.pump();

      // Start 0→1 transition.
      await tester.pumpWidget(buildBranchContainer(1));
      await tester.pump(const Duration(milliseconds: 16));

      // Branch 1 is mid-slide; record its position.
      final midSlideDx = branchTranslation(tester, 1).translation.dx;
      expect(midSlideDx, greaterThan(0));
      expect(midSlideDx, lessThan(1));

      // Interrupt with 1→2 before the first animation finishes.
      await tester.pumpWidget(buildBranchContainer(2));
      expect(
        branchTranslation(tester, 1).translation.dx,
        closeTo(midSlideDx, 1e-6),
        reason: 'Retarget from the same easing sample that was just painted.',
      );
      await tester.pump(const Duration(milliseconds: 16));

      // Branch 1 (now the outgoing page) must NOT have snapped to 0.
      // It should be at or beyond its mid-slide position, sliding out.
      final interruptedDx = branchTranslation(tester, 1).translation.dx;
      expect(
        interruptedDx,
        lessThanOrEqualTo(midSlideDx),
        reason:
            'Branch 1 must continue sliding out from its mid-slide '
            'position, not snap back to center (0).',
      );

      // Branch 2 enters edge-to-edge with branch 1 (no background gap).
      // The interruptible animation starts branch 2 just outside branch 1's
      // current right edge, so both pages slide in unison. This means
      // branch 2 may start beyond one screen width (|dx| > 1) when branch 1
      // is still near the center — that is expected, not a bug.
      final branch2Dx = branchTranslation(tester, 2).translation.dx;
      expect(branch2Dx, greaterThan(0));
      expect(
        branch2Dx,
        closeTo(interruptedDx + RootBranchContainer.branchTravel, 1e-9),
        reason: 'Branch 2 must be edge-to-edge with branch 1 to avoid a gap.',
      );

      // Branch 0 (the old "from") must stay visible while still on-screen,
      // otherwise the left side of the viewport would show the scaffold
      // background through the gap branch 1 leaves behind.
      expect(
        branchOffstage(tester, 0).offstage,
        isFalse,
        reason:
            'Branch 0 must remain visible mid-interrupt to cover the '
            'viewport left side.',
      );
      final branch0Dx = branchTranslation(tester, 0).translation.dx;
      expect(
        branch0Dx,
        lessThanOrEqualTo(0),
        reason: 'Branch 0 should be on the left side, exiting.',
      );
      expect(
        branch0Dx,
        greaterThan(-1),
        reason: 'Branch 0 should still be partially on-screen.',
      );

      // Sample several frames across the second transition and assert the
      // viewport [0, 1] is fully covered by the union of visible pages.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 32));
        assertViewportCovered(tester, label: 'forward chain frame $i');
      }

      // Let the animation finish.
      await tester.pumpAndSettle();
      expect(branchOffstage(tester, 1).offstage, isTrue);
      expect(branchOffstage(tester, 2).offstage, isFalse);
      expect(branchTranslation(tester, 2).translation, Offset.zero);
    },
  );

  // Regression: reverse jump (0->2->1) must not send the old "from" page
  // (branch 0, on the left) across the screen to the right, and must not
  // leave any background gap. Two bugs were fixed here:
  //  1. The exit target for "other" on-screen pages used `-direction`, which
  //     for a reverse jump (direction = -1) became +1 — sending branch 0
  //     from its left-side exit position across the viewport into branch 1's
  //     entry path. Fixed by basing the exit direction on the page's current
  //     side (left page exits left, right page exits right).
  //  2. The incoming page (branch 1) started from the far edge (-1), but the
  //     outgoing page (branch 2) was still near the center (~+0.6), so the
  //     gap between them exceeded one screen width and the scaffold
  //     background flashed through. Fixed by starting the incoming page
  //     edge-to-edge with the outgoing page: currentPosition(outgoing) +
  //     direction.
  // The test asserts per-frame viewport coverage: the union of all visible
  // page spans [translation, translation+1] must always contain [0, 1].
  testWidgets(
    'reverse jump keeps viewport covered and does not cross the screen',
    (tester) async {
      await tester.pumpWidget(buildBranchContainer(0));
      await tester.pump();

      // Start 0→2 transition (skip branch 1).
      await tester.pumpWidget(buildBranchContainer(2));
      await tester.pump(const Duration(milliseconds: 16));

      // Branch 0 is exiting left; record its position.
      final branch0MidDx = branchTranslation(tester, 0).translation.dx;
      expect(
        branch0MidDx,
        lessThan(0),
        reason: 'Branch 0 should be on the left, exiting.',
      );

      // Interrupt with 2→1 (reverse direction) before the first animation
      // finishes.
      await tester.pumpWidget(buildBranchContainer(1));
      final layers = find
          .byWidgetPredicate(
            (w) =>
                w is Offstage &&
                !w.offstage &&
                [
                  for (var i = 0; i < 3; i++) Key('root-branch-offstage-$i'),
                ].contains(w.key),
          )
          .evaluate()
          .map((e) => e.widget.key)
          .toList();
      expect(layers, hasLength(3));
      expect(
        layers.indexOf(const Key('root-branch-offstage-1')),
        lessThan(layers.indexOf(const Key('root-branch-offstage-0'))),
        reason:
            'The new page cannot cover the still-visible old page at interruption.',
      );
      // Pump one frame so the new animation segment is sampled mid-flight
      // (direction assertions are only meaningful while pages are still
      // transitioning — after pumpAndSettle, exited pages are offstaged and
      // their translation resets to 0).
      await tester.pump(const Duration(milliseconds: 16));

      // Branch 0 must still be on the left and moving further left — NOT
      // crossing to the right side. The old exit-direction bug used
      // `-direction` which for a reverse jump became +1, sending branch 0
      // from its left-side exit across the screen to the right.
      final branch0InterruptDx = branchTranslation(tester, 0).translation.dx;
      expect(
        branch0InterruptDx,
        lessThanOrEqualTo(0),
        reason: 'Branch 0 must stay on the left side after reverse jump.',
      );
      expect(
        branch0InterruptDx,
        lessThanOrEqualTo(branch0MidDx),
        reason:
            'Branch 0 must continue exiting left, not reverse direction '
            'and cross the screen to the right.',
      );

      // Branch 2 (outgoing) exits right.
      final branch2Dx = branchTranslation(tester, 2).translation.dx;
      expect(
        branch2Dx,
        greaterThanOrEqualTo(0),
        reason: 'Branch 2 should be on the right, exiting.',
      );

      // Branch 1 (incoming) enters from the left, edge-to-edge with branch 2
      // so no background gap appears between them. The old bug started
      // branch 1 from the far edge (-1), but branch 2 was still near the
      // center (~+0.94), leaving a ~6% viewport gap that flashed the
      // scaffold background.
      final branch1Dx = branchTranslation(tester, 1).translation.dx;
      expect(
        branch1Dx,
        lessThanOrEqualTo(0),
        reason: 'Branch 1 should enter from the left.',
      );
      expect(
        branch1Dx,
        closeTo(branch2Dx - RootBranchContainer.branchTravel, 1e-9),
        reason: 'Branch 1 must be edge-to-edge with branch 2 to avoid a gap.',
      );

      // Sample several frames across the second transition and assert the
      // viewport [0, 1] is fully covered by the union of visible pages.
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 32));
        assertViewportCovered(tester, label: 'reverse jump frame $i');
      }

      // Let the animation finish.
      await tester.pumpAndSettle();
      expect(branchOffstage(tester, 0).offstage, isTrue);
      expect(branchOffstage(tester, 2).offstage, isTrue);
      expect(branchOffstage(tester, 1).offstage, isFalse);
      expect(branchTranslation(tester, 1).translation, Offset.zero);
    },
  );

  // Regression: rapid four-segment chain 0->1->2->0 must not expose
  // background. Two bugs were fixed here:
  //  1. When the target page (0) is already on-screen (mid-exit in _activeTweens)
  //     the old code only checked `widget.currentIndex == _fromIndex`, which
  //     missed cases where the target was an older "other" page (not the most
  //     recent _fromIndex). The incoming page was incorrectly repositioned to
  //     an edge-to-edge offset, causing a visible jump and gap.
  //  2. When an "other" page (branch 1) had slid left past the center (pos < 0)
  //     during the second segment, the old code used `pos < 0` to pick an exit
  //     direction and sent it further left, even though index 1 > 0 means it
  //     must exit right. That pulled branch 1 away from branch 2 and opened a
  //     gap in the right half of the viewport.
  testWidgets('four-segment rapid chain 0->1->2->0 keeps viewport covered', (
    tester,
  ) async {
    await tester.pumpWidget(buildBranchContainer(0));
    await tester.pump();

    // 0->1, let it progress partway.
    await tester.pumpWidget(buildBranchContainer(1));
    await tester.pump(const Duration(milliseconds: 48));

    // Interrupt with 1->2, let it progress to the point where branch 1 has
    // slid past center (pos < 0) — this is where the old direction bug
    // triggered.
    await tester.pumpWidget(buildBranchContainer(2));
    await tester.pump(const Duration(milliseconds: 120));

    // Sanity: branch 0 should still be visible on the left, branch 1 should
    // now be left of center but still on-screen.
    expect(branchOffstage(tester, 0).offstage, isFalse);
    expect(branchOffstage(tester, 1).offstage, isFalse);
    expect(branchTranslation(tester, 1).translation.dx, lessThan(0));

    // Interrupt with 2->0 (return to the first page).
    await tester.pumpWidget(buildBranchContainer(0));
    await tester.pump(const Duration(milliseconds: 16));

    // Branch 0 must NOT have jumped to an edge; it continues from its
    // current on-screen position.
    final branch0Dx = branchTranslation(tester, 0).translation.dx;
    expect(
      branch0Dx,
      lessThan(0),
      reason: 'Branch 0 should be entering from the left side.',
    );
    expect(
      branch0Dx,
      greaterThan(-1),
      reason:
          'Branch 0 must start from its actual mid-exit position, '
          'not be reset to the far edge (-1).',
    );

    // Branch 1 (index 1 > 0) must exit RIGHT, not left — even though its
    // current dx is negative. The old bug sent it left because pos<0.
    final branch1Dx = branchTranslation(tester, 1).translation.dx;
    expect(
      branch1Dx,
      greaterThanOrEqualTo(branch0Dx),
      reason: 'Branch 1 must be at or to the right of branch 0.',
    );

    // Sample frames across the final transition and assert viewport coverage.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 32));
      assertViewportCovered(tester, label: 'four-segment chain frame $i');
    }

    await tester.pumpAndSettle();
    expect(branchOffstage(tester, 1).offstage, isTrue);
    expect(branchOffstage(tester, 2).offstage, isTrue);
    expect(branchOffstage(tester, 0).offstage, isFalse);
    expect(branchTranslation(tester, 0).translation, Offset.zero);
  });

  // Regression: reverse-direction chain (2->1->0) must keep the viewport
  // covered symmetrically to the forward chain.
  testWidgets('reverse chain 2->1->0 keeps viewport covered', (tester) async {
    await tester.pumpWidget(buildBranchContainer(2));
    await tester.pump();

    // 2->1, let it progress partway.
    await tester.pumpWidget(buildBranchContainer(1));
    await tester.pump(const Duration(milliseconds: 16));

    // Interrupt with 1->0 before it settles.
    await tester.pumpWidget(buildBranchContainer(0));
    await tester.pump(const Duration(milliseconds: 16));

    // Branch 2 (old "from" in the first jump) must stay on the right side
    // and keep exiting right (index 2 > 0), not cross to the left.
    final branch2Dx = branchTranslation(tester, 2).translation.dx;
    expect(
      branch2Dx,
      greaterThanOrEqualTo(0),
      reason: 'Branch 2 must be on the right side.',
    );

    // Branch 1 (outgoing) must continue sliding right, not snap back.
    final branch1Dx = branchTranslation(tester, 1).translation.dx;
    expect(
      branch1Dx,
      lessThanOrEqualTo(branch2Dx),
      reason: 'Branch 1 must be at or to the left of branch 2.',
    );

    // Branch 0 enters edge-to-edge with branch 1.
    final branch0Dx = branchTranslation(tester, 0).translation.dx;
    expect(
      branch0Dx,
      closeTo(branch1Dx - RootBranchContainer.branchTravel, 1e-9),
      reason: 'Branch 0 must enter edge-to-edge with branch 1.',
    );

    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 32));
      assertViewportCovered(tester, label: 'reverse chain frame $i');
    }

    await tester.pumpAndSettle();
    expect(branchOffstage(tester, 1).offstage, isTrue);
    expect(branchOffstage(tester, 2).offstage, isTrue);
    expect(branchOffstage(tester, 0).offstage, isFalse);
    expect(branchTranslation(tester, 0).translation, Offset.zero);
  });

  // Regression: after a reverse jump (0->2->1), jumping back to 2 must keep
  // the viewport covered. This exercises the case where the outgoing page (1)
  // is itself a previously-interrupted incoming page.
  testWidgets('reverse jump return 0->2->1->2 keeps viewport covered', (
    tester,
  ) async {
    await tester.pumpWidget(buildBranchContainer(0));
    await tester.pump();

    // 0->2, mid-flight.
    await tester.pumpWidget(buildBranchContainer(2));
    await tester.pump(const Duration(milliseconds: 16));

    // Interrupt with 2->1, mid-flight.
    await tester.pumpWidget(buildBranchContainer(1));
    await tester.pump(const Duration(milliseconds: 16));

    // Branch 2 is now exiting right; branch 0 continues left exit; branch 1
    // is entering from the left.
    expect(
      branchTranslation(tester, 2).translation.dx,
      greaterThanOrEqualTo(0),
    );

    // Interrupt with 1->2 (go back to settings). Branch 2 is already
    // on-screen (it's the current outgoing page from the previous step? No,
    // branch 2 is in _activeTweens as outgoing, and now becomes the target).
    await tester.pumpWidget(buildBranchContainer(2));
    await tester.pump(const Duration(milliseconds: 16));

    // All three pages should be positioned without gaps.
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 32));
      assertViewportCovered(tester, label: 'reverse jump return frame $i');
    }

    await tester.pumpAndSettle();
    expect(branchOffstage(tester, 0).offstage, isTrue);
    expect(branchOffstage(tester, 1).offstage, isTrue);
    expect(branchOffstage(tester, 2).offstage, isFalse);
    expect(branchTranslation(tester, 2).translation, Offset.zero);
  });

  testWidgets('dock switches three preserved root branches', (tester) async {
    await runWithRouter(tester, (_) async {
      expect(find.byKey(const Key('root-dock')), findsOneWidget);
      expect(find.text('项目'), findsOneWidget);
      expect(find.byType(ProjectListScreen), findsOneWidget);
      expect(find.byKey(const Key('new-project-fab')), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(
        find.byKey(const Key('root-dock-glass-indicator')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('root-destination-records')));
      await tester.pump();
      await tester.pump(AppMotion.rootSwitch);
      await tester.pump();
      expect(find.byType(AllCapturesScreen), findsOneWidget);
      expect(
        find.byKey(const Key('root-dock-glass-indicator')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('new-project-fab')), findsNothing);

      await tester.tap(find.byKey(const Key('root-destination-settings')));
      await tester.pump();
      await tester.pump(AppMotion.rootSwitch);
      await tester.pump();
      expect(find.byType(GlobalSettingsScreen), findsOneWidget);
      expect(
        find.byKey(const Key('root-dock-glass-indicator')),
        findsOneWidget,
      );
    });
  });

  testWidgets('project detail stays inside the projects branch navigator', (
    tester,
  ) async {
    await runWithRouter(tester, (_) async {
      await tester.tap(find.byKey(const Key('root-destination-records')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('root-destination-projects')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('project-card-project-1')));
      await tester.pumpAndSettle();

      final detailContext = tester.element(find.byType(ProjectDetailScreen));
      expect(
        Navigator.of(detailContext),
        isNot(same(rootNavigatorKey.currentState)),
      );
    });
  });

  testWidgets(
    'records never paint while project detail returns after a dock round trip',
    (tester) async {
      await runWithRouter(tester, (router) async {
        await tester.tap(find.byKey(const Key('root-destination-records')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('root-destination-projects')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('project-card-project-1')));
        await tester.pumpAndSettle();

        router.pop();
        await tester.pump();
        expectRecordsBranchOffstage(tester);
        await tester.pump(AppMotion.pageTransition ~/ 2);
        expectRecordsBranchOffstage(tester);
        await tester.pumpAndSettle();
        expectRecordsBranchOffstage(tester);
      });
    },
  );

  testWidgets('root dock overlays content and selection mode hides it', (
    tester,
  ) async {
    await runWithRouter(tester, (_) async {
      await tester.tap(find.byKey(const Key('root-destination-records')));
      await tester.pumpAndSettle();
      final rootScaffold = tester.widget<Scaffold>(
        find.ancestor(
          of: find.byKey(const Key('root-dock')),
          matching: find.byType(Scaffold),
        ),
      );
      expect(rootScaffold.bottomNavigationBar, isNull);

      container.read(allCapturesSelectionModeProvider.notifier).setActive(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('root-dock')), findsNothing);

      container
          .read(allCapturesSelectionModeProvider.notifier)
          .setActive(false);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('root-dock')), findsOneWidget);
    });
  });

  testWidgets('empty records show no selection affordance', (tester) async {
    await runWithRouter(tester, (_) async {
      await tester.tap(find.byKey(const Key('root-destination-records')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('edit-captures')), findsNothing);
      expect(find.byKey(const Key('root-dock')), findsOneWidget);
    });
  });

  testWidgets('all-records selection replaces the root dock in place', (
    tester,
  ) async {
    await database.createPendingCapture(
      id: 'sample',
      projectId: 'project-1',
      originalPath: '/sample.jpg',
      workLocation: 'A',
      workContent: 'Check',
      photographer: 'QA',
      watermarkLocaleCode: 'zh',
    );
    await database.markFailed(captureId: 'sample', reason: 'example');
    await runWithRouter(tester, (_) async {
      await tester.tap(find.byKey(const Key('root-destination-records')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('root-dock')), findsOneWidget);

      final frame = tester.getRect(find.byKey(const Key('root-dock-surface')));
      await tester.tap(find.byKey(const Key('edit-captures')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('root-dock')), findsNothing);
      expect(find.byKey(const Key('batch-action-bar')), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const Key('glass-navigation-fill'))),
        frame,
      );

      await tester.tap(find.byKey(const Key('edit-captures')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('batch-action-bar')), findsNothing);
      expect(find.byKey(const Key('root-dock')), findsOneWidget);
    });
  });

  testWidgets('switching branches preserves project search state', (
    tester,
  ) async {
    await runWithRouter(tester, (_) async {
      await tester.tap(find.byKey(const Key('search-projects')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('project-search-field')),
        'Project 1',
      );

      await tester.tap(find.byKey(const Key('root-destination-records')));
      await tester.pump();
      await tester.pump(AppMotion.rootSwitch);
      await tester.pump();
      await tester.tap(find.byKey(const Key('root-destination-projects')));
      await tester.pump();
      await tester.pump(AppMotion.rootSwitch);
      await tester.pump();

      expect(find.byKey(const Key('project-search-field')), findsOneWidget);
      expect(find.text('Project 1'), findsWidgets);
    });
  });

  testWidgets('secondary routes hide dock', (tester) async {
    await runWithRouter(tester, (router) async {
      // Real product path: project list push, not go().
      unawaited(router.push('/projects/project-1'));
      await tester.pump();
      await tester.pump(AppMotion.pageTransition);
      await tester.pump();

      expect(find.byType(ProjectDetailScreen), findsOneWidget);
      // Imperative push keeps routeInformationProvider.uri on '/'. Dock must
      // still hide based on the real top route, not that stale URI.
      expect(router.routeInformationProvider.value.uri.path, '/');
      expect(
        RootNavigationScaffold.visiblePathOf(router),
        '/projects/project-1',
      );
      expect(find.byKey(const Key('root-dock')), findsNothing);
      expect(find.byKey(const ValueKey('capture-fab')), findsOneWidget);
    });
  });

  testWidgets('go() to a secondary route also hides dock', (tester) async {
    await runWithRouter(tester, (router) async {
      // go() updates both RouteInformation and GoRouter.state, so this is the
      // easier of the two entry paths — kept as a lock so a regression toward
      // reading only the provider URI is caught from both directions.
      router.go('/projects/project-1');
      await tester.pump();
      await tester.pump(AppMotion.pageTransition);
      await tester.pump();

      expect(find.byType(ProjectDetailScreen), findsOneWidget);
      expect(
        RootNavigationScaffold.visiblePathOf(router),
        '/projects/project-1',
      );
      expect(
        router.routeInformationProvider.value.uri.path,
        '/projects/project-1',
      );
      expect(find.byKey(const Key('root-dock')), findsNothing);
      expect(find.byKey(const ValueKey('capture-fab')), findsOneWidget);
    });
  });

  testWidgets(
    'returning from capture detail keeps home dock off project detail',
    (tester) async {
      await runWithRouter(tester, (router) async {
        unawaited(router.push('/projects/project-1'));
        await tester.pump();
        await tester.pump(AppMotion.pageTransition);
        await tester.pump();
        expect(find.byKey(const Key('root-dock')), findsNothing);
        expect(find.byKey(const ValueKey('capture-fab')), findsOneWidget);

        // Capture detail is a root-navigator route. Returning must restore
        // project chrome only — never the home dock.
        unawaited(router.push('/projects/project-1/captures/capture-missing'));
        await tester.pump();
        await tester.pump(AppMotion.pageTransition);
        await tester.pump();
        expect(find.byKey(const Key('root-dock')), findsNothing);
        // Provider URI may still look like the shell root during push stack.
        expect(
          RootNavigationScaffold.visiblePathOf(router),
          contains('/captures/'),
        );

        router.pop();
        await tester.pump();
        await tester.pump(AppMotion.pageTransition);
        await tester.pump();

        expect(
          RootNavigationScaffold.visiblePathOf(router),
          '/projects/project-1',
        );
        expect(find.byType(ProjectDetailScreen), findsOneWidget);
        expect(find.byKey(const Key('root-dock')), findsNothing);
        expect(find.byKey(const ValueKey('capture-fab')), findsOneWidget);
      });
    },
  );

  testWidgets('inactive root branches disable ticks, taps, and semantics', (
    tester,
  ) async {
    await runWithRouter(tester, (_) async {
      var activeTaps = 0;
      var inactiveTaps = 0;
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: RootBranchContainer(
              currentIndex: 0,
              children: [
                Center(
                  child: FilledButton(
                    key: const Key('active-branch-action'),
                    onPressed: () => activeTaps += 1,
                    child: const Text('Active action'),
                  ),
                ),
                Align(
                  alignment: Alignment.topLeft,
                  child: FilledButton(
                    key: const Key('inactive-branch-action'),
                    onPressed: () => inactiveTaps += 1,
                    child: const Text('Inactive action'),
                  ),
                ),
              ],
            ),
          ),
        );

        final inactiveTickerModes = find
            .ancestor(
              of: find.byKey(
                const Key('inactive-branch-action'),
                skipOffstage: false,
              ),
              matching: find.byType(TickerMode, skipOffstage: false),
            )
            .evaluate()
            .map((element) => element.widget)
            .whereType<TickerMode>();
        expect(inactiveTickerModes.any((ticker) => !ticker.enabled), isTrue);
        expect(find.bySemanticsLabel('Active action'), findsOneWidget);
        expect(find.bySemanticsLabel('Inactive action'), findsNothing);

        await tester.tap(find.byKey(const Key('active-branch-action')));
        await tester.tap(
          find.byKey(const Key('inactive-branch-action'), skipOffstage: false),
          warnIfMissed: false,
        );
        expect(activeTaps, 1);
        expect(inactiveTaps, 0);
      } finally {
        semantics.dispose();
      }
    });
  });

  testWidgets('root pages slide right when switching from branch 2 to 0', (
    tester,
  ) async {
    await expectDirectionalBranchSwitch(tester, fromIndex: 2, toIndex: 0);
  });

  testWidgets('root pages slide left when switching from branch 0 to 1', (
    tester,
  ) async {
    await expectDirectionalBranchSwitch(tester, fromIndex: 0, toIndex: 1);
  });

  testWidgets('reduce motion isolates the new root branch immediately', (
    tester,
  ) async {
    await runWithRouter(tester, (_) async {
      await tester.pumpWidget(buildBranchContainer(0, disableAnimations: true));
      await tester.pumpWidget(buildBranchContainer(1, disableAnimations: true));
      await tester.pump();

      expect(branchOffstage(tester, 0).offstage, isTrue);
      expect(branchOffstage(tester, 1).offstage, isFalse);
      expect(branchTranslation(tester, 1).translation, Offset.zero);
    });
  });
}
