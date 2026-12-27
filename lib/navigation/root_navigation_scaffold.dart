import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sitemark/app.dart' show automaticUpdateControllerProvider;
import 'package:sitemark/features/settings/automatic_update_host.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/navigation/root_chrome_controller.dart';
import 'package:sitemark/navigation/root_navigation_dock.dart';
import 'package:sitemark/navigation/scroll_chrome.dart';
import 'package:sitemark/shared/ui/floating_dock_layout.dart';
import 'package:sitemark/shared/ui/adaptive_floating_button.dart';

class RootNavigationScaffold extends ConsumerWidget {
  const RootNavigationScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  /// [WidgetsApp.onNavigationNotification] for the root shell contract.
  ///
  /// The shell claims every system back, so the framework always handles
  /// backs and the engine's predictive-back callback must stay registered.
  /// Reporting the raw [NavigationNotification.canHandlePop] instead lets it
  /// oscillate with branch-level PopScope state: an idle root page reports
  /// false (unregistering the callback), and re-arming it when the user
  /// enters selection mode races the system — a back press then exits to the
  /// launcher instead of cancelling the selection.
  static bool handleSystemBackContract(NavigationNotification notification) {
    SystemNavigator.setFrameworkHandlesBack(true);
    return true;
  }

  /// Only the three top-level tabs own the home dock.
  ///
  /// Nested routes such as project detail (`/projects/:id`) and capture detail
  /// must keep this false. The home dock must never appear on project screens.
  static bool isRootTabPath(String path) {
    return path == '/' || path == '/records' || path == '/settings';
  }

