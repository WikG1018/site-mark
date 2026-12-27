import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/shared/ui/floating_dock_layout.dart';
import 'package:sitemark/shared/ui/glass_surface.dart';

/// Label + callback of a toast's trailing action (e.g. 撤销).
class AppToastAction {
  const AppToastAction({required this.label, this.onPressed});

  final String label;

  /// When omitted (e.g. undo), the action only cancels the pending timeout.
  final VoidCallback? onPressed;
}

/// Shows a transient confirmation as a floating glass capsule — the same
/// chrome vocabulary as the navigation dock and batch action bar.
///
/// Material [SnackBar] is deliberately not used: its full-width bar and
/// platform-default action styling read as a different design system from the
/// app's floating glass surfaces.
///
/// [replace] can replace an existing message in place without replaying
/// its entrance. Two live glass surfaces must never share this slot.
AppToastHandle showAppToast(
  BuildContext context,
  String message, {
  AppToastAction? action,
  bool replace = false,
  Duration duration = const Duration(seconds: 4),
  VoidCallback? onTimeout,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final previous = _currentToast;
  previous?._remove();
  final layout = context.findAncestorWidgetOfExactType<FloatingDockLayout>();
  final clearance = layout?.floatingActionButton != null
      ? floatingDockFabReservedSpace
      : layout?.dock != null
      ? floatingDockReservedSpace
      : 16.0;
  final handle = AppToastHandle._();
  final entry = OverlayEntry(
    builder: (_) => _ToastCapsule(
      handle: handle,
      clearance: clearance,
      animateIn: !replace || previous == null,
      message: message,
      action: action,
      duration: duration,
      onTimeout: onTimeout,
    ),
  );
  _currentToast = handle;
  handle._entry = entry;
  overlay.insert(entry);
  return handle;
}

void hideAppToast() => _currentToast?.dismiss();

AppToastHandle? _currentToast;

/// Owns exactly one overlay. A departing toast must remove its own entry,
/// never a newer message that happens to occupy the same slot.
final class AppToastHandle {
  AppToastHandle._();
  OverlayEntry? _entry;
  _ToastCapsuleState? _state;

  bool _leaving = false;
  bool get isActive => !_leaving && identical(this, _currentToast);

  void dismiss({bool immediate = false}) {
    if (!isActive) return;
    _leaving = true;
    final state = _state;
    if (immediate || state == null) {
      _remove();
    } else {
      state._dismissAnimated();
    }
  }

  void _remove() {
    if (identical(this, _currentToast)) _currentToast = null;
    final entry = _entry;
    _entry = null;
    entry?.remove();
    entry?.dispose();
  }
}

class _ToastCapsule extends StatefulWidget {
  const _ToastCapsule({
    required this.clearance,
    required this.animateIn,
    required this.message,
    required this.duration,
    required this.handle,
    this.onTimeout,
    this.action,
  });

  final String message;
  final double clearance;
  final bool animateIn;
  final AppToastAction? action;
  final Duration duration;
  final AppToastHandle handle;
  final VoidCallback? onTimeout;

  @override
  State<_ToastCapsule> createState() => _ToastCapsuleState();
}

class _ToastCapsuleState extends State<_ToastCapsule>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  /// Drives the capsule's rise/settle motion: a spring on entrance for the
  /// "life" pop, an accelerate-out curve on dismiss.
  late final CurvedAnimation _motion;
  Timer? _autoDismiss;
  bool _entranceStarted = false;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, value: 1);
    _motion = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.springSlideRise,
      reverseCurve: AppMotion.emphasizedAccelerate,
    );
    widget.handle._state = this;
    // Own the auto-dismiss timer so overlay/route teardown can cancel it in
    // [dispose] — a module-level timer would outlive a never-built entry.
    _autoDismiss = Timer(widget.duration, () {
      if (!widget.handle.isActive) return;
      widget.handle.dismiss();
      widget.onTimeout?.call();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_entranceStarted) return;
    _entranceStarted = true;
    if (!_reduceMotion && widget.animateIn) {
      _controller
        ..duration = AppMotion.short4
        ..forward(from: 0);
    }
  }

  void _dismissAnimated() {
    _autoDismiss?.cancel();
    _autoDismiss = null;
    if (!mounted || _reduceMotion) {
      widget.handle._remove();
      return;
    }
    _controller
      ..duration = AppMotion.short4
      ..reverse().whenComplete(widget.handle._remove);
  }

  @override
  void dispose() {
    _autoDismiss?.cancel();
    _autoDismiss = null;
    if (widget.handle.isActive) _currentToast = null;
    widget.handle._state = null;
    widget.handle._entry = null;
    _motion.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            keyboard > 0 ? keyboard + 12 : widget.clearance,
          ),
          child: FadeTransition(
            opacity: _controller,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, .28),
                end: Offset.zero,
              ).animate(_motion),
              child: ScaleTransition(
                scale: Tween<double>(begin: .9, end: 1).animate(_motion),
                child: GlassSurface.floating(
                  context,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                widget.message,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          ),
                          if (widget.action != null)
                            TextButton(
                              onPressed: () {
                                if (!widget.handle.isActive) return;
                                widget.handle.dismiss();
                                HapticFeedback.selectionClick();
                                widget.action!.onPressed?.call();
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: scheme.primary,
                              ),
                              child: Text(widget.action!.label),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
