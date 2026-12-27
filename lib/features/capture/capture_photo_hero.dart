import 'dart:io';
import 'dart:ui' show lerpDouble;
import 'package:sitemark/design_tokens.dart';

import 'package:flutter/material.dart';

/// Flight layer for record-photo Heroes.
///
/// Only the flight *source* (list thumbnail) supplies this shuttle. Photo
/// endpoints (detail / fullscreen) stay on a plain [Hero] with the default
/// placeholder — painting the destination child under the shuttle is what
/// produces the ghosted double-image during the flight.
///
/// Paint one decoded frame, blending the crop rather than blending pixels.
Widget capturePhotoHeroFlightShuttle({
  required String path,
  required BuildContext flightContext,
  required Animation<double> animation,
  ImageProvider<Object>? thumbnail,
}) {
  final provider = CapturePhotoHero.flightProvider(flightContext, path);
  return ClipRRect(
    key: const Key('capture-photo-hero-flight'),
    borderRadius: const BorderRadius.all(AppRadius.sm),
    child: Flow(
      delegate: _PhotoCrop(animation),
      children: [
        Image(
          image: provider,
          frameBuilder: thumbnail == null
              ? null
              : CapturePhotoHero.whileDecoding(thumbnail),
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ],
    ),
  );
}

/// Measure the image unconstrained to get its true post-orientation aspect
/// ratio. Only paint changes during flight; no second codec or disk read.
class _PhotoCrop extends FlowDelegate {
  _PhotoCrop(this.progress) : super(repaint: progress);
  final Animation<double> progress;
  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints();
  @override
  void paintChildren(FlowPaintingContext context) {
    final pixels = context.getChildSize(0);
    if (pixels == null || pixels.isEmpty || context.size.isEmpty) return;
    final scale = photoFlightScale(pixels, context.size, progress.value);
    final origin =
        (context.size.center(Offset.zero) - pixels.center(Offset.zero) * scale);
    context.paintChild(
      0,
      transform: Matrix4.identity()
        ..translateByDouble(origin.dx, origin.dy, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1),
    );
  }

  @override
  bool shouldRepaint(_PhotoCrop oldDelegate) =>
      progress != oldDelegate.progress;
}

@visibleForTesting
double photoFlightScale(Size pixels, Size bounds, double progress) {
  final x = bounds.width / pixels.width;
  final y = bounds.height / pixels.height;
  return lerpDouble(x > y ? x : y, x > y ? y : x, progress.clamp(0.0, 1.0))!;
}

/// The list holds only small decodes. A tapped record shares a larger
/// provider between the flight and detail, with the thumbnail as first frame.
class CapturePhotoHero extends StatelessWidget {
  const CapturePhotoHero({
    super.key,
    required this.tag,
    required this.path,
    this.thumbnail,
    required this.child,
  });

  final String tag;
  final String path;
  final ImageProvider<Object>? thumbnail;
  final Widget child;

  static const thumbnailSide = 96.0;

  static ResizeImage thumbnailProvider(BuildContext context, String path) {
    // Preserve the original ratio and allow a 4:3 frame to cover the square.
    final edge =
        (thumbnailSide * MediaQuery.devicePixelRatioOf(context) * 4 / 3)
            .ceil()
            .clamp(192, 512);
    return ResizeImage(
      FileImage(File(path)),
      width: edge,
      height: edge,
      policy: ResizeImagePolicy.fit,
    );
  }

  static ResizeImage flightProvider(BuildContext context, String path) {
    final width = flightCacheWidth(context);
    return ResizeImage(
      FileImage(File(path)),
      width: width,
      height: (width * 2).clamp(1024, 3072),
      policy: ResizeImagePolicy.fit,
    );
  }

  /// Substitute, never overlay: the flight crop must see exactly one image.
  static ImageFrameBuilder whileDecoding(ImageProvider<Object> thumbnail) =>
      (context, child, frame, synchronous) => frame != null || synchronous
      ? child
      : Image(
          image: thumbnail,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );

  /// Decode width shared by list → detail Hero flight and the detail
  /// [heroDestination] endpoint so both hit the same [ResizeImage] cache key.
  ///
  /// Derived from the current screen width and device pixel ratio so low-end
  /// / narrow devices do not pay for a full 2048 px decode, while still
  /// covering typical phone detail widths. Clamped to [512, 2048].
  static int flightCacheWidth(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final physical = size.width * dpr;
    if (!physical.isFinite || physical <= 0) return 1024;
    return physical.ceil().clamp(512, 2048);
  }

  @override
  Widget build(BuildContext context) {
    // Respect system reduce-motion: skip the Hero flight entirely so the
    // destination appears immediately without a flying image.
    if (MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return Hero(
      tag: tag,
      // Keep the list thumbnail painted underneath the overlay. The default
      // empty placeholder creates a one-frame hole when the reverse flight is
      // handed back to the destination route.
      placeholderBuilder: (context, heroSize, child) => child,
      flightShuttleBuilder:
          (
            flightContext,
            animation,
            direction,
            fromHeroContext,
            toHeroContext,
          ) => capturePhotoHeroFlightShuttle(
            path: path,
            thumbnail: thumbnail,
            flightContext: flightContext,
            animation: animation,
          ),
      child: child,
    );
  }
}
