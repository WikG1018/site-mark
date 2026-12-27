import 'package:flutter/material.dart';
import 'package:sitemark/design_tokens.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/navigation/scroll_chrome.dart';

const double floatingDockHorizontalInset = 14;
const double floatingDockBottomInset = 12;
const double floatingDockHeight = AppDock.height + AppDock.bottomInset;
const double floatingDockReservedSpace = 100;
const double floatingDockFabReservedSpace = 164;

/// Bottom content inset that keeps the final item scrollable above root
/// chrome on devices with any gesture-navigation safe area.
double floatingDockReservedSpaceOf(
  BuildContext context, {
  bool avoidFloatingActionButton = false,
}) {
  final base = avoidFloatingActionButton
      ? floatingDockFabReservedSpace
      : floatingDockReservedSpace;
  return base + MediaQuery.paddingOf(context).bottom;
}

/// Keeps page content full-height while positioning bottom chrome above the
/// system safe area.
class FloatingDockLayout extends StatelessWidget {
  const FloatingDockLayout({
    super.key,
    required this.child,
    this.dock,
    this.floatingActionButton,
    this.animateDock = true,
    this.followScroll = true,
    this.dockKey = const Key('floating-dock-slot'),
  });

  final Widget child;
  final Widget? dock;
  final Widget? floatingActionButton;
  final bool animateDock;
  final bool followScroll;
  final Key dockKey;

  @override
  Widget build(BuildContext context) {
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    final duration = animateDock
        ? AppMotion.durationOf(context, AppMotion.short4)
        : Duration.zero;
    final chromeVisible = !followScroll || ScrollChromeScope.visibleOf(context);
    final chromeDuration = scrollChromeAnimationOf(context);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(child: child),
        Positioned(
          key: const ValueKey('floating-action-position'),
          right: 16,
          bottom:
              bottomSafeArea +
              floatingDockBottomInset +
              floatingDockHeight +
              12,
          child: _slideChrome(
            visible: chromeVisible,
            duration: chromeDuration,
            hiddenOffset: Offset(
              0,
              1 + (bottomSafeArea + floatingDockReservedSpace) / 48,
            ),
            child: AnimatedSwitcher(
              duration: AppMotion.durationOf(context, AppMotion.rootSwitch),
              switchInCurve: AppMotion.fabReveal,
              layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
              transitionBuilder: (button, animation) => AnimatedBuilder(
                animation: animation,
                child: FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween(begin: .90, end: 1.0).animate(animation),
                    child: button,
                  ),
                ),
                builder: (context, child) =>
                    IgnorePointer(ignoring: animation.value == 0, child: child),
              ),
              child: floatingActionButton,
            ),
          ),
        ),
        Positioned(
          // The optional FAB must not shift this subtree's identity. Losing
          // the Dock State on a tab switch discards its in-flight lens.
          key: const ValueKey('floating-dock-position'),
          left: floatingDockHorizontalInset,
          right: floatingDockHorizontalInset,
          bottom: bottomSafeArea + floatingDockBottomInset,
          child: _slideChrome(
            visible: chromeVisible,
            duration: chromeDuration,
            hiddenOffset: Offset(0, 1.5 + bottomSafeArea / floatingDockHeight),
            child: AnimatedSwitcher(
              key: dockKey,
              duration: duration,
              switchInCurve: AppMotion.standard,
              switchOutCurve: AppMotion.emphasizedAccelerate,
              // A departing glass layer must not blur, receive input or
              // announce actions behind its replacement, even for one frame.
              layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
              // Keep frosted glass opaque through the hand-off. Fading
              // the backdrop itself exposes unblurred text for a frame.
              transitionBuilder: (child, animation) => SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .045),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
              child: dock == null
                  ? const SizedBox.shrink(key: ValueKey('floating-dock-empty'))
                  : SizedBox(
                      key: ValueKey(('floating-dock-content', dock!.key)),
                      width: double.infinity,
                      child: dock,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

Widget _slideChrome({
  required bool visible,
  required Duration duration,
  required Offset hiddenOffset,
  required Widget child,
}) {
  return AnimatedSlide(
    duration: duration,
    curve: AppMotion.scrollChromeGlide,
    offset: visible ? Offset.zero : hiddenOffset,
    child: IgnorePointer(ignoring: !visible, child: child),
  );
}