  /// Visible location used for root chrome decisions.
  ///
  /// Prefer [GoRouter.state] over [RouteInformationProvider.value.uri]:
  /// `context.push` / imperative routes leave the browser-style URI on the
  /// previous shell location (`/`) while the real top page is nested. Using
  /// that URI is what made the home dock reappear over project detail.
  static String visiblePathOf(GoRouter router) {
    final statePath = router.state.uri.path;
    if (statePath.isNotEmpty) {
      return statePath;
    }
    return router.routeInformationProvider.value.uri.path;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = GoRouter.of(context);
    // Listen to both providers: go() updates RouteInformation, push/pop of
    // imperative routes notifies the router delegate.
    return ListenableBuilder(
      listenable: Listenable.merge([
        router.routeInformationProvider,
        router.routerDelegate,
      ]),
      builder: (context, _) {
        final strings = AppStrings.of(context);
        final path = visiblePathOf(router);
        final showRootNavigation = isRootTabPath(path);
        final recordsSelecting = ref.watch(allCapturesSelectionModeProvider);
        final hideForSelection = path == '/records' && recordsSelecting;
        // The shell is the deepest system-back guard: branch screens
        // (selection mode, search, filters) consume backs first through their
        // own PopScopes, so a back that reaches this scope means nothing in
        // the active branch wanted it and the app should exit. Claiming the
        // back unconditionally also keeps the engine's predictive-back
        // callback registered at all times: if frameworkHandlesBack ever
        // drops to false on an idle root page, re-arming it when the user
        // enters selection mode races the system and a back press then exits
        // to the launcher instead of cancelling the selection.
        return ScrollChromeHost(
          resetKey: (path, navigationShell.currentIndex),
          child: _withAutomaticUpdates(
            context,
            ref,
            active: showRootNavigation && !hideForSelection,
            onOpen: () => router.go('/settings/about'),
            child: PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, result) {
                if (didPop) return;
                SystemNavigator.pop();
              },
              child: Scaffold(
                body: FloatingDockLayout(
                  animateDock: showRootNavigation,
                  dock: showRootNavigation && !hideForSelection
                      ? RootNavigationDock(
                          key: const Key('root-dock'),
                          selectedIndex: navigationShell.currentIndex,
                          onDestinationSelected: (index) =>
                              navigationShell.goBranch(
                                index,
                                initialLocation:
                                    index == navigationShell.currentIndex,
                              ),
                        )
                      : null,
                  floatingActionButton:
                      showRootNavigation && navigationShell.currentIndex == 0
                      ? AdaptiveFloatingButton(
                          key: const Key('new-project-fab'),
                          heroTag: 'new-project-fab',
                          onPressed: () => context.push('/projects/new'),
                          tooltip: strings.newProject,
                          icon: Icons.add,
                        )
                      : null,
                  child: navigationShell,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _withAutomaticUpdates(
    BuildContext context,
    WidgetRef ref, {
    required bool active,
    required VoidCallback onOpen,
    required Widget child,
  }) {
    if (defaultTargetPlatform != TargetPlatform.android) return child;
    return AutomaticUpdateHost(
      controller: ref.watch(automaticUpdateControllerProvider),
      active: active,
      avoidFloatingActionButton: navigationShell.currentIndex == 0,
      onOpen: onOpen,
      child: child,
    );
  }
}

class RootBranchContainer extends StatefulWidget {
  const RootBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  /// Screen-width fraction each branch travels during a root tab switch.
  ///
  /// Two opaque pages meet at their edges, so their titles and photos
  /// cannot bleed into one another, even when the target changes mid-pan.
  @visibleForTesting
  static const double branchTravel = 1.0;

  /// Plans the next dock-switch animation's page offsets.
  ///
  /// Returns a map of page index -> (start, end) screen-width-fraction
  /// offsets. Every page still covering the viewport during the transition is
  /// in the map; pages that have fully exited (|position| >= [branchTravel]
  /// at the moment of the switch) are dropped so the build offstages them.
  /// The current page always tweens to 0; every other planned page tweens to
  /// |end| == [branchTravel] so the viewport [0, 1] is fully covered by the
  /// union of page spans at every animation progress (asserted by the
  /// planner tests).
  ///
  /// [interruptProgress] is the curve-transformed controller progress (0..1)
  /// sampled at the moment of the switch, or null when the switch starts from
  /// rest. A mid-flight switch samples each active page's real on-screen
  /// position so the next segment continues from where pages are now instead
  /// of snapping back to the center.
  ///
  /// Pure (no state, no animation side effects) so the interruption geometry
  /// can be exhaustively property-tested.
  @visibleForTesting
  static Map<int, (double, double)> planTweens({
    required Map<int, (double, double)> previous,
    required int currentIndex,
    required int targetIndex,
    double? interruptProgress,
  }) {
    final sign = targetIndex > currentIndex ? 1.0 : -1.0;
    final direction = sign * branchTravel;
    final newTweens = <int, (double, double)>{};

    if (interruptProgress == null) {
      // Clean switch from rest: the outgoing page exits to the travel edge of
      // the new direction while the incoming page enters from that side.
      newTweens[currentIndex] = (0, -direction);
      newTweens[targetIndex] = (direction, 0);
      return newTweens;
    }

    double currentPosition(int index) {
      final tween = previous[index];
      if (tween == null) return 0;
      return lerpDouble(tween.$1, tween.$2, interruptProgress)!;
    }

    // The page that was sliding in becomes the new outgoing page.
    newTweens[currentIndex] = (currentPosition(currentIndex), -direction);

    if (previous.containsKey(targetIndex)) {
      // The target page is already on-screen (e.g. snapping back to a page
      // that was mid-exit during a rapid chain like 0->1->2->0). Continue
      // from its current position so it doesn't jump.
      newTweens[targetIndex] = (currentPosition(targetIndex), 0);
    } else {
      // Enter from just outside the outgoing page on the new direction's
      // side, so the incoming page stays edge-to-edge with the outgoing page.
      // Starting from the far travel edge would leave a background gap when
      // the outgoing page is still near the center — e.g. reverse 0->2->1:
      // page 2 sits mid-travel, page 1 entering from -travel leaves a gap
      // until page 1 crosses the center.
      newTweens[targetIndex] = (currentPosition(currentIndex) + direction, 0);
    }

    // Any other page still on-screen keeps sliding out so no background gap
    // appears. The exit direction is based on the page's index relative to
    // the new target, NOT its current pixel position and NOT the new switch
    // direction: pages with index < target must exit left, pages with
    // index > target must exit right. Using position (e.g. `pos < 0`) is
    // wrong because during a long rapid chain a page can momentarily cross
    // the center (e.g. 0->1->2->0 late-interrupt: page 1 may be slightly
    // left after sliding left fast, but index 1 > 0 so it must exit right —
    // sending it left would pull it away from page 2 and open a gap). Using
    // `-direction` is also wrong for reverse jumps (e.g. 0->2->1: page 0 is
    // on the left, but -direction would send it across the screen to the
    // right).
    for (final index in previous.keys) {
      if (index == currentIndex || index == targetIndex) continue;
      final pos = currentPosition(index);
      if (pos.abs() < branchTravel) {
        newTweens[index] = (
          pos,
          index < targetIndex ? -branchTravel : branchTravel,
        );
      }
    }
    return newTweens;
  }

  @override
  State<RootBranchContainer> createState() => _RootBranchContainerState();
}

class _RootBranchContainerState extends State<RootBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late int _fromIndex;
  late int _currentIndex;
  bool _disableAnimations = false;
  late List<int> _paintOrder;

  /// Active branch page tweens during a transition: [index] -> (start, end)
  /// screen-width-fraction offsets. Planned by [planTweens]; the current page
  /// tweens to 0 and every other page still on screen exits to a side
  /// (|end| == [RootBranchContainer.branchTravel]) so the viewport is always
  /// fully covered by pages.
  Map<int, (double, double)> _activeTweens = const {};

  @override
  void initState() {
    super.initState();
    _fromIndex = _currentIndex = widget.currentIndex;
    _paintOrder = List.generate(widget.children.length, (i) => i);
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.rootSwitch,
      value: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (_disableAnimations && _controller.value != 1) {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant RootBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_paintOrder.length != widget.children.length) {
      _paintOrder = List.generate(widget.children.length, (i) => i);
    }
    if (widget.currentIndex == _currentIndex) return;
    if (_disableAnimations) {
      _fromIndex = _currentIndex;
      _currentIndex = widget.currentIndex;
      _activeTweens = const {};
      _controller.value = 1;
      return;
    }
    final interrupted = _controller.isAnimating && _controller.value < 1;
    // In a 0 → 2 → 1 reversal the new page starts in the same rectangle
    // as 0. Keep both visible pages in their previous paint order and
    // reveal 1 *behind* them instead of replacing 0 on the interrupt frame.
    if (interrupted && !_activeTweens.containsKey(widget.currentIndex)) {
      _paintOrder
        ..remove(widget.currentIndex)
        ..insert(0, widget.currentIndex);
    }
    _activeTweens = RootBranchContainer.planTweens(
      previous: _activeTweens,
      currentIndex: _currentIndex,
      targetIndex: widget.currentIndex,
      interruptProgress: interrupted
          ? AppMotion.dockGlide.transform(_controller.value)
          : null,
    );
    _fromIndex = _currentIndex;
    _currentIndex = widget.currentIndex;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    assert(widget.currentIndex >= 0);
    assert(widget.currentIndex < widget.children.length);
    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        // Branch page trees are passed as [child] so animation ticks only
        // rebuild the transform wrappers, not the branch content.
        builder: (context, child) {
          final progress = AppMotion.dockGlide.transform(_controller.value);
          final transitioning =
              !_disableAnimations &&
              _controller.value < 1 &&
              _fromIndex != _currentIndex;
          // Mode wrappers stay in the builder so _currentIndex/_fromIndex
          // update every tick. Page content lives in [child] and is stable.
          final branches = (child! as Stack).children;
          return Stack(
            fit: StackFit.expand,
            children: [
              for (final index in _paintOrder)
                Offstage(
                  key: Key('root-branch-offstage-$index'),
                  offstage:
                      index != _currentIndex &&
                      !(transitioning && _activeTweens.containsKey(index)),
                  child: RepaintBoundary(
                    child: Builder(
                      builder: (context) {
                        final dx =
                            transitioning && _activeTweens.containsKey(index)
                            ? lerpDouble(
                                _activeTweens[index]!.$1,
                                _activeTweens[index]!.$2,
                                progress,
                              )!
                            : 0.0;
                        final branch = HeroMode(
                          enabled: index == _currentIndex,
                          child: TickerMode(
                            enabled: index == _currentIndex,
                            child: AbsorbPointer(
                              absorbing: index != _currentIndex,
                              child: ExcludeSemantics(
                                excluding: index != _currentIndex,
                                child: branches[index],
                              ),
                            ),
                          ),
                        );
                        return FractionalTranslation(
                          key: Key('root-branch-translation-$index'),
                          translation: Offset(dx, 0),
                          child: branch,
                        );
                      },
                    ),
                  ),
                ),
            ],
          );
        },
        child: Stack(children: widget.children),
      ),
    );
  }
}
