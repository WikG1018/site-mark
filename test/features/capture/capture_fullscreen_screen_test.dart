import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/features/capture/capture_fullscreen_sequence.dart';
import 'package:sitemark/features/capture/capture_fullscreen_screen.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/motion.dart';

import 'photo_test_wait.dart';

/// Host page that pushes [CaptureFullscreenScreen] the same way the detail
/// preview does, so pop-based dismissal lands back on a stable route. The
/// photo path intentionally does not exist: the viewer's errorBuilder renders
/// the broken-image placeholder while every gesture under test still targets
/// the surrounding viewer chrome.
class _Host extends StatelessWidget {
  const _Host();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CaptureFullscreenScreen.single(
                path: '/nonexistent-photo.jpg',
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    );
  }
}

Future<void> pumpHost(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const [
          AppStrings.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const _Host(),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  expect(find.byType(CaptureFullscreenScreen), findsOneWidget);
}

double viewerScale(WidgetTester tester) {
  return tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value
      .getMaxScaleOnAxis();
}

Offset viewerPan(WidgetTester tester) {
  final value = tester
      .widget<InteractiveViewer>(find.byType(InteractiveViewer))
      .transformationController!
      .value;
  return Offset(value.storage[12], value.storage[13]);
}

Future<void> doubleTapViewer(WidgetTester tester) async {
  final target = find.byType(InteractiveViewer);
  await tester.tap(target);
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tap(target);
  await tester.pumpAndSettle();
}

ImageProvider<Object> _baseImage(Image image) {
  final provider = image.image;
  return provider is ResizeImage ? provider.imageProvider : provider;
}

List<String> paintedFilePaths(WidgetTester tester) => tester
    .widgetList<Image>(find.byType(Image))
    .map(_baseImage)
    .whereType<FileImage>()
    .map((provider) => provider.file.path)
    .toList(growable: false);

Future<void> pumpFullscreenPhoto(
  WidgetTester tester,
  CaptureFullscreenPhoto photo,
) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppStrings.supportedLocales,
        localizationsDelegates: const [
          AppStrings.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: CaptureFullscreenScreen(photos: [photo]),
      ),
    ),
  );
}

final class _FailingImageProvider extends ImageProvider<_FailingImageProvider> {
  const _FailingImageProvider(this.id);

  final int id;

  @override
  Future<_FailingImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _FailingImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return OneFrameImageStreamCompleter(
      Future<ImageInfo>.error(StateError('preview $id failed to decode')),
    );
  }
}

ImageProvider<Object> corruptPreview(int seed) => _FailingImageProvider(seed);

bool hasDecodedImage(WidgetTester tester, Finder scope) => tester
    .widgetList<RawImage>(
      find.descendant(of: scope, matching: find.byType(RawImage)),
    )
    .any((image) => image.image != null);

String fullscreenPhotoState(WidgetTester tester, Finder scope) {
  final rawImages = tester.widgetList<RawImage>(
    find.descendant(of: scope, matching: find.byType(RawImage)),
  );
  return 'scope=${scope.evaluate().length}, rawImages=${rawImages.length}, '
      'decoded=${rawImages.where((image) => image.image != null).length}, '
      'missingIcons=${find.byIcon(Icons.broken_image_outlined).evaluate().length}';
}

Finder fileImageForPath(String path) => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      _baseImage(widget) is FileImage &&
      (_baseImage(widget) as FileImage).file.path == path,
);

bool hasRenderedError(Finder image) => find
    .descendant(
      of: image,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is SizedBox && widget.width == 0 && widget.height == 0,
      ),
    )
    .evaluate()
    .isNotEmpty;

