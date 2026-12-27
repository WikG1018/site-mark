import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/data/app_database.dart';
import 'package:sitemark/features/projects/project_watermark_settings_screen.dart';
import 'package:sitemark/shared/theme/accent_choice_chip.dart';
import 'package:sitemark/l10n/app_strings.dart';

void main() {
  late AppDatabase database;

  setUp(() async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    await database.createProject(id: 'project-1', name: '东区厂房改造');
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> pumpWatermarkSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const ProjectWatermarkSettingsScreen(projectId: 'project-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  BoxDecoration previewDecoration(WidgetTester t) =>
      t
              .widget<Container>(
                find.byKey(const Key('watermark-preview-panel')),
              )
              .decoration!
          as BoxDecoration;
  testWidgets(
    'preview skips position animation when system motion is disabled',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpWatermarkSettings(tester);
      expect(
        tester
            .widget<AnimatedAlign>(
              find.byKey(const Key('watermark-preview-position')),
            )
            .duration,
        Duration.zero,
      );
    },
  );

  testWidgets('early preview read failure leaves the settings usable', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 850));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await database.close();
    database = _PreviewFailureDatabase();
    await database.createProject(id: 'project-1', name: '东区厂房改造');
    await pumpWatermarkSettings(tester);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('watermark-preview-panel')), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await tester.ensureVisible(find.text('右下'));
    await tester.tap(find.text('右下'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedAlign>(
            find.byKey(const Key('watermark-preview-position')),
          )
          .alignment,
      Alignment.bottomRight,
    );
  });

  testWidgets('preview reflects the persisted watermark parameters', (
    tester,
  ) async {
    await pumpWatermarkSettings(tester);

    expect(find.byKey(const Key('watermark-preview')), findsOneWidget);
    expect(find.text('SM-2026-0001'), findsNothing);
    expect(find.text('东区厂房改造'), findsOneWidget);

    final decoration = previewDecoration(tester);
    expect(decoration.color!.a, closeTo(.78, .001));

    final align = tester.widget<AnimatedAlign>(
      find.byKey(const Key('watermark-preview-position')),
    );
    expect(align.alignment, Alignment.bottomLeft);

    final title = tester.widget<Text>(find.text('东区厂房改造'));
    expect(title.style?.color, Colors.white);
    expect((decoration.border! as Border).left.color, const Color(0xff37c58b));
  });

  testWidgets('preview follows the opacity slider while dragging', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpWatermarkSettings(tester);
    final slider = find.byType(Slider).first;
    await tester.ensureVisible(slider);
    await tester.pumpAndSettle();

    await tester.timedDrag(
      slider,
      const Offset(500, 0),
      const Duration(milliseconds: 200),
    );
    await tester.pumpAndSettle();

    expect(previewDecoration(tester).color!.a, closeTo(.95, .001));
    expect(tester.widget<Text>(find.text('东区厂房改造')).style!.color, Colors.white);
  });

  testWidgets('preview follows position and accent color changes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpWatermarkSettings(tester);

    await tester.scrollUntilVisible(
      find.text('右下'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('右下'));
    await tester.tap(find.text('右下'));
    await tester.pumpAndSettle();
    final align = tester.widget<AnimatedAlign>(
      find.byKey(const Key('watermark-preview-position')),
    );
    expect(align.alignment, Alignment.bottomRight);

    await tester.scrollUntilVisible(
      find.byKey(const Key('accent-blue')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('accent-blue')));
    await tester.tap(find.byKey(const Key('accent-blue')));
    await tester.pumpAndSettle();
    expect(
      (previewDecoration(tester).border! as Border).left.color,
      const Color(0xff1565c0),
    );

    // The preview is display-only: nothing is persisted until 保存 is tapped.
    final project = await database.projectById('project-1');
    expect(project?.watermarkPosition, 'bottomLeft');
    expect(project?.watermarkAccentColorArgb, 0xff37c58b);
  });

  test(
    'preview only uses the most recent retained original from this project',
    () async {
      await database.createProject(id: 'another', name: '北区');
      Future<void> add(String id, String projectId, int hour) async {
        await database.createPendingCapture(
          id: id,
          projectId: projectId,
          originalPath: '/private/$id.jpg',
          workLocation: 'area',
          workContent: 'notes',
          photographer: 'tester',
          watermarkLocaleCode: 'zh',
          locationResolution: 'unavailable',
        );
        await database.markCaptured(
          captureId: id,
          capturedAt: DateTime(2026, 12, 27, hour),
        );
        await database.markRendering(captureId: id, originalSha256: 'b' * 64);
        await database.markReady(
          captureId: id,
          publishedUri: 'content://media/$id',
        );
      }

      await add('first', 'project-1', 10);
      await add('newest', 'project-1', 11);
      await add('other', 'another', 12);
      expect((await database.latestPreviewOriginal('project-1'))?.id, 'newest');
      await database.markOriginalDeleted('newest');
      expect((await database.latestPreviewOriginal('project-1'))?.id, 'first');
      await database.markOriginalDeleted('first');
      expect(await database.latestPreviewOriginal('project-1'), isNull);
    },
  );

  testWidgets('shows 9 accent chips', (tester) async {
    await pumpWatermarkSettings(tester);
    // Scroll the last chip into view so the ListView builds all chips.
    await tester.scrollUntilVisible(
      find.byKey(const Key('accent-indigo')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.byType(AccentChoiceChip), findsNWidgets(9));
  });

  testWidgets('missing project shows not-found instead of a spinner', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(database)],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const ProjectWatermarkSettingsScreen(projectId: 'missing'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('project-not-found')), findsOneWidget);
    expect(find.text('项目不存在或已删除'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('project lookup error shows an explicit load-failed state', (
    tester,
  ) async {
    final failing = _ThrowingProjectDatabase();
    addTearDown(failing.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(failing)],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: const ProjectWatermarkSettingsScreen(projectId: 'project-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('project-load-error')), findsOneWidget);
    expect(
      find.text(AppStrings(const Locale('en')).projectLoadFailed),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

class _PreviewFailureDatabase extends AppDatabase {
  _PreviewFailureDatabase() : super.forTesting(NativeDatabase.memory());
  @override
  Future<CaptureRecord?> latestPreviewOriginal(String projectId) =>
      Future.error(StateError('preview unavailable'));
}

class _ThrowingProjectDatabase extends AppDatabase {
  _ThrowingProjectDatabase() : super.forTesting(NativeDatabase.memory());

  @override
  Future<Project?> projectById(String projectId) {
    return Future<Project?>.error(StateError('lookup failed'));
  }
}
