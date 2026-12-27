import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sitemark/design_tokens.dart';

/// Shared material presets. Ordinary chrome retains its standard recipe;
/// navigation has a neutral body and a colorless moving lens, never an accent
/// fill copied into individual pages. Only the outer body uses live blur.
class GlassChrome {
  const GlassChrome._();

  /// Surface fill. Low enough that backdrop color still reads through the
  /// blur; high enough that on-surface icons and labels stay legible.
  static const double opacity = .58;

  /// Backdrop blur. Strong enough that the low fill still frosts the
  /// background into a single wash.
  static const double blurSigma = 20;

  static const double navigationLightOpacity = .90;
  static const double navigationDarkOpacity = .88;
  static double floatingOpacity(Brightness brightness) =>
      brightness == Brightness.dark
      ? navigationDarkOpacity
      : navigationLightOpacity;
}

/// Attached chrome has no floating rim or shadow. Keep the status bar
/// opaque and sample a single clipped strip only when a list is underneath.
class GlassToolbarBackdrop extends StatefulWidget {
  const GlassToolbarBackdrop({super.key});

  @override
  State<GlassToolbarBackdrop> createState() => _GlassToolbarBackdropState();
}

class _GlassToolbarBackdropState extends State<GlassToolbarBackdrop> {
  ScrollNotificationObserverState? _observer;
  bool _under = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = ScrollNotificationObserver.maybeOf(context);
    if (identical(_observer, next)) return;
    _observer?.removeListener(_onScroll);
    _observer = next;
    _observer?.addListener(_onScroll);
  }

  void _onScroll(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.axis != Axis.vertical) return;
    final metrics = event.metrics;
    final under = metrics.axisDirection == AxisDirection.up
        ? metrics.extentAfter > 0
        : metrics.extentBefore > 0;
    if (under != _under) setState(() => _under = under);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.scaffoldBackgroundColor;
    if (!_under ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.highContrastOf(context)) {
      return ColoredBox(color: color);
    }
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: GlassChrome.blurSigma,
          sigmaY: GlassChrome.blurSigma,
        ),
        child: ColoredBox(
          color: color.withValues(
            alpha: GlassChrome.floatingOpacity(theme.brightness),
          ),
        ),
      ),
    );
  }
}

/// Static content has no backdrop. Navigation, FAB and batch controls have
/// a single frosted body; their optional lens is a paint-only surface.
enum GlassSurfaceStyle { standard, content, floating, navigation, lens }

/// A translucent surface that drops backdrop blur when reduced motion is on.
///
/// The reduced-motion fallback keeps the same colors and border but avoids the
/// live blur layer, so callers should not rely on blur for content contrast.
///
/// Optional top highlight, inset border and extremely subtle overlay tint
/// increase perceived glass thickness without a second live blur pass.
///
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(AppRadius.lg),
    this.padding,
    this.opacity = GlassChrome.opacity,
    this.blurSigma = GlassChrome.blurSigma,
    this.blurOnAndroid = false,
    this.enableOverlay = true,
    this.boxShadow,
    this.style = GlassSurfaceStyle.standard,
    this.lightDirection = 0,
  });

  /// One shared recipe for controls that sit directly above page content.
  factory GlassSurface.floating(
    BuildContext context, {
    Key? key,
    BorderRadius borderRadius = const BorderRadius.all(AppRadius.xl),
    required Widget child,
  }) => GlassSurface(
    key: key,
    style: GlassSurfaceStyle.floating,
    borderRadius: borderRadius,
    blurOnAndroid: true,
    boxShadow: AppShadow.chrome(context),
    child: child,
  );

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final double opacity;
  final double blurSigma;
  final GlassSurfaceStyle style;

  /// Subtle specular shift while a lens travels, in the range -1..1.
  final double lightDirection;

  /// Keeps the live backdrop blur on Android, where [GlassSurface] otherwise
  /// falls back to the tinted surface. Reserve this for single, always-on
  /// chrome like the navigation dock: one small blur layer per frame is
  /// affordable, while one per list card is what drops frames.
  final bool blurOnAndroid;

  /// When true (default), a very low-opacity flat tint is applied with
  /// [BlendMode.overlay] **under** the child content (chrome only).
  /// This is not grain/noise texture. Set to false to skip the overlay layer.
  final bool enableOverlay;

  /// Drop shadow for surfaces that float over content (see
  /// [AppShadow.chrome]). It paints outside the clip; content that sits in a
  /// card stays flat — only hovering chrome carries depth.
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final fixed = style == GlassSurfaceStyle.content;
    final lens = style == GlassSurfaceStyle.lens;
    final standard = style == GlassSurfaceStyle.standard;
    final polished = !standard && !fixed;
    final solid = highContrast || reduce || fixed;
    final android = defaultTargetPlatform == TargetPlatform.android;
    final blur =
        !solid && !lens && blurSigma > 0 && (!android || blurOnAndroid);
    final alpha = blur
        ? opacity.clamp(.58, .92)
        : (opacity + .10).clamp(.58, .94);
    final fill = switch (style) {
      GlassSurfaceStyle.content => scheme.surface,
      GlassSurfaceStyle.standard => scheme.surface.withValues(
        alpha: highContrast ? 1 : alpha,
      ),
      GlassSurfaceStyle.lens =>
        solid
            ? (isDark ? const Color(0xff46505b) : Colors.white)
            : (isDark ? const Color(0x20ffffff) : const Color(0xb8ffffff)),
      GlassSurfaceStyle.navigation || GlassSurfaceStyle.floating =>
        (isDark ? const Color(0xff20252b) : const Color(0xfff5f7fa)).withValues(
          alpha: solid ? 1 : GlassChrome.floatingOpacity(scheme.brightness),
        ),
    };
    final dx = lightDirection.clamp(-1.0, 1.0);
    Color white(double a) => Colors.white.withValues(alpha: a);
    Color shade(double a) => const Color(0xff0e1a2c).withValues(alpha: a);
    Widget content = DecoratedBox(
      key: Key('glass-${style.name}-fill'),
      decoration: BoxDecoration(color: fill, borderRadius: borderRadius),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (polished && !solid)
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  key: Key('glass-${style.name}-sheen'),
                  decoration: BoxDecoration(
                    gradient: lens
                        ? LinearGradient(
                            begin: Alignment(dx * .38, -1),
                            end: Alignment(-dx * .26, 1),
                            colors: [white(isDark ? .045 : .28), white(0)],
                          )
                        : LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              white(isDark ? .055 : .40),
                              white(isDark ? .012 : .10),
                              shade(isDark ? .045 : .014),
                            ],
                            stops: const [0, .5, 1],
                          ),
                  ),
                ),
              ),
            ),
          if (standard &&
              enableOverlay &&
              !solid &&
              (!android || blurOnAndroid))
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: .035),
                    backgroundBlendMode: BlendMode.overlay,
                  ),
                ),
              ),
            ),
          DefaultTextStyle.merge(
            style: TextStyle(color: scheme.onSurface),
            child: IconTheme.merge(
              data: IconThemeData(color: scheme.onSurface),
              child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GlassEdge(
                  borderRadius,
                  isDark,
                  lens,
                  solid || standard,
                  highContrast,
                  dx,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (blur) {
      content = BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: content,
      );
    }
    final clipped = RepaintBoundary(
      child: ClipRRect(borderRadius: borderRadius, child: content),
    );
    if (boxShadow == null) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: clipped,
    );
  }
}