Future<void> expectNoLateImageException(WidgetTester tester) async {
  await tester.pump();
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('corrupt preview with null target ends on missing photo', (
    tester,
  ) async {
    await pumpFullscreenPhoto(
      tester,
      CaptureFullscreenPhoto(
        id: 'capture-null',
        previewImage: corruptPreview(1),
        resolvePath: () async => null,
      ),
    );
    final screen = find.byType(CaptureFullscreenScreen);
    await pumpUntilPhotoCondition(
      tester,
      condition: 'missing icon after corrupt preview and null target',
      isSatisfied: () =>
          find.byIcon(Icons.broken_image_outlined).evaluate().length == 1,
      describeState: () => fullscreenPhotoState(tester, screen),
    );
    await expectNoLateImageException(tester);

    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  testWidgets('corrupt preview with missing target ends on missing photo', (
    tester,
  ) async {
    await pumpFullscreenPhoto(
      tester,
      CaptureFullscreenPhoto(
        id: 'capture-missing',
        previewImage: corruptPreview(2),
        resolvePath: () async => '/definitely/missing/photo.jpg',
      ),
    );
    final screen = find.byType(CaptureFullscreenScreen);
    await pumpUntilPhotoCondition(
      tester,
      condition: 'missing icon after corrupt preview and missing target',
      isSatisfied: () =>
          find.byIcon(Icons.broken_image_outlined).evaluate().length == 1,
      describeState: () => fullscreenPhotoState(tester, screen),
    );
    await expectNoLateImageException(tester);

    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
  });

  testWidgets('corrupt preview yields to a decoded valid target', (
    tester,
  ) async {
    final validTarget = File('assets/branding/sitemark-icon.png').absolute;

    await pumpFullscreenPhoto(
      tester,
      CaptureFullscreenPhoto(
        id: 'capture-valid-target',
        previewImage: corruptPreview(3),
        resolvePath: () async => validTarget.path,
      ),
    );
    final screen = find.byType(CaptureFullscreenScreen);
    await pumpUntilPhotoCondition(
      tester,
      condition: 'decoded fullscreen target after corrupt preview',
      isSatisfied: () => hasDecodedImage(tester, screen),
      describeState: () => fullscreenPhotoState(tester, screen),
    );
    await expectNoLateImageException(tester);

    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
    expect(
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((image) => image.image != null),
      isTrue,
    );
  });

  testWidgets('zoom upgrades keep the decoded frame visible', (tester) async {
    final path = File('assets/branding/sitemark-icon.png').absolute.path;
    await pumpFullscreenPhoto(
      tester,
      CaptureFullscreenPhoto.resolved(path: path),
    );
    final viewer = find.byType(InteractiveViewer);
    await pumpUntilPhotoCondition(
      tester,
      condition: 'first fullscreen pixels',
      isSatisfied: () => hasDecodedImage(tester, viewer),
      maxAttempts: 40,
    );
    await tester.pumpAndSettle();
    await tester.tap(viewer);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(viewer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    await tester.pump();
    expect(viewerScale(tester), greaterThan(1.01));
    expect(hasDecodedImage(tester, viewer), isTrue);
    final fades = tester.widgetList<AnimatedOpacity>(
      find.descendant(of: viewer, matching: find.byType(AnimatedOpacity)),
    );
    expect(fades.every((fade) => fade.opacity == 1), isTrue);
    await tester.pumpAndSettle();
  });

  testWidgets('fullscreen paints preview on its first black frame', (
    tester,
  ) async {
    final resolvedPath = Completer<String?>();
    final preview = MemoryImage(
      Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
          'AAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen(
            photos: [
              CaptureFullscreenPhoto(
                id: 'capture-1',
                previewImage: preview,
                resolvePath: () => resolvedPath.future,
              ),
            ],
          ),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && identical(widget.image, preview),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);

    resolvedPath.completeError(StateError('resolution failed'));
    await tester.pump();
    await tester.pump();
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && identical(widget.image, preview),
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
  });

  testWidgets('deleted target file keeps preview instead of broken icon', (
    tester,
  ) async {
    final preview = MemoryImage(
      Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
          'AAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.single(
            path: '/deleted-after-open.jpg',
            previewImage: preview,
          ),
        ),
      ),
    );
    final screen = find.byType(CaptureFullscreenScreen);
    final target = fileImageForPath('/deleted-after-open.jpg');
    await pumpUntilPhotoCondition(
      tester,
      condition: 'failed fullscreen target while preview remains decoded',
      isSatisfied: () =>
          hasRenderedError(target) && hasDecodedImage(tester, screen),
      describeState: () =>
          '${fullscreenPhotoState(tester, screen)}, '
          'targetImages=${target.evaluate().length}, '
          'targetError=${hasRenderedError(target)}',
    );
    await expectNoLateImageException(tester);

    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && identical(widget.image, preview),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((image) => image.image != null),
      isTrue,
    );
    expect(find.byIcon(Icons.broken_image_outlined), findsNothing);
  });

  testWidgets('missing icon appears only without preview and resolved path', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen(
            photos: [
              CaptureFullscreenPhoto(
                id: 'capture-1',
                resolvePath: () async => null,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('shows current immediately and prefetches both directions', (
    tester,
  ) async {
    final newer = Completer<List<CaptureFullscreenPhoto>>();
    final older = Completer<List<CaptureFullscreenPhoto>>();
    final calls = <CaptureFullscreenDirection>[];
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto.resolved(path: '/current.jpg'),
      loader: (direction, anchorId) {
        calls.add(direction);
        expect(anchorId, '/current.jpg');
        return direction == CaptureFullscreenDirection.newer
            ? newer.future
            : older.future;
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );

    expect(sequence.photos.map((photo) => photo.id), ['/current.jpg']);
    expect(
      find.byKey(const Key('fullscreen-photo-id-/current.jpg')),
      findsOneWidget,
    );
    expect(calls.toSet(), {
      CaptureFullscreenDirection.newer,
      CaptureFullscreenDirection.older,
    });

    newer.complete([]);
    older.complete([]);
    await tester.pump();
  });

  testWidgets('prepend preserves the exact visible page offset', (
    tester,
  ) async {
    final newer = Completer<List<CaptureFullscreenPhoto>>();
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'current',
        initialPath: '/current.jpg',
        resolvePath: () async => '/current.jpg',
      ),
      loader: (direction, anchorId) {
        if (direction == CaptureFullscreenDirection.newer) {
          return newer.future;
        }
        return Future.value([
          for (var index = 0; index < 10; index++)
            CaptureFullscreenPhoto.resolved(path: '/older-$index.jpg'),
        ]);
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(sequence.photos.length, 11);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PageView)),
    );
    await gesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-200, 0));
    await tester.pump();
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    final pageBefore = controller.page!;
    expect(pageBefore, greaterThan(0));
    expect(pageBefore, lessThan(1));

    newer.complete([
      CaptureFullscreenPhoto.resolved(path: '/newer-2.jpg'),
      CaptureFullscreenPhoto.resolved(path: '/newer-1.jpg'),
    ]);
    await tester.pump();

    expect(controller.page, closeTo(pageBefore + 2, 0.001));
    expect(sequence.currentId, 'current');
    expect(
      find.byKey(const Key('fullscreen-photo-id-current')),
      findsOneWidget,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'the entry photo keeps the hero when older records are prepended',
    (tester) async {
      // Regression (ghosted fullscreen entry): the hero used to pin to
      // `initialIndex`. Prepending an adjacent record shifts every index, so
      // the hero tag landed on the WRONG photo while the real entry photo
      // rendered in place underneath the flying shuttle — a double image.
      final sequence = CaptureFullscreenSequence(
        current: CaptureFullscreenPhoto(
          id: 'capture-2',
          initialPath: '/capture-2.jpg',
          resolvePath: () async => '/capture-2.jpg',
        ),
        loader: (direction, anchorId) => switch (direction) {
          CaptureFullscreenDirection.newer => Future.value([
            CaptureFullscreenPhoto(
              id: 'capture-1',
              initialPath: '/capture-1.jpg',
              resolvePath: () async => '/capture-1.jpg',
            ),
          ]),
          CaptureFullscreenDirection.older => Future.value([]),
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: const [
              AppStrings.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: CaptureFullscreenScreen.sequence(
              sequence: sequence,
              heroTag: 'capture-photo-capture-2',
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(sequence.photos.map((photo) => photo.id), [
        'capture-1',
        'capture-2',
      ]);

      final heroes = tester.widgetList<Hero>(find.byType(Hero)).toList();
      expect(heroes, hasLength(1));
      expect(heroes.single.tag, 'capture-photo-capture-2');
      expect(
        find.ancestor(
          of: find.byType(Hero),
          matching: find.byKey(const Key('fullscreen-photo-id-capture-2')),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('adjacent prefetch waits for the entry transition to finish', (
    tester,
  ) async {
    final calls = <CaptureFullscreenDirection>[];
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto.resolved(path: '/current.jpg'),
      loader: (direction, anchorId) {
        calls.add(direction);
        return Future.value([]);
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    Navigator.of(tester.element(find.text('open'))).push(
                      PageRouteBuilder<void>(
                        transitionDuration: AppMotion.long2,
                        pageBuilder: (context, animation, secondaryAnimation) =>
                            CaptureFullscreenScreen.sequence(
                              sequence: sequence,
                            ),
                      ),
                    ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The push transition is still running: prepending now would re-parent
    // the flying hero, so the prefetch must hold until the entry settles.
    expect(calls, isEmpty);

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(calls.toSet(), {
      CaptureFullscreenDirection.newer,
      CaptureFullscreenDirection.older,
    });
  });

  testWidgets('ballistic prepend freezes the corrected visible photo', (
    tester,
  ) async {
    final newer = Completer<List<CaptureFullscreenPhoto>>();
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'current',
        initialPath: '/current.jpg',
        resolvePath: () async => '/current.jpg',
      ),
      loader: (direction, anchorId) {
        if (direction == CaptureFullscreenDirection.newer) {
          return newer.future;
        }
        return Future.value([
          for (var index = 0; index < 10; index++)
            CaptureFullscreenPhoto(
              id: 'older-$index',
              resolvePath: () async => '/older-$index.jpg',
            ),
        ]);
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final pageController = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    final currentTransform = tester
        .widget<InteractiveViewer>(
          find.descendant(
            of: find.byKey(const Key('fullscreen-photo-id-current')),
            matching: find.byType(InteractiveViewer),
          ),
        )
        .transformationController!;
    final transformBefore = List<double>.of(currentTransform.value.storage);

    await tester.fling(find.byType(PageView), const Offset(-180, 0), 1000);
    final pageBeforePrepend = pageController.page!;
    expect(pageBeforePrepend, greaterThan(0));
    expect(pageBeforePrepend, lessThan(1));
    final visibleIdBefore = sequence.currentId;

    newer.complete([
      CaptureFullscreenPhoto(
        id: 'newer-2',
        resolvePath: () async => '/newer-2.jpg',
      ),
      CaptureFullscreenPhoto(
        id: 'newer-1',
        resolvePath: () async => '/newer-1.jpg',
      ),
    ]);
    await tester.pump();
    final correctedPage = pageBeforePrepend + 2;
    expect(pageController.page, closeTo(correctedPage, 0.001));
    expect(sequence.currentId, visibleIdBefore);
    expect(currentTransform.value.storage, orderedEquals(transformBefore));

    for (var frame = 0; frame < 6; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(pageController.page, closeTo(correctedPage, 0.001));
      expect(sequence.currentId, visibleIdBefore);
      expect(currentTransform.value.storage, orderedEquals(transformBefore));
    }
  });

  testWidgets('an edge failure exposes only that edge retry', (tester) async {
    var olderAttempts = 0;
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto.resolved(path: '/current.jpg'),
      loader: (direction, anchorId) async {
        if (direction == CaptureFullscreenDirection.newer) return [];
        olderAttempts++;
        if (olderAttempts == 1) throw StateError('temporary failure');
        return [CaptureFullscreenPhoto.resolved(path: '/older.jpg')];
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('fullscreen-older-retry')), findsOneWidget);
    expect(find.byKey(const Key('fullscreen-newer-retry')), findsNothing);
    expect(sequence.photos.map((photo) => photo.id), ['/current.jpg']);

    await tester.tap(find.byKey(const Key('fullscreen-older-retry')));
    await tester.pump();
    expect(olderAttempts, 2);
    expect(sequence.photos.map((photo) => photo.id), [
      '/current.jpg',
      '/older.jpg',
    ]);
  });

  testWidgets(
    'long fullscreen sessions evict distant page state, not neighbors',
    (tester) async {
      final resolutions = <int, int>{};
      final photos = List.generate(
        24,
        (i) => CaptureFullscreenPhoto(
          id: 'p$i',
          resolvePath: () async {
            resolutions[i] = (resolutions[i] ?? 0) + 1;
            return null;
          },
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: const [
              AppStrings.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: CaptureFullscreenScreen(photos: photos),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final pages = tester.widget<PageView>(find.byType(PageView)).controller!;
      final first = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      for (var i = 1; i < photos.length; i++) {
        pages.jumpToPage(i);
        await tester.pumpAndSettle();
      }
      pages.jumpToPage(22);
      await tester.pumpAndSettle();
      expect(resolutions[22], 1);
      expect(() => first.addListener(() {}), throwsFlutterError);
      pages.jumpToPage(0);
      await tester.pumpAndSettle();
      expect(resolutions[0], 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('requests another batch at two photos from the older edge', (
    tester,
  ) async {
    final nextOlder = Completer<List<CaptureFullscreenPhoto>>();
    var olderCalls = 0;
    final anchors = <String>[];
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto.resolved(path: '/current.jpg'),
      loader: (direction, anchorId) {
        if (direction == CaptureFullscreenDirection.newer) {
          return Future.value([]);
        }
        olderCalls++;
        anchors.add(anchorId);
        if (olderCalls == 1) {
          return Future.value([
            for (var index = 0; index < 10; index++)
              CaptureFullscreenPhoto.resolved(path: '/older-$index.jpg'),
          ]);
        }
        return nextOlder.future;
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;

    controller.jumpToPage(7);
    await tester.pump();
    expect(olderCalls, 1);

    controller.jumpToPage(8);
    await tester.pump();
    expect(olderCalls, 2);
    expect(anchors.last, '/older-9.jpg');

    controller.jumpToPage(9);
    controller.jumpToPage(10);
    await tester.pump();
    expect(olderCalls, 2);

    nextOlder.complete([]);
    await tester.pump();
  });

  testWidgets('continues past a full batch of skipped adjacent rows', (
    tester,
  ) async {
    var olderCalls = 0;
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'current',
        resolvePath: () async => '/current.jpg',
      ),
      loader: (direction, anchorId) async {
        if (direction == CaptureFullscreenDirection.newer) return [];
        olderCalls++;
        if (olderCalls == 1) {
          return [
            for (var index = 0; index < 10; index++)
              CaptureFullscreenPhoto(
                id: 'deleted-$index',
                includeInSequence: false,
                resolvePath: () async => null,
              ),
          ];
        }
        return [CaptureFullscreenPhoto.resolved(path: '/older.jpg')];
      },
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(olderCalls, 2);
    expect(sequence.photos.map((photo) => photo.id), ['current', '/older.jpg']);
  });

  testWidgets('replacing the sequence ignores the old query completion', (
    tester,
  ) async {
    final oldNewer = Completer<List<CaptureFullscreenPhoto>>();
    final oldOlder = Completer<List<CaptureFullscreenPhoto>>();
    final oldSequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'old-current',
        resolvePath: () async => '/old-current.jpg',
      ),
      loader: (direction, anchorId) =>
          direction == CaptureFullscreenDirection.newer
          ? oldNewer.future
          : oldOlder.future,
    );
    final newSequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'new-current',
        resolvePath: () async => '/new-current.jpg',
      ),
      loader: (direction, anchorId) async => [],
    );
    final selected = ValueNotifier(oldSequence);
    addTearDown(selected.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ValueListenableBuilder<CaptureFullscreenSequence>(
            valueListenable: selected,
            builder: (context, sequence, _) => CaptureFullscreenScreen.sequence(
              key: const Key('dynamic-viewer'),
              sequence: sequence,
            ),
          ),
        ),
      ),
    );
    selected.value = newSequence;
    await tester.pump();

    oldNewer.complete([CaptureFullscreenPhoto.resolved(path: '/stale.jpg')]);
    oldOlder.complete([]);
    await tester.pump();

    expect(oldSequence.photos.map((photo) => photo.id), ['old-current']);
    expect(
      find.byKey(const Key('fullscreen-photo-id-new-current')),
      findsOneWidget,
    );
  });

  testWidgets('same-ID sequence replacement resets path and zoom state', (
    tester,
  ) async {
    final oldPath = Completer<String?>();
    final newPath = Completer<String?>();
    final oldSequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'same-id',
        initialPath: '/source-a.jpg',
        resolvePath: () => oldPath.future,
      ),
      loader: (direction, anchorId) async => [],
    );
    final newSequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'same-id',
        resolvePath: () => newPath.future,
      ),
      loader: (direction, anchorId) async => [],
    );
    final selected = ValueNotifier(oldSequence);
    addTearDown(selected.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: ValueListenableBuilder<CaptureFullscreenSequence>(
            valueListenable: selected,
            builder: (context, sequence, _) => CaptureFullscreenScreen.sequence(
              key: const Key('same-id-viewer'),
              sequence: sequence,
            ),
          ),
        ),
      ),
    );
    final oldController = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    oldController.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    expect(
      tester.widget<PageView>(find.byType(PageView)).physics,
      isA<NeverScrollableScrollPhysics>(),
    );

    selected.value = newSequence;
    await tester.pump();

    final newController = tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;
    expect(newController, isNot(same(oldController)));
    expect(
      newController.value.storage,
      orderedEquals(Matrix4.identity().storage),
    );
    expect(
      tester.widget<PageView>(find.byType(PageView)).physics,
      isA<PageScrollPhysics>(),
    );
    expect(paintedFilePaths(tester), isNot(contains('/source-a.jpg')));

    oldPath.complete('/source-a-late.jpg');
    await tester.pump();
    expect(
      paintedFilePaths(tester),
      isNot(anyOf(contains('/source-a.jpg'), contains('/source-a-late.jpg'))),
    );

    newPath.complete('/source-b.jpg');
    await tester.pump();
    await tester.pump();
    expect(paintedFilePaths(tester), contains('/source-b.jpg'));
    expect(
      paintedFilePaths(tester),
      isNot(anyOf(contains('/source-a.jpg'), contains('/source-a-late.jpg'))),
    );
  });

  testWidgets('disposing the viewer ignores pending adjacent results', (
    tester,
  ) async {
    final newer = Completer<List<CaptureFullscreenPhoto>>();
    final older = Completer<List<CaptureFullscreenPhoto>>();
    final sequence = CaptureFullscreenSequence(
      current: CaptureFullscreenPhoto(
        id: 'current',
        resolvePath: () async => '/current.jpg',
      ),
      loader: (direction, anchorId) =>
          direction == CaptureFullscreenDirection.newer
          ? newer.future
          : older.future,
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    newer.complete([CaptureFullscreenPhoto.resolved(path: '/stale.jpg')]);
    older.complete([]);
    await tester.pump();

    expect(sequence.photos.map((photo) => photo.id), ['current']);
  });

  testWidgets('cached detail preview remains behind full-resolution decode', (
    tester,
  ) async {
    final preview = MemoryImage(
      Uint8List.fromList(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC'
          'AAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.single(
            path: '/nonexistent-photo.jpg',
            previewImage: preview,
          ),
        ),
      ),
    );

    final previewImages = tester.widgetList<Image>(
      find.byWidgetPredicate(
        (widget) => widget is Image && identical(widget.image, preview),
      ),
    );
    expect(previewImages, hasLength(1));
    expect(previewImages.single.gaplessPlayback, isTrue);

    final fullImage = tester
        .widgetList<Image>(find.byType(Image))
        .firstWhere((image) => !identical(image.image, preview));
    expect(fullImage.frameBuilder, isNotNull);
  });

  testWidgets('opens at the requested photo and swipes to the next one', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.fromPaths(
            paths: ['/first.jpg', '/second.jpg', '/third.jpg'],
            initialIndex: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pageView = tester.widget<PageView>(find.byType(PageView));
    expect(pageView.controller!.page, 1);
    expect(find.byKey(const Key('fullscreen-photo-1')), findsOneWidget);

    await tester.drag(
      find.byKey(const Key('fullscreen-photo-1')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();

    expect(pageView.controller!.page, 2);
    expect(find.byKey(const Key('fullscreen-photo-2')), findsOneWidget);
  });

  testWidgets('double tap zooms to 2x and back to 1x', (tester) async {
    await pumpHost(tester);
    expect(viewerScale(tester), closeTo(1, 0.001));
    expect(find.bySemanticsLabel('全屏查看照片'), findsOneWidget);

    await doubleTapViewer(tester);
    expect(viewerScale(tester), closeTo(2, 0.001));

    await doubleTapViewer(tester);
    expect(viewerScale(tester), closeTo(1, 0.001));
  });

  testWidgets('reduce motion applies double-tap zoom without animation', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.single(path: '/photo.jpg'),
        ),
      ),
    );

    final target = find.byType(InteractiveViewer);
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(target);
    await tester.pump();

    expect(viewerScale(tester), closeTo(2, 0.001));
    await tester.pump(const Duration(milliseconds: 50));
  });

  testWidgets('two-finger pinch zooms in from 1x without a double tap', (
    tester,
  ) async {
    await pumpHost(tester);
    expect(viewerScale(tester), closeTo(1, 0.001));

    final center = tester.getCenter(find.byType(InteractiveViewer));
    final detector = tester.widget<GestureDetector>(
      find.byKey(const Key('fullscreen-photo-0')),
    );
    expect(detector.onTap, isNotNull);

    // Two fingers pinch outward from 1x; the raw-pointer pinch path is not
    // subject to the gesture arena, so no double tap is needed.
    final leftFinger = await tester.startGesture(center - const Offset(40, 0));
    await tester.pump();
    final rightFinger = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();
    await leftFinger.moveBy(const Offset(-20, 0));
    await rightFinger.moveBy(const Offset(20, 0));
    await tester.pump(const Duration(milliseconds: 16));

    expect(viewerScale(tester), greaterThan(1));
    await leftFinger.up();
    await rightFinger.up();
    // Let the double-tap recognizer's timeout elapse so the test leaves no
    // pending timers behind.
    await tester.pump(const Duration(milliseconds: 350));
  });

  test('clampFullscreenPan lets a centered zoom pan to the right edge', () {
    const viewport = Size(800, 600);
    const scale = 2.0;
    const centered = Offset(-400, -300);
    expect(
      clampFullscreenPan(viewport, scale, centered + const Offset(-80, 0)),
      const Offset(-480, -300),
    );
    expect(
      clampFullscreenPan(viewport, scale, const Offset(-900, 50)),
      const Offset(-800, 0),
    );
  });

  testWidgets('single-finger drag pans the photo while zoomed', (tester) async {
    await pumpHost(tester);
    await doubleTapViewer(tester);
    expect(viewerScale(tester), closeTo(2, 0.001));
    final panBefore = viewerPan(tester);

    await tester.drag(find.byType(InteractiveViewer), const Offset(60, 40));
    await tester.pump();

    expect(viewerScale(tester), closeTo(2, 0.001));
    final panAfter = viewerPan(tester);
    expect(panAfter.dx, closeTo(panBefore.dx + 60, 0.001));
    expect(panAfter.dy, closeTo(panBefore.dy + 40, 0.001));
    // Let the double-tap recognizer's countdown elapse so the test leaves no
    // pending timers behind.
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets(
    'a left drag after a centered zoom still reveals the right side',
    (tester) async {
      await pumpHost(tester);
      await doubleTapViewer(tester);
      expect(viewerScale(tester), closeTo(2, 0.001));
      final panBefore = viewerPan(tester);
      final viewport = tester.getSize(find.byType(InteractiveViewer));
      // Centered 2x zoom sits on the old symmetric clamp's left wall
      // (`-width/2`). A left drag must still move the photo so the right
      // edge can enter the viewport.
      expect(panBefore.dx, closeTo(-viewport.width / 2, 1));

      await tester.drag(find.byType(InteractiveViewer), const Offset(-80, 0));
      await tester.pump();

      final panAfter = viewerPan(tester);
      expect(panAfter.dx, lessThan(panBefore.dx - 1));
      expect(panAfter.dx, greaterThanOrEqualTo(viewport.width * (1 - 2)));
      await tester.pump(const Duration(milliseconds: 350));
    },
  );

  testWidgets('the finger left behind by a pinch keeps panning the photo', (
    tester,
  ) async {
    await pumpHost(tester);
    final center = tester.getCenter(find.byType(InteractiveViewer));

    final leftFinger = await tester.startGesture(center - const Offset(40, 0));
    await tester.pump();
    final rightFinger = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();
    await leftFinger.moveBy(const Offset(-20, 0));
    await rightFinger.moveBy(const Offset(20, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(viewerScale(tester), closeTo(1.5, 0.001));

    // Lift one finger: the remaining finger never produces a fresh down, so
    // the pan must adopt it on the next move or zoomed corners are lost.
    final panBefore = viewerPan(tester);
    await rightFinger.up();
    await tester.pump();
    await leftFinger.moveBy(const Offset(30, 0));
    await tester.pump();

    final panAfter = viewerPan(tester);
    expect(panAfter.dx, closeTo(panBefore.dx + 30, 0.001));
    expect(panAfter.dy, closeTo(panBefore.dy, 0.001));

    await leftFinger.up();
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets(
    'wraps the initial photo in a Hero only when a hero tag is given',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppStrings.supportedLocales,
            localizationsDelegates: const [
              AppStrings.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: CaptureFullscreenScreen(
              photos: [CaptureFullscreenPhoto.resolved(path: '/photo.jpg')],
              heroTag: 'capture-photo-1',
            ),
          ),
        ),
      );
      await tester.pump();

      final hero = tester.widget<Hero>(find.byType(Hero));
      expect(hero.tag, 'capture-photo-1');
    },
  );

  testWidgets('no hero is wrapped when the page opens without a hero tag', (
    tester,
  ) async {
    await pumpHost(tester);
    expect(find.byType(Hero), findsNothing);
  });

  testWidgets('vertical drag past the threshold dismisses the viewer', (
    tester,
  ) async {
    await pumpHost(tester);
    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byType(CaptureFullscreenScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('fast fling below the distance threshold still dismisses', (
    tester,
  ) async {
    await pumpHost(tester);
    await tester.fling(
      find.byType(InteractiveViewer),
      const Offset(0, 80),
      1500,
    );
    await tester.pumpAndSettle();
    expect(find.byType(CaptureFullscreenScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('short drag animates back instead of dismissing', (tester) async {
    await pumpHost(tester);
    await tester.drag(find.byType(InteractiveViewer), const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(find.byType(CaptureFullscreenScreen), findsOneWidget);
  });

  testWidgets('tap toggles chrome and the close button pops', (tester) async {
    await pumpHost(tester);
    final chrome = find.byKey(const Key('fullscreen-chrome'));
    expect(tester.widget<AnimatedOpacity>(chrome).opacity, 0);

    await tester.tap(find.byType(InteractiveViewer));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(chrome).opacity, 1);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(CaptureFullscreenScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  group('contentRectFillScale', () {
    test('falls back to 2x when the content rect is unknown', () {
      expect(contentRectFillScale(const Size(800, 600), Size.zero), 2.0);
      expect(
        contentRectFillScale(const Size(800, 600), const Size(800, 600)),
        2.0,
      );
    });

    test('closes the horizontal letterbox of a tall content rect', () {
      // Contain-fit of a 3:4 photo in 800×600 is 450×600 (side bars).
      final zoom = contentRectFillScale(
        const Size(800, 600),
        const Size(450, 600),
      );
      expect(zoom, closeTo(800 / 450, 0.001));
    });

    test('containsSize keeps the photo aspect inside the viewport', () {
      final fitted = containSize(const Size(800, 600), const Size(400, 300));
      expect(fitted.width, closeTo(800, 0.001));
      expect(fitted.height, closeTo(600, 0.001));
      final tall = containSize(const Size(800, 600), const Size(300, 400));
      expect(tall.width, closeTo(450, 0.001));
      expect(tall.height, closeTo(600, 0.001));
    });
  });

  testWidgets('rubber-band pan yields past the edge and snaps back', (
    tester,
  ) async {
    await pumpHost(tester);
    final center = tester.getCenter(find.byType(InteractiveViewer));

    final leftFinger = await tester.startGesture(center - const Offset(40, 0));
    await tester.pump();
    final rightFinger = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();
    await leftFinger.moveBy(const Offset(-40, 0));
    await rightFinger.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(viewerScale(tester), greaterThan(1.05));

    // Pull far past the right edge (pan.dx wants to go positive).
    final beforeEdge = viewerPan(tester);
    await rightFinger.up();
    await tester.pump();
    await leftFinger.moveBy(const Offset(200, 0));
    await tester.pump();
    final stretched = viewerPan(tester);
    // Rubber-band: past the wall the photo yields at 25% of the finger.
    expect(stretched.dx, lessThanOrEqualTo(0.5));
    expect(stretched.dx, greaterThan(beforeEdge.dx));

    // Release: the stretch relaxes back onto the legal range.
    await leftFinger.up();
    await tester.pumpAndSettle();
    final settled = viewerPan(tester);
    expect(settled.dx, lessThanOrEqualTo(0.5));
    expect(
      settled.dx,
      greaterThanOrEqualTo(
        -tester.getSize(find.byType(InteractiveViewer)).width,
      ),
    );
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('fling release carries inertia then settles on a legal pan', (
    tester,
  ) async {
    await pumpHost(tester);
    final center = tester.getCenter(find.byType(InteractiveViewer));

    final leftFinger = await tester.startGesture(center - const Offset(40, 0));
    await tester.pump();
    final rightFinger = await tester.startGesture(center + const Offset(40, 0));
    await tester.pump();
    await leftFinger.moveBy(const Offset(-40, 0));
    await rightFinger.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await rightFinger.up();
    await tester.pump();

    // Build up horizontal pace, then release.
    final viewport = tester.getSize(find.byType(InteractiveViewer));
    await leftFinger.moveBy(const Offset(-30, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await leftFinger.moveBy(const Offset(-30, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await leftFinger.up();
    await tester.pump();
    await tester.pumpAndSettle();

    final settled = viewerPan(tester);
    final minPanX = viewport.width * (1 - viewerScale(tester));
    expect(settled.dx, greaterThanOrEqualTo(minPanX - 0.5));
    expect(settled.dx, lessThanOrEqualTo(0.5));
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets(
    'decoded portrait zoom fills the width, even after a tap on the margin',
    (tester) async {
      final bytes = await tester.runAsync(() async {
        final image = await createTestImage(width: 200, height: 600);
        try {
          return (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!.buffer.asUint8List();
        } finally {
          image.dispose();
        }
      });
      await pumpFullscreenPhoto(
        tester,
        CaptureFullscreenPhoto(
          id: 'portrait',
          previewImage: MemoryImage(bytes!),
          resolvePath: () async => null,
        ),
      );
      final viewer = find.byType(InteractiveViewer);
      await pumpUntilPhotoCondition(
        tester,
        condition: 'portrait frame',
        isSatisfied: () => hasDecodedImage(tester, viewer),
      );
      expect(tester.getSize(viewer), const Size(800, 600));
      await tester.tapAt(const Offset(20, 300));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(20, 300));
      await tester.pumpAndSettle();
      expect(viewerScale(tester), closeTo(4, 0.001));
      expect(viewerPan(tester).dx, closeTo(-1200, 0.5));
      await doubleTapViewer(tester);
      expect(viewerScale(tester), closeTo(1, 0.001));
    },
  );

  testWidgets('slow swipes crossing page boundaries release their pointers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2376);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);
    final photos = List.generate(
      4,
      (i) =>
          CaptureFullscreenPhoto(id: 'photo-$i', resolvePath: () async => null),
    );
    final sequence = CaptureFullscreenSequence(
      current: photos.first,
      loader: (direction, anchor) async =>
          direction == CaptureFullscreenDirection.older &&
              anchor == photos.first.id
          ? photos.skip(1).toList()
          : [],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppStrings.supportedLocales,
          localizationsDelegates: const [
            AppStrings.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: CaptureFullscreenScreen.sequence(sequence: sequence),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    for (final page in [1, 2, 3, 2]) {
      final reverse = page < controller.page!;
      final finger = await tester.startGesture(Offset(reverse ? 42 : 358, 440));
      for (var step = 1; step <= 17; step++) {
        await finger.moveBy(
          Offset(reverse ? 18 : -18, 0),
          timeStamp: Duration(milliseconds: 20 * step),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await finger.up(timeStamp: const Duration(milliseconds: 370));
      await tester.pumpAndSettle();
      expect(controller.page, page);
      final cancelled = await tester.startGesture(const Offset(202, 432));
      await cancelled.cancel();
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'full screen caps initial photo decode and requests more detail on zoom',
    (tester) async {
      await pumpHost(tester);
      ResizeImage target() =>
          tester.widget<Image>(fileImageForPath('/nonexistent-photo.jpg')).image
              as ResizeImage;
      final first = target();
      expect(first.policy, ResizeImagePolicy.fit);
      expect(first.width, lessThanOrEqualTo(2560));
      expect(first.height, first.width);
      await doubleTapViewer(tester);
      expect(target().width, greaterThan(first.width!));
      expect(target().height, lessThanOrEqualTo(4096));
    },
  );

  testWidgets('double tap falls back to 2x when no frame can be measured', (
    tester,
  ) async {
    // Geometry is owned by [contentRectFillScale] (covered above). This
    // pins the unmeasured fallback the host fixture (missing file, no
    // preview) actually hits: classic 2x both ways.
    await pumpHost(tester);
    await doubleTapViewer(tester);
    expect(viewerScale(tester), closeTo(2, 0.001));
    await doubleTapViewer(tester);
    expect(viewerScale(tester), closeTo(1, 0.001));
    await tester.pump(const Duration(milliseconds: 350));
  });
}
