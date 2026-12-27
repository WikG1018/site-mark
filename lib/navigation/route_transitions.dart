import 'package:animations/animations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sitemark/motion.dart';

/// Travel distance of the secondary-page drift under an Android push.
const Offset _androidSecondaryDrift = Offset(-0.04, 0);

/// One opaque moving surface; only the scrim behind it changes opacity.
class _AndroidPageSlide extends StatefulWidget {
  const _AndroidPageSlide({
    required this.animation,
    this.secondaryAnimation,
    this.clipKey,
    this.slideKey,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double>? secondaryAnimation;
  final Key? clipKey;
  final Key? slideKey;
  final Widget child;

  @override
  State<_AndroidPageSlide> createState() => _AndroidPageSlideState();
}

class _AndroidPageSlideState extends State<_AndroidPageSlide> {
  // Keep CurvedAnimation's direction latch when a push reverses mid-flight.
  late CurvedAnimation _progress = _createProgress();

  CurvedAnimation _createProgress() => CurvedAnimation(
    parent: widget.animation,
    curve: AppMotion.pageEnter,
    reverseCurve: AppMotion.pageExit,
  );

  @override
  void didUpdateWidget(_AndroidPageSlide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      _progress.dispose();
      _progress = _createProgress();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pageProgress = _progress;
    Widget page = ClipRect(
      key: widget.clipKey ?? const Key('android-page-slide'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: FadeTransition(
              key: const Key('android-route-scrim'),
              opacity: pageProgress,
              child: const ColoredBox(color: Colors.black12),
            ),
          ),
          SlideTransition(
            key: widget.slideKey,
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(pageProgress),
            child: RepaintBoundary(child: widget.child),
          ),
        ],
      ),
    );
    final secondary = widget.secondaryAnimation;
    if (secondary != null) {
      // The covered page drifts a little toward the incoming one and settles
      // back when it pops — depth without an extra blur or scale layer. The
      // curve is symmetric, so direction handling is a non-issue here.
      page = SlideTransition(
        key: const Key('android-page-secondary-slide'),
        position: Tween<Offset>(
          begin: Offset.zero,
          end: _androidSecondaryDrift,
        ).animate(secondary.drive(CurveTween(curve: AppMotion.standard))),
        child: page,
      );
    }
    return page;
  }
}

/// Builds the page-body transition used by photo details and their editor.
///
/// The photo flies in the overlay independently of the opaque Android page.
Widget buildCaptureDetailRouteTransition({
  required Animation<double> animation,
  Animation<double>? secondaryAnimation,
  required Widget child,
}) {
  if (defaultTargetPlatform == TargetPlatform.android) {
    // Freeze the covered capture list: a secondary drift re-rasterizes the
    // thumbnail grid every frame and is the main source of push jank on
    // mid-range Android devices. Matches the shared-axis freeze policy.
    return _AndroidPageSlide(animation: animation, child: child);
  }
  final position = Tween<Offset>(begin: const Offset(0.08, 0), end: Offset.zero)
      .animate(
        CurvedAnimation(
          parent: animation,
          curve: AppMotion.emphasizedDecelerate,
          reverseCurve: AppMotion.emphasizedAccelerate,
        ),
      );
  final opacity = CurvedAnimation(
    parent: animation,
    curve: AppMotion.standard,
    reverseCurve: AppMotion.standard,
  );

  return FadeTransition(
    opacity: opacity,
    child: SlideTransition(position: position, child: child),
  );
}

/// Builds the lightweight transition between the project list and detail.
///
/// Unlike a shared-axis transition this does not transform the project list
/// underneath the incoming page. Keeping that list geometrically stable
/// prevents its recent-photo strip from flashing across the screen while the
/// detail route is popped.
Widget buildProjectDetailRouteTransition({
  required BuildContext context,
  required Animation<double> animation,
  Animation<double>? secondaryAnimation,
  required Widget child,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    return child;
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return _AndroidPageSlide(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      clipKey: const Key('project-detail-route-clip'),
      slideKey: const Key('project-detail-route-slide'),
      child: child,
    );
  }

  final curvedAnimation = CurvedAnimation(
    parent: animation,
    curve: AppMotion.springSnapBack,
    reverseCurve: AppMotion.emphasizedAccelerate,
  );
  final position = Tween<Offset>(
    begin: const Offset(0.045, 0),
    end: Offset.zero,
  ).animate(curvedAnimation);
  return ClipRect(
    key: const Key('project-detail-route-clip'),
    child: FadeTransition(
      key: const Key('project-detail-route-fade'),
      opacity: curvedAnimation,
      child: SlideTransition(
        key: const Key('project-detail-route-slide'),
        position: position,
        child: child,
      ),
    ),
  );
}

/// Builds the shared-axis transition used by hierarchical pages.
///
/// Capture-list pages set [freezeSecondary] so they stay fully painted while a
/// photo detail route is on top. This prevents the returning Hero from landing
/// on a list that is simultaneously fading and translating underneath it.
///
/// On Android the covered page is always frozen: photo-heavy lists re-rasterize
/// under a secondary drift every frame, which is the main source of push jank
/// on mid-range devices.
Widget buildSharedAxisRouteTransition({
  required BuildContext context,
  required Animation<double> animation,
  required Animation<double> secondaryAnimation,
  required Widget child,
  bool freezeSecondary = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    return child;
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return _AndroidPageSlide(animation: animation, child: child);
  }
  return SharedAxisTransition(
    animation: animation,
    secondaryAnimation: freezeSecondary
        ? kAlwaysDismissedAnimation
        : secondaryAnimation,
    transitionType: SharedAxisTransitionType.horizontal,
    child: child,
  );
}

/// Builds the fade-through transition used by top-level destinations.
///
/// See [buildSharedAxisRouteTransition] for why capture-list destinations
/// freeze their secondary animation while a photo detail route covers them.
Widget buildFadeThroughRouteTransition({
  required BuildContext context,
  required Animation<double> animation,
  required Animation<double> secondaryAnimation,
  required Widget child,
  bool freezeSecondary = false,
}) {
  if (MediaQuery.disableAnimationsOf(context)) {
    return child;
  }
  if (defaultTargetPlatform == TargetPlatform.android) {
    return _AndroidPageSlide(animation: animation, child: child);
  }
  return FadeThroughTransition(
    animation: animation,
    secondaryAnimation: freezeSecondary
        ? kAlwaysDismissedAnimation
        : secondaryAnimation,
    child: child,
  );
}