/// The lens carries just one moving edge. The outer shell keeps its own rim.
class _GlassEdge extends CustomPainter {
  const _GlassEdge(
    this.radius,
    this.dark,
    this.lens,
    this.solid,
    this.hc,
    this.pos,
  );
  final BorderRadius radius;
  final bool dark, lens, solid, hc;
  final double pos;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final path = radius.toRRect(rect).scaleRadii();
    Color w(double a) => Colors.white.withValues(alpha: a);
    Color k(double a) => const Color(0xff0e1a2c).withValues(alpha: a);
    if (solid) {
      final c = dark ? w(hc ? .69 : .085) : k(hc ? .56 : .095);
      canvas.drawRRect(
        path.deflate(.4),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hc ? 1.5 : .72
          ..color = c,
      );
      return;
    }
    // Bias the reflection by height, not width. An identical angled
    // gradient on a 5:1 capsule and a circle otherwise reads as two
    // different light sources. Both surfaces get just one fine rim.
    final tilt = lens ? pos * .22 : -.08;
    final center = rect.center;
    final axis = Offset(tilt, 1) * (size.height * .5);
    final width = lens ? .85 : .78;
    canvas.drawRRect(
      path.deflate(width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = ui.Gradient.linear(
          center - axis,
          center + axis,
          [
            w(dark ? .31 : .98),
            w(dark ? .105 : .46),
            dark ? w(.075) : k(lens ? .075 : .09),
          ],
          const [0, .54, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_GlassEdge old) =>
      old.radius != radius ||
      old.dark != dark ||
      old.pos != pos ||
      old.hc != hc ||
      old.solid != solid ||
      old.lens != lens;
}

/// Browse and select share *the same bounds*, including on wide devices.
class GlassDockShell extends StatelessWidget {
  const GlassDockShell({super.key, this.surfaceKey, required this.child});
  final Key? surfaceKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppDock.outerInset,
      0,
      AppDock.outerInset,
      AppDock.bottomInset,
    ),
    child: Align(
      alignment: Alignment.center,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: AppDock.maxWidth),
        child: GlassSurface(
          key: surfaceKey,
          style: GlassSurfaceStyle.navigation,
          borderRadius: AppDock.radius,
          blurOnAndroid: true,
          boxShadow: AppShadow.navigation(context),
          child: SizedBox(height: AppDock.height, child: child),
        ),
      ),
    ),
  );
}

class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = const BorderRadius.all(AppRadius.lg),
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final VoidCallback? onTap;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => GlassSurface(
    borderRadius: borderRadius,
    style: GlassSurfaceStyle.content,
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: borderRadius,
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}
