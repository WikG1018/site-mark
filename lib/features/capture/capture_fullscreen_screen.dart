import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderImage;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitemark/features/capture/capture_fullscreen_sequence.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/platform/memory_pressure_coordinator.dart';

export 'package:sitemark/features/capture/capture_fullscreen_sequence.dart'
    show CaptureFullscreenPhoto;

/// Clamps [pan] for `screen = scale * local + pan` (top-left origin).
///
/// A symmetric 卤(scale-1)/2 range assumes a centered origin. After a
/// centered pinch or double-tap the translation already sits on that
/// range's negative wall, so a left drag cannot bring the right edge
/// of a full-width photo into view.
Offset clampFullscreenPan(
  Size viewport,
  double scale,
  Offset pan, {
  Size? photoSize,
}) {
  if (scale <= 1) {
    return Offset.zero;
  }
  final content = photoSize == null
      ? viewport
      : containSize(viewport, photoSize);
  double axis(double value, double extent, double fitted) {
    final centered = extent * (1 - scale) / 2;
    final travel = math.max(0.0, (fitted * scale - extent) / 2);
    return value.clamp(centered - travel, centered + travel);
  }

  return Offset(
    axis(pan.dx, viewport.width, content.width),
    axis(pan.dy, viewport.height, content.height),
  );
}

/// Double-tap zoom that closes the letterbox around a contain-fitted
/// [photoSize] inside [viewport] (fill the width). Falls back to the classic
/// 2x when the content rect is unknown or already fills the viewport.
double contentRectFillScale(Size viewport, Size photoSize) {
  if (photoSize.isEmpty) return 2.0;
  final fitted = viewport.width / photoSize.width;
  final contain = math.min(
    viewport.width / photoSize.width,
    viewport.height / photoSize.height,
  );
  if (contain == 0 || !contain.isFinite || !fitted.isFinite) return 2.0;
  final scale = fitted / contain;
  // No letterbox to close 鈥?keep classic 2x so double-tap still has a target.
  if (scale <= 1.05) return 2.0;
  return scale.clamp(1.2, 4.0);
}

/// Contain-fit size of [imageSize] inside [viewport].
Size containSize(Size viewport, Size imageSize) {
  if (imageSize.isEmpty) return viewport;
  final scale = math.min(
    viewport.width / imageSize.width,
    viewport.height / imageSize.height,
  );
  return Size(imageSize.width * scale, imageSize.height * scale);
}

/// Full-screen immersive photo viewer pushed from the detail image preview.
///
/// Supports a list of image paths so the user can swipe left/right between
/// adjacent captures. When only a single path is supplied the behaviour is
/// identical to the previous single-image viewer.
///
/// The page sits on a pure black [Scaffold] and enters
/// [SystemUiMode.immersiveSticky] while visible (restoring
/// [SystemUiMode.edgeToEdge] on dispose). Gestures:
///
/// - single tap toggles the transparent chrome [AppBar];
/// - double tap animates the [TransformationController] between 1x and 2x;
/// - while at 1x, a vertical drag moves the photo and can dismiss the route;
/// - while zoomed past 1x, a single finger pans the photo through the same
///   transformation controller as the pinch, including the finger a pinch
///   leaves behind;
/// - horizontal swipe (PageView) is only active when the current page is at 1x.
class CaptureFullscreenScreen extends ConsumerStatefulWidget {
  // The bounds assertion reads the runtime list length, so this constructor
  // cannot be const even though the widget itself is immutable.
  // ignore: prefer_const_constructors_in_immutables
  CaptureFullscreenScreen({
    super.key,
    required List<CaptureFullscreenPhoto> photos,
    this.initialIndex = 0,
    this.heroTag,
    this.heroFit = BoxFit.contain,
  }) : _photos = photos,
       sequence = null,
       assert(photos.isNotEmpty, 'photos must not be empty'),
       assert(initialIndex >= 0 && initialIndex < photos.length);

  const CaptureFullscreenScreen.sequence({
    super.key,
    required this.sequence,
    this.heroTag,
    this.heroFit = BoxFit.contain,
  }) : _photos = const [],
       initialIndex = 0;

  final List<CaptureFullscreenPhoto> _photos;
  final CaptureFullscreenSequence? sequence;

  List<CaptureFullscreenPhoto> get photos => sequence?.photos ?? _photos;

  /// Index of the photo that should be shown first.
  final int initialIndex;

  /// Hero tag for the initially shown photo, paired with the source page's
  /// `capture-photo-{id}` hero so opening fullscreen flies the photo over
  /// instead of covering it with an opaque route transition. `null` (no
  /// paired hero, e.g. non-ready records) falls back to the plain push.
  final String? heroTag;

