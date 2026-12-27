import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:sitemark/motion.dart';

/// Reveals the new appearance from the touch. Only the appearance page can
/// be captured; no data leaves the renderer and the old frame is short lived.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});
  final Widget child;
  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final _surface = GlobalKey();
  late final _animation =
      AnimationController(vsync: this, duration: AppMotion.themeReveal)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) setState(_release);
        });
  Brightness? _brightness;
  Timer? _expiry;
  ui.Image? _pending;
  Offset _origin = Offset.zero;
  ui.Image? _frame;
  Size? _size;

  void _release() {
    _animation.stop();
    _frame?.dispose();
    _frame = null;
  }

  void _clearPending() {
    _expiry?.cancel();
    _pending?.dispose();
    _pending = null;
  }

  void _prepare(Offset global) {
    _clearPending();
    if (defaultTargetPlatform != TargetPlatform.android ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context)) {
      return;
    }
    final boundary =
        _surface.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize || boundary.size.isEmpty) return;
    // Capture before the tap can change ThemeData, not during paint.
    // Limit temporary GPU memory; don't wait for readback on the UI thread.
    final ratio = math.min(
      MediaQuery.devicePixelRatioOf(context),
      1600 / boundary.size.longestSide,
    );
    try {
      _pending = boundary.toImageSync(pixelRatio: ratio);
    } catch (_) {
      return; // The element may be in a resize or not painted yet.
    }
    _origin = boundary.globalToLocal(global);
    _expiry = Timer(AppMotion.long2, _clearPending);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    final old = _brightness;
    _brightness = brightness;
    final size = MediaQuery.sizeOf(context);
    final resized = _size != size;
    _size = size;
    if (resized ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context)) {
      _clearPending();
      _release();
      return;
    }
    if (old == brightness) return;
    _release();
    if (_pending == null || ModalRoute.isCurrentOf(context) == false) return;
    _expiry?.cancel();
    _frame = _pending;
    _pending = null;
    _animation.forward(from: 0);
  }

  @override
  void dispose() {
    _clearPending();
    _release();
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _surface, child: widget.child),
        if (_frame case final frame?)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('appearance-reveal'),
                painter: _Iris(frame, _origin, _animation),
              ),
            ),
          ),
      ],
    );
  }
}

/// Only theme choices prime the one-shot snapshot. Scrolling or interacting
/// with other appearance controls doesn't pay the cost.
class ThemeRevealTrigger extends StatelessWidget {
  const ThemeRevealTrigger({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) => context
        .findAncestorStateOfType<_ThemeRevealState>()
        ?._prepare(event.position),
    child: child,
  );
}

class _Iris extends CustomPainter {
  _Iris(this.old, this.origin, this.animation) : super(repaint: animation);
  final ui.Image old;
  final Offset origin;
  final Animation<double> animation;
  @override
  void paint(Canvas c, Size size) {
    final far = Offset(
      math.max(origin.dx, size.width - origin.dx),
      math.max(origin.dy, size.height - origin.dy),
    );
    final radius =
        AppMotion.themeExpand.transform(animation.value) * far.distance;
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: radius));
    c.save();
    c.clipPath(clip);
    c.drawImageRect(
      old,
      Rect.fromLTWH(0, 0, old.width.toDouble(), old.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Iris previous) =>
      previous.old != old || previous.origin != origin;
}
