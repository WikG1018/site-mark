import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:sitemark/features/capture/capture_detail_screen.dart';
import 'package:sitemark/features/capture/capture_image_preview.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sitemark/data/app_database.dart';
import 'package:sitemark/domain/capture_status.dart';
import 'package:sitemark/features/capture/capture_record_card.dart';
import 'package:sitemark/features/capture/capture_paged_list.dart';
import 'package:sitemark/main.dart';
import 'package:sitemark/platform/platform_services.dart';

const _runProfileScenario = bool.fromEnvironment('SITEMARK_PROFILE_TEST');

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final withPhotos in [true, false]) {
    final scenario = withPhotos ? 'photos' : 'missing';
    testWidgets(
      'profiles a 1000-record field workflow: $scenario',
      (tester) async {
        final database = AppDatabase.forTesting(NativeDatabase.memory());
        final directory = await Directory.systemTemp.createTemp(
          'sitemark-profile-',
        );
        final paths = _PerformanceOutputPaths(directory);
        try {
          if (withPhotos) await paths.createPhotos();
          await _seedRecords(database);

          await binding.watchPerformance(() async {
            await tester.pumpWidget(
              MyApp(
                database: database,
                initialLocale: const Locale('zh'),
                outputPaths: paths,
                privateFileStore: DartIoPrivateFileStore(),
              ),
            );
            await tester.pumpAndSettle();

            await tester.tap(find.byKey(const Key('root-destination-records')));
            await tester.pumpAndSettle();
            final cards = find.byType(CaptureRecordCard);
            expect(cards, findsWidgets);
            await _checkPhoto(tester, cards.first, withPhotos, thumbnail: true);

            final list = find.descendant(
              of: find.byType(CapturePagedList),
              matching: find.byType(CustomScrollView),
            );
            await tester.fling(list, const Offset(0, -1800), 3000);
            await tester.pumpAndSettle();

            await _checkPhoto(tester, cards.first, withPhotos, thumbnail: true);
            // Restore overlay chrome after the downward scroll, then use the
            // current filter sheet rather than the removed inline year dropdown.
            await tester.fling(list, const Offset(0, 1800), 3000);
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('filter-sheet-trigger')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('filter-year-2026')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('filter-apply')));
            await tester.pumpAndSettle();

            await tester.tap(find.byKey(const Key('edit-captures')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('select-all-captures')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('select-all-captures')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('edit-captures')));
            await tester.pumpAndSettle();

            final selected = tester
                .widget<CaptureRecordCard>(cards.first)
                .summary
                .capture
                .id;
            await tester.tap(cards.first);
            await tester.pumpAndSettle();
            final detail = find.byType(CaptureDetailScreen);
            expect(
              tester.widget<CaptureDetailScreen>(detail).captureId,
              selected,
            );
            await _checkPhoto(tester, detail, withPhotos, thumbnail: false);
          }, reportKey: 'records_1000_field_workflow_$scenario');
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          await database.close();
          await directory.delete(recursive: true);
        }
      },
      skip: !_runProfileScenario,
    );
  }
}

Future<void> _seedRecords(AppDatabase database) async {
  const projectId = 'performance-project';
  final capturedAt = DateTime(2026, 7, 19, 8);
  await database.createProject(id: projectId, name: '性能测试工程');
  await database.batch((batch) {
    for (var index = 0; index < 1000; index++) {
      final sequence = (index + 1).toString().padLeft(3, '0');
      batch.insert(
        database.captureRecords,
        CaptureRecordsCompanion.insert(
          id: _captureId(index),
          projectId: projectId,
          photoNumber: Value('性能测试工程-SM-20260719-$sequence'),
          workLocation: '施工区 ${(index % 20) + 1}',
          workContent: '安装质量检查',
          photographer: '测试员',
          originalPath: '/private/performance-$index.jpg',
          status: CaptureStatus.ready,
          createdAt: capturedAt.add(Duration(seconds: index)),
          capturedAt: Value(capturedAt.add(Duration(seconds: index))),
        ),
      );
    }
  });
}

String _captureId(int index) =>
    'performance-${index.toString().padLeft(4, '0')}';

Future<void> _checkPhoto(
  WidgetTester tester,
  Finder scope,
  bool withPhotos, {
  required bool thumbnail,
}) async {
  final preview = find.descendant(
    of: scope,
    matching: find.byType(CaptureImagePreview),
  );
  final pixels = find.descendant(of: preview, matching: find.byType(RawImage));
  final placeholder = find.descendant(
    of: preview,
    matching: find.byIcon(Icons.broken_image_outlined),
  );
  // A layout or Hero thumbnail is not proof that the detail decode completed.
  for (var i = 0; i < 150; i++) {
    if (!withPhotos && placeholder.evaluate().isNotEmpty) return;
    for (final raw in tester.widgetList<RawImage>(pixels)) {
      final image = raw.image;
      if (image == null) continue;
      expect(withPhotos, isTrue);
      final edge = image.width > image.height ? image.width : image.height;
      if (thumbnail) {
        expect(edge, lessThanOrEqualTo(512));
        return;
      }
      if (edge > 512) return;
    }
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail(
    'Timed out waiting for ${withPhotos ? "decoded pixels" : "missing placeholder"} in $scope',
  );
}

class _PerformanceOutputPaths implements CaptureOutputPaths {
  const _PerformanceOutputPaths(this.directory);
  final Directory directory;
  @override
  Future<String> renderedPhotoPath(String captureId) async =>
      '${directory.path}/$captureId.png';

  Future<void> createPhotos() async {
    // Distinct paths exercise real decoding rather than a shared cache hit.
    // Generate the synthetic fixture before the timed section.
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawColor(const Color(0xffd9e8e0), BlendMode.src);
    canvas.drawRect(
      const Rect.fromLTWH(20, 1750, 800, 350),
      Paint()..color = const Color(0xff225748),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(1620, 2160);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    final bytes = data!.buffer.asUint8List();
    for (var i = 0; i < 1000; i++) {
      await File(await renderedPhotoPath(_captureId(i))).writeAsBytes(bytes);
    }
  }
}