  /// Framing the hero flight lands on ([BoxFit.cover] when the flight comes
  /// from a list thumbnail, [BoxFit.contain] from a detail preview). The
  /// fullscreen photo itself always renders contain; only the hero endpoint
  /// follows this fit so the shuttle and the tapped source agree on crop.
  final BoxFit heroFit;

  factory CaptureFullscreenScreen.fromPaths({
    Key? key,
    required List<String> paths,
    int initialIndex = 0,
  }) {
    return CaptureFullscreenScreen(
      key: key,
      photos: paths
          .map((path) => CaptureFullscreenPhoto.resolved(path: path))
          .toList(growable: false),
      initialIndex: initialIndex,
    );
  }

  /// Convenience constructor kept for existing single-image call sites.
  factory CaptureFullscreenScreen.single({
    Key? key,
    required String path,
    ImageProvider<Object>? previewImage,
  }) {
    return CaptureFullscreenScreen(
      key: key,
      photos: [
        CaptureFullscreenPhoto.resolved(path: path, previewImage: previewImage),
      ],
      initialIndex: 0,
    );
  }

  @override
  ConsumerState<CaptureFullscreenScreen> createState() =>
      _CaptureFullscreenScreenState();
}

class _CaptureFullscreenScreenState
    extends ConsumerState<CaptureFullscreenScreen>
    with TickerProviderStateMixin {
  static const double _dismissThreshold = 120;
  static const double _dismissVelocity = 700;
  static const double _dragShrinkFactor = 600;
  static const double _minDragScale = 0.7;
  static const int _prefetchEdgeDistance = 2;
  static const double _maxZoomScale = 4;

  /// Raw two-finger pinch tracking. The pinch is driven from [Listener]
  /// pointer events rather than the scale gesture recognizer: the PageView's
  /// horizontal drag wins the gesture arena over the default scale
  /// recognizer, which made a two-finger pinch from 1x dead on arrival.
  final Map<int, Offset> _pinchPointers = {};
  double? _pinchStartSpan;
  double? _pinchStartScale;
  Offset? _pinchStartPan;
  Offset _pinchFocal = Offset.zero;
  bool _multiTouch = false;

  late final PageController _pageController;
  final Map<String, TransformationController> _transformationControllers = {};
  final Map<String, VoidCallback> _transformationListeners = {};
  final Map<String, GlobalKey> _frameKeys = {};
  final Map<String, Future<String?>> _pathFutures = {};
  bool _pruneScheduled = false;
  late final AnimationController _scaleController = AnimationController(
    vsync: this,
    duration: AppMotion.medium4,
  );
  late final AnimationController _dragController = AnimationController(
    vsync: this,
    duration: AppMotion.medium2,
  );
  late final AnimationController _panController = AnimationController(
    vsync: this,
    duration: AppMotion.long2,
  );
  Animation<Matrix4>? _scaleAnimation;
  Animation<double>? _dragAnimation;
  Animation<Offset>? _panInertiaAnimation;

  /// Frames of the current one-finger pan while zoomed; on release their
  /// velocity becomes fling inertia (or a rubber-band settle at the edges).
  VelocityTracker _panVelocityTracker = VelocityTracker.withKind(
    PointerDeviceKind.touch,
  );
  String? _panTargetPhotoId;
  double _panTargetScale = 1;

  /// Continuous dismiss-drag offset. Driven through a [ValueNotifier] so
  /// pointer-move frames only rebuild the current photo's transform, not the
  /// whole [PageView] tree.
  final ValueNotifier<double> _dragOffset = ValueNotifier(0);

  Offset? _doubleTapPosition;
  Size? _zoomImageSize;
  bool _zoomed = false;
  bool _chromeVisible = false;
  int _currentPage = 0;
  String? _currentPhotoId;
  String? _scaleTargetPhotoId;
  int _sequenceGeneration = 0;

  /// ID of the photo this screen was opened with. Snapshotted because
  /// `widget.photos` is live for the `.sequence` constructor: once adjacent
  /// records arrive, indexing it no longer yields the entry photo.
  String? _entryPhotoId;
  late List<CaptureFullscreenPhoto> _photos;
  VoidCallback? _releaseDetach;

  TransformationController _controllerFor(String photoId) {
    return _transformationControllers.putIfAbsent(photoId, () {
      _schedulePagePrune();
      final controller = TransformationController();
      void listener() => _onTransformChanged(photoId);
      _transformationListeners[photoId] = listener;
      controller.addListener(listener);
      return controller;
    });
  }

  // PageView discards the page widgets, but the viewer owns their transforms
  // and path futures. Keep a small back-swipe window and any mounted page
  // (including a frame temporarily reparented during a Hero transition).
  void _schedulePagePrune() {
    if (_pruneScheduled) return;
    _pruneScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pruneScheduled = false;
      if (!mounted) return;
      final keep = <String>{
        for (
          var i = _currentPage - _prefetchEdgeDistance;
          i <= _currentPage + _prefetchEdgeDistance;
          i++
        )
          if (i >= 0 && i < _photos.length) _photos[i].id,
      };
      _transformationControllers.removeWhere((id, controller) {
        if (keep.contains(id) || _frameKeys[id]?.currentContext != null) {
          return false;
        }
        final listener = _transformationListeners.remove(id);
        if (listener != null) controller.removeListener(listener);
        controller.dispose();
        _frameKeys.remove(id);
        _pathFutures.remove(id);
        return true;
      });
    });
  }

  @override
  void initState() {
    super.initState();
    _photos = List.of(widget.photos);
    _currentPage = widget.initialIndex;
    _entryPhotoId = _photos[widget.initialIndex].id;
    _currentPhotoId = _photos[widget.initialIndex].id;
    _pageController = PageController(initialPage: widget.initialIndex);
    widget.sequence?.addListener(_onSequenceChanged);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _scaleController.addListener(() {
      final animation = _scaleAnimation;
      final targetPhotoId = _scaleTargetPhotoId;
      if (animation != null && targetPhotoId != null) {
        _controllerFor(targetPhotoId).value = animation.value;
      }
    });
    _dragController.addListener(() {
      final animation = _dragAnimation;
      if (animation != null) _dragOffset.value = animation.value;
    });
    _panController.addListener(() {
      final animation = _panInertiaAnimation;
      final photoId = _panTargetPhotoId;
      if (animation == null || photoId == null) return;
      _controllerFor(photoId).value = _composeTransform(
        _panTargetScale,
        animation.value,
      );
    });

    final controller = ref.read(memoryPressureControllerProvider);
    _releaseDetach = controller.attachRelease(() {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? false) {
        Navigator.of(context).maybePop();
      }
    });

    if (widget.sequence != null) {
      _scheduleAdjacentPrefetch();
    }
  }

  @override
  void didUpdateWidget(covariant CaptureFullscreenScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sequence == widget.sequence) return;
    oldWidget.sequence?.removeListener(_onSequenceChanged);
    oldWidget.sequence?.dispose();
    widget.sequence?.addListener(_onSequenceChanged);
    _scaleController.stop();
    _scaleAnimation = null;
    _scaleTargetPhotoId = null;
    _resetGestures();
    _sequenceGeneration++;
    _resetPhotoCachesForSequence();
    _photos = List<CaptureFullscreenPhoto>.of(widget.photos);
    _currentPage = widget.initialIndex;
    _entryPhotoId = _photos[widget.initialIndex].id;
    _currentPhotoId = _photos[widget.initialIndex].id;
    _zoomed = false;
    _dragOffset.value = 0;
    if (_pageController.hasClients) {
      _pageController.jumpToPage(widget.initialIndex);
    }
    if (widget.sequence != null) {
      _scheduleAdjacentPrefetch();
    }
  }

  @override
  void dispose() {
    _releaseDetach?.call();
    widget.sequence?.removeListener(_onSequenceChanged);
    widget.sequence?.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _scaleController.dispose();
    _dragController.dispose();
    _panController.dispose();
    _dragOffset.dispose();
    _pageController.dispose();
    _disposePhotoControllers();
    super.dispose();
  }

  void _disposePhotoControllers() {
    for (final entry in _transformationControllers.entries) {
      final listener = _transformationListeners[entry.key];
      if (listener != null) entry.value.removeListener(listener);
      entry.value.dispose();
    }
    _transformationControllers.clear();
    _transformationListeners.clear();
  }

  void _resetPhotoCachesForSequence() {
    final retiredControllers = _transformationControllers.entries
        .map((entry) {
          final listener = _transformationListeners[entry.key];
          if (listener != null) entry.value.removeListener(listener);
          return entry.value;
        })
        .toList(growable: false);
    _transformationControllers.clear();
    _transformationListeners.clear();
    _frameKeys.clear();
    _pathFutures.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in retiredControllers) {
        controller.dispose();
      }
    });
  }

  void _onSequenceChanged() {
    if (!mounted) return;
    final sequence = widget.sequence;
    if (sequence == null) return;
    // Loading, errors and batches of skipped files also notify. They can
    // change retry controls, but never reorder the existing photo list.
    if (sequence.photos.length == _photos.length) {
      setState(() {});
      _scheduleAdjacentPrefetch();
      return;
    }
    final nextPhotos = List<CaptureFullscreenPhoto>.of(sequence.photos);
    final oldFirstId = _photos.first.id;
    final prependCount = nextPhotos.indexWhere(
      (photo) => photo.id == oldFirstId,
    );
    final currentPhotoId = _currentPhotoId;
    final nextCurrentPage = currentPhotoId == null
        ? _currentPage
        : nextPhotos.indexWhere((photo) => photo.id == currentPhotoId);
    final hasPrepend = prependCount > 0;
    final canCorrectPixels = hasPrepend && _pageController.hasClients;
    final correctedPixels = canCorrectPixels
        ? _pageController.position.pixels +
              prependCount * _pageController.position.viewportDimension
        : null;

    // Replace the backing list and correct pixels synchronously before the
    // next build. This keeps a fractional swipe on the exact same visible
    // pixels and avoids building the old index with a newly prepended photo.
    _photos = nextPhotos;
    if (correctedPixels != null) {
      final position = _pageController.position;
      position.hold(() {});
      position.correctPixels(correctedPixels);
    }
    setState(() {
      if (nextCurrentPage >= 0) _currentPage = nextCurrentPage;
    });
    _scheduleAdjacentPrefetch();
  }

  void _maybeLoadAdjacent(int index) {
    final sequence = widget.sequence;
    if (sequence == null || _photos.isEmpty) return;
    if (index <= _prefetchEdgeDistance) {
      unawaited(sequence.loadNewer());
    }
    if (index >= _photos.length - 1 - _prefetchEdgeDistance) {
      unawaited(sequence.loadOlder());
    }
  }

  /// Adjacent prefetch holds until the entry transition finishes: a prepend
  /// that lands mid-flight shifts every index and re-parents the flying
  /// Hero, which ghosts the entry photo (the shuttle flies while the real
  /// page renders in place). Waiting for the route animation also keeps
  /// decode work off the transition frames.
  void _scheduleAdjacentPrefetch() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null || animation.isCompleted) {
        _maybeLoadAdjacent(_currentPage);
        return;
      }
      void onStatus(AnimationStatus status) {
        if (status != AnimationStatus.completed) return;
        animation.removeStatusListener(onStatus);
        if (mounted) _maybeLoadAdjacent(_currentPage);
      }

      animation.addStatusListener(onStatus);
    });
  }

  void _onPageChanged(int index) {
    if (index < 0 || index >= _photos.length) return;
    _scaleController.stop();
    _scaleAnimation = null;
    _scaleTargetPhotoId = null;
    _resetGestures();
    final photoId = _photos[index].id;
    final zoomed = _controllerFor(photoId).value.getMaxScaleOnAxis() > 1.01;
    widget.sequence?.select(photoId);
    setState(() {
      _currentPage = index;
      _currentPhotoId = photoId;
      _zoomed = zoomed;
      _dragOffset.value = 0;
    });
    _schedulePagePrune();
    _maybeLoadAdjacent(index);
  }

  void _onTransformChanged(String photoId) {
    if (photoId != _currentPhotoId) return;
    final zoomed = _controllerFor(photoId).value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  /// Gestures drive the [InteractiveViewer]'s controller directly (the viewer
  /// itself has both pan and scale disabled), so a two-finger pinch works
  /// from 1x 鈥?previously the viewer pinned the transform at 1x until a
  /// double tap zoomed in first.
  (double, Offset) _decomposeTransform(Matrix4 value) =>
      (value.getMaxScaleOnAxis(), Offset(value.storage[12], value.storage[13]));

  Matrix4 _composeTransform(double scale, Offset pan) => Matrix4.identity()
    ..translateByDouble(pan.dx, pan.dy, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);

  Offset _clampPan(double scale, Offset pan) {
    final size = context.size;
    if (size == null) return pan;
    return clampFullscreenPan(size, scale, pan, photoSize: _zoomImageSize);
  }

  void _stopInertia() {
    _panInertiaAnimation = null;
    _panTargetPhotoId = null;
    _panController.stop();
  }

  void _resetGestures() {
    _stopInertia();
    _dragController.stop();
    _dragAnimation = null;
    _pinchPointers.clear();
    _pinchStartSpan = null;
    _pinchStartScale = null;
    _pinchStartPan = null;
    _multiTouch = false;
    _doubleTapPosition = null;
    _zoomImageSize = null;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pinchPointers.length >= 2) return;
    _stopInertia();
    _panVelocityTracker = VelocityTracker.withKind(event.kind);
    _pinchPointers[event.pointer] = event.localPosition;
    if (_pinchPointers.length == 2) {
      _pinchStart(_pinchPointers.values.toList());
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!_pinchPointers.containsKey(event.pointer)) return;
    // Read the previous sample before overwriting it: [_panUpdate] needs the
    // true finger delta, not a zero step against the position just stored.
    final previous = _pinchPointers[event.pointer];
    _pinchPointers[event.pointer] = event.localPosition;
    if (_pinchPointers.length == 2) {
      _pinchUpdate(_pinchPointers.values.toList());
    } else if (_pinchPointers.length == 1 && _zoomed && !_multiTouch) {
      _panUpdate(event, previous);
    }
  }

  /// One-finger pan while zoomed, driven through the same controller as the
  /// pinch. The InteractiveViewer keeps pan disabled so its recognizer never
  /// fights the PageView swipe or the dismiss drag at 1x.
  void _panUpdate(PointerMoveEvent event, Offset? previous) {
    final photoId = _currentPhotoId;
    if (photoId == null || previous == null) return;
    final delta = event.localPosition - previous;
    if (delta == Offset.zero) return;
    final (scale, pan) = _decomposeTransform(_controllerFor(photoId).value);
    // Rubber-band: past the content edge the photo yields at a quarter of
    // the finger's pace, so the boundary is felt without a hard stop.
    final raw = pan + delta;
    final clamped = _clampPan(scale, raw);
    final overscroll = raw - clamped;
    final rubber = clamped + overscroll * 0.25;
    _controllerFor(photoId).value = _composeTransform(scale, rubber);
    // Sample the true (unclamped) finger pace for release inertia; the
    // event's time stamp stands in for a high-res sample clock so test
    // synthesizer frames still accumulate.
    _panVelocityTracker.addPosition(
      event.timeStamp,
      Offset(rubber.dx, rubber.dy),
    );
  }

  void _onPointerUpOrCancel(PointerEvent event) {
    if (_pinchPointers.remove(event.pointer) == null) return;
    if (_pinchPointers.length < 2) {
      final photoId = _currentPhotoId;
      if (photoId != null && !_multiTouch && _zoomed) {
        _settlePan(photoId, cancelled: event is PointerCancelEvent);
      }
      if (_multiTouch) _pinchEnd();
    }
  }

  /// Release physics for the zoomed pan: fling carries inertia (a
  /// friction-clamped decay in real pixels), a slow release at an edge snaps
  /// back, and a still finger just relaxes any rubber-band stretch.
  void _settlePan(String photoId, {required bool cancelled}) {
    final velocity = _panVelocityTracker.getVelocity();
    final speed = velocity.pixelsPerSecond.distance;
    final (scale, pan) = _decomposeTransform(_controllerFor(photoId).value);
    final clamped = _clampPan(scale, pan);
    Offset end;
    if ((pan - clamped).distance > 0.5) {
      // Rubber-band stretch must relax 鈥?even when the finger was still.
      end = clamped;
    } else if (!cancelled && speed > 300) {
      final fling = clamped + velocity.pixelsPerSecond * 0.18;
      end = _clampPan(scale, fling);
    } else {
      end = clamped;
    }
    if (MediaQuery.disableAnimationsOf(context) || end == pan) {
      _controllerFor(photoId).value = _composeTransform(scale, end);
      return;
    }
    _panTargetPhotoId = photoId;
    _panTargetScale = scale;
    final inertia = Tween<Offset>(begin: pan, end: end).animate(
      _panController.drive(CurveTween(curve: AppMotion.springSnapBack)),
    );
    _panInertiaAnimation = inertia;
    _panController.forward(from: 0).whenCompleteOrCancel(() {
      if (!mounted || _panInertiaAnimation != inertia) return;
      // Settle any residual: a fling that lands mid-air must still end on a
      // legal (edge-touching) pan.
      final (finalScale, finalPan) = _decomposeTransform(
        _controllerFor(photoId).value,
      );
      _controllerFor(photoId).value = _composeTransform(
        finalScale,
        _clampPan(finalScale, finalPan),
      );
      _panInertiaAnimation = null;
      _panTargetPhotoId = null;
    });
  }

  /// Begins a two-finger pinch from whatever scale the photo currently has 鈥?  /// importantly including 1x.
  void _pinchStart(List<Offset> pointers) {
    final photoId = _currentPhotoId;
    if (photoId == null) return;
    _scaleController.stop();
    _dragController.stop();
    _dragOffset.value = 0;
    _zoomImageSize = _decodedPhotoSize();
    final (scale, pan) = _decomposeTransform(_controllerFor(photoId).value);
    _pinchStartSpan = (pointers[0] - pointers[1]).distance;
    _pinchStartScale = scale;
    _pinchStartPan = pan;
    _pinchFocal = (pointers[0] + pointers[1]) / 2;
    setState(() => _multiTouch = true);
  }

  void _pinchUpdate(List<Offset> pointers) {
    final photoId = _currentPhotoId;
    final startSpan = _pinchStartSpan;
    final startScale = _pinchStartScale;
    final startPan = _pinchStartPan;
    if (photoId == null || startSpan == null || startScale == null) return;
    if (startPan == null) return;
    final span = (pointers[0] - pointers[1]).distance;
    if (span == 0 || startSpan == 0) return;
    final scale = (startScale * span / startSpan).clamp(1.0, _maxZoomScale);
    final focal = (pointers[0] + pointers[1]) / 2;
    // Keep the point under the pinch focal stationary, then follow the focal
    // (finger midpoint) so the gesture feels anchored to the fingers.
    final ratio = scale / startScale;
    final pan = focal - (_pinchFocal - startPan) * ratio;
    _controllerFor(photoId).value = _composeTransform(
      scale,
      _clampPan(scale, pan),
    );
  }

  void _pinchEnd() {
    final photoId = _currentPhotoId;
    if (photoId != null) {
      final zoomed = _controllerFor(photoId).value.getMaxScaleOnAxis() > 1.01;
      if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
    }
    _pinchStartSpan = null;
    _pinchStartScale = null;
    _pinchStartPan = null;
    setState(() => _multiTouch = false);
  }

  /// Read the actual oriented pixels once per zoom gesture. The expanding
  /// frame's own bounds include the black margins. The target paints last,
  /// so use the preview only while the target is still decoding.
  Size? _decodedPhotoSize() {
    Size? size;
    void read(RenderObject node) {
      if (node is RenderImage) {
        final image = node.image;
        if (image != null) {
          size = Size(image.width.toDouble(), image.height.toDouble());
        }
      } else {
        node.visitChildren(read);
      }
    }

    final frame = _frameKeys[_currentPhotoId]?.currentContext
        ?.findRenderObject();
    if (frame != null) read(frame);
    return size;
  }

  void _handleDoubleTap() {
    final targetPhotoId = _currentPhotoId;
    if (targetPhotoId == null) return;
    final current = _controllerFor(targetPhotoId).value;
    final Matrix4 end;
    if (current.getMaxScaleOnAxis() > 1.01) {
      end = Matrix4.identity();
    } else {
      final size = context.size;
      final focal =
          _doubleTapPosition ??
          (size == null ? Offset.zero : size.center(Offset.zero));
      // Double-tap zooms to the photo's content rect (the exact letterboxed
      // fit), so the second tap lands on what the user pointed at instead of
      // an arbitrary 2x.
      final pixels = _zoomImageSize = _decodedPhotoSize();
      final zoom = size == null || pixels == null
          ? 2.0
          : contentRectFillScale(size, pixels);
      end = _composeTransform(zoom, _clampPan(zoom, focal * (1 - zoom)));
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _controllerFor(targetPhotoId).value = end;
      return;
    }
    _scaleAnimation = Matrix4Tween(begin: current, end: end).animate(
      _scaleController.drive(CurveTween(curve: AppMotion.springScaleSettle)),
    );
    _scaleTargetPhotoId = targetPhotoId;
    _scaleController.forward(from: 0);
  }

  void _onVerticalDragStart(DragStartDetails details) {
    _dragController.stop();
    _dragAnimation = null;
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    _dragOffset.value += details.delta.dy;
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final offset = _dragOffset.value;
    if (offset.abs() > _dismissThreshold || velocity.abs() > _dismissVelocity) {
      Navigator.of(context).pop();
      return;
    }
    _restoreDismissOffset();
  }

  void _restoreDismissOffset() {
    final offset = _dragOffset.value;
    if (offset == 0) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _dragOffset.value = 0;
      return;
    }
    _dragAnimation = Tween<double>(begin: offset, end: 0).animate(
      _dragController.drive(CurveTween(curve: AppMotion.springSnapBack)),
    );
    _dragController.forward(from: 0);
  }

  bool get _showNewerRetry {
    final sequence = widget.sequence;
    return sequence != null &&
        sequence.newerError != null &&
        _currentPage <= _prefetchEdgeDistance;
  }

  bool get _showOlderRetry {
    final sequence = widget.sequence;
    return sequence != null &&
        sequence.olderError != null &&
        _currentPage >= _photos.length - 1 - _prefetchEdgeDistance;
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // A page can cease being current before pointer-up. The listener
          // must outlive its changing children, including a cancelled swipe.
          Listener(
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUpOrCancel,
            onPointerCancel: _onPointerUpOrCancel,
            child: PageView.builder(
              controller: _pageController,
              itemCount: _photos.length,
              onPageChanged: _onPageChanged,
              // Only allow horizontal swipe when not zoomed and not pinching.
              physics: _zoomed || _multiTouch
                  ? const NeverScrollableScrollPhysics()
                  : const PageScrollPhysics(),
              itemBuilder: (context, index) {
                final photo = _photos[index];
                final preview = photo.previewImage;
                final transformController = _controllerFor(photo.id);
                // The photo this screen was opened with flies in from the
                // source page's `capture-photo-{id}` hero when one is provided;
                // adjacent and hero-less photos render without a Hero. The
                // entry photo is matched BY SNAPSHOT ID, not by index:
                // prepending adjacent records shifts every index, and pinning
                // the hero to `initialIndex` moves the tag onto a different
                // photo mid-flight, leaving the real entry photo rendered in
                // place under the flying shuttle (a double image).
                final heroForThisPage = photo.id == _entryPhotoId
                    ? widget.heroTag
                    : null;
                final frame = _FullscreenPhotoFrame(
                  key: ValueKey(
                    'fullscreen-path-$_sequenceGeneration-${photo.id}',
                  ),
                  previewImage: preview,
                  pathFuture: _pathFutures.putIfAbsent(
                    photo.id,
                    photo.resolvePath,
                  ),
                  initialPath: photo.initialPath,
                  zoomed: index == _currentPage && _zoomed,
                  missingPhoto: _missingPhoto(context),
                );
                // Plain Hero endpoint. No placeholderBuilder and no custom
                // shuttle: the destination photo must stay hidden while the
                // source's CapturePhotoHero shuttle flies, otherwise the two
                // copies read as a ghosted double-image. The entry photo is
                // matched BY SNAPSHOT ID, not by index 鈥?prepending adjacent
                // records shifts every index and would retarget the tag.
                final heroFrame = heroForThisPage == null
                    ? frame
                    : Hero(tag: heroForThisPage, child: frame);

                return KeyedSubtree(
                  key: ValueKey(
                    'fullscreen-photo-instance-$_sequenceGeneration-${photo.id}',
                  ),
                  child: KeyedSubtree(
                    key: Key('fullscreen-photo-id-${photo.id}'),
                    child: GestureDetector(
                      key: Key('fullscreen-photo-$index'),
                      onTap: _toggleChrome,
                      onDoubleTapDown: (details) =>
                          _doubleTapPosition = details.localPosition,
                      onDoubleTap: index == _currentPage
                          ? _handleDoubleTap
                          : null,
                      onVerticalDragStart:
                          (!_zoomed && !_multiTouch && index == _currentPage)
                          ? _onVerticalDragStart
                          : null,
                      onVerticalDragUpdate:
                          (!_zoomed && !_multiTouch && index == _currentPage)
                          ? _onVerticalDragUpdate
                          : null,
                      onVerticalDragEnd:
                          (!_zoomed && !_multiTouch && index == _currentPage)
                          ? _onVerticalDragEnd
                          : null,
                      onVerticalDragCancel: index == _currentPage
                          ? _restoreDismissOffset
                          : null,
                      // Only the current page listens to the dismiss drag;
                      // adjacent PageView children stay static so a drag
                      // frame does not rebuild two extra photo trees.
                      child: index != _currentPage
                          ? InteractiveViewer(
                              key: Key('fullscreen-viewer-$index'),
                              transformationController: transformController,
                              panEnabled: false,
                              scaleEnabled: false,
                              child: Center(
                                child: Semantics(
                                  label: strings.fullscreenPhotoSemantics,
                                  liveRegion: false,
                                  child: KeyedSubtree(
                                    key: _frameKeys.putIfAbsent(
                                      photo.id,
                                      () => GlobalKey(
                                        debugLabel:
                                            'fullscreen-photo-frame-${photo.id}',
                                      ),
                                    ),
                                    child: heroFrame,
                                  ),
                                ),
                              ),
                            )
                          : ValueListenableBuilder<double>(
                              valueListenable: _dragOffset,
                              builder: (context, dragOffset, photo) {
                                final dragScale =
                                    (1 - dragOffset.abs() / _dragShrinkFactor)
                                        .clamp(_minDragScale, 1.0);
                                return Transform.translate(
                                  offset: Offset(0, dragOffset),
                                  child: Transform.scale(
                                    scale: dragScale,
                                    child: photo,
                                  ),
                                );
                              },
                              child: InteractiveViewer(
                                key: Key('fullscreen-viewer-$index'),
                                transformationController: transformController,
                                panEnabled: false,
                                scaleEnabled: false,
                                child: Center(
                                  child: Semantics(
                                    label: strings.fullscreenPhotoSemantics,
                                    liveRegion: true,
                                    child: KeyedSubtree(
                                      key: _frameKeys.putIfAbsent(
                                        photo.id,
                                        () => GlobalKey(
                                          debugLabel:
                                              'fullscreen-photo-frame-${photo.id}',
                                        ),
                                      ),
                                      child: heroFrame,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (_showNewerRetry)
            _edgeRetry(
              key: const Key('fullscreen-newer-retry'),
              alignment: Alignment.centerLeft,
              icon: Icons.chevron_left,
              onPressed: widget.sequence!.retryNewer,
              tooltip: strings.loadMoreFailedRetry,
            ),
          if (_showOlderRetry)
            _edgeRetry(
              key: const Key('fullscreen-older-retry'),
              alignment: Alignment.centerRight,
              icon: Icons.chevron_right,
              onPressed: widget.sequence!.retryOlder,
              tooltip: strings.loadMoreFailedRetry,
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedOpacity(
              key: const Key('fullscreen-chrome'),
              opacity: _chromeVisible ? 1 : 0,
              duration: AppMotion.durationOf(context, AppMotion.short4),
              child: IgnorePointer(
                ignoring: !_chromeVisible,
                child: SafeArea(
                  child: AppBar(
                    backgroundColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    automaticallyImplyLeading: false,
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _missingPhoto(BuildContext context) {
    return Center(
      child: Icon(
        Icons.broken_image_outlined,
        size: 64,
        color: Theme.of(context).colorScheme.error,
      ),
    );
  }

  Widget _edgeRetry({
    required Key key,
    required Alignment alignment,
    required IconData icon,
    required VoidCallback onPressed,
    required String tooltip,
  }) {
    return Align(
      alignment: alignment,
      child: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: IconButton.filledTonal(
          key: key,
          onPressed: onPressed,
          tooltip: tooltip,
          icon: Icon(icon),
        ),
      ),
    );
  }
}

class _FullscreenPhotoFrame extends StatefulWidget {
  const _FullscreenPhotoFrame({
    super.key,
    required this.previewImage,
    required this.pathFuture,
    required this.initialPath,
    required this.zoomed,
    required this.missingPhoto,
  });

  final ImageProvider<Object>? previewImage;
  final Future<String?> pathFuture;
  final String? initialPath;
  final bool zoomed;
  final Widget missingPhoto;

  @override
  State<_FullscreenPhotoFrame> createState() => _FullscreenPhotoFrameState();
}

class _FullscreenPhotoFrameState extends State<_FullscreenPhotoFrame> {
  bool _previewFailed = false;
  String? _failedTargetPath;
  String? _displayedPath;

  @override
  void didUpdateWidget(covariant _FullscreenPhotoFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewImage != widget.previewImage) {
      _previewFailed = false;
    }
    if (oldWidget.pathFuture != widget.pathFuture) {
      _failedTargetPath = null;
      _displayedPath = null;
    }
  }

  void _markPreviewFailed() {
    if (_previewFailed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_previewFailed) {
        setState(() => _previewFailed = true);
      }
    });
  }

  void _markTargetFailed(String path) {
    if (_failedTargetPath == path) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _failedTargetPath != path) {
        setState(() => _failedTargetPath = path);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.previewImage;
    // Decode only for the display while swiping. A zoom requests a separate
    // higher-resolution entry; gapless playback retains the previous pixels.
    final screen =
        MediaQuery.sizeOf(context).longestSide *
        MediaQuery.devicePixelRatioOf(context);
    final maxSide = widget.zoomed ? 4096 : screen.ceil().clamp(1024, 2560);
    return FutureBuilder<String?>(
      future: widget.pathFuture,
      initialData: widget.initialPath,
      builder: (context, snapshot) {
        final path = snapshot.data;
        final previewUnavailable = preview == null || _previewFailed;
        final targetUnavailable = path == null
            ? snapshot.connectionState == ConnectionState.done
            : _failedTargetPath == path;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (preview != null)
              Image(
                image: preview,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                errorBuilder: (context, error, stackTrace) {
                  _markPreviewFailed();
                  return const SizedBox.shrink();
                },
              ),
            if (path != null)
              Image(
                image: ResizeImage(
                  FileImage(File(path)),
                  width: maxSide,
                  height: maxSide,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.contain,
                gaplessPlayback: true,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  // A higher-resolution provider starts with a null frame.
                  // Do not fade out the pixels kept by gaplessPlayback.
                  if (frame != null) _displayedPath = path;
                  if (wasSynchronouslyLoaded) return child;
                  return AnimatedOpacity(
                    opacity: _displayedPath == path ? 1 : 0,
                    duration: AppMotion.durationOf(context, AppMotion.short4),
                    curve: AppMotion.standard,
                    child: child,
                  );
                },
                errorBuilder: (context, error, stackTrace) {
                  _markTargetFailed(path);
                  return const SizedBox.shrink();
                },
              ),
            if (previewUnavailable && targetUnavailable) widget.missingPhoto,
          ],
        );
      },
    );
  }
}
