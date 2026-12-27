import 'dart:ui';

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

  static const double navigationLightOpacity = .89;
  static const double navigationDarkOpacity = .875;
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
            : (isDark ? const Color(0x327b8897) : const Color(0x8dffffff)),
      GlassSurfaceStyle.navigation || GlassSurfaceStyle.floating =>
        (isDark ? const Color(0xff20252b) : const Color(0xfff9fbfd)).withValues(
          alpha: solid
              ? 1
              : isDark
              ? GlassChrome.navigationDarkOpacity
              : GlassChrome.navigationLightOpacity,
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
                    gradient: LinearGradient(
                      begin: Alignment(dx * .38, -1),
                      end: Alignment(-dx * .26, 1),
                      colors: isDark
                          ? [
                              white(lens ? .085 : .04),
                              white(.012),
                              shade(.018),
                              white(lens ? .064 : .012),
                            ]
                          : [
                              white(lens ? .63 : .39),
                              white(.012),
                              shade(lens ? .019 : .009),
                              white(lens ? .29 : .05),
                            ],
                      stops: const [0, .29, .74, 1],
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
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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

/// Small directional strokes give the lens depth without a second backdrop.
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
    final path = radius.toRRect(rect);
    Color w(double a) => Colors.white.withValues(alpha: a);
    Color k(double a) => const Color(0xff0e1a2c).withValues(alpha: a);
    void rim(
      double inset,
      double width,
      List<Color> colors,
      List<double> stops, [
      double shift = 0,
    ]) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = LinearGradient(
          begin: Alignment(-.17 + shift, -1),
          end: Alignment(.17 - shift, 1),
          stops: stops,
          colors: colors,
        ).createShader(rect);
      canvas.drawRRect(path.deflate(inset + width / 2), p);
    }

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
    final dx = pos.clamp(-1.0, 1.0);
    rim(
      0,
      .78,
      [
        w(dark ? .44 : .99),
        w(dark ? .125 : .48),
        k(dark ? .45 : .19),
        w(dark ? .25 : .74),
      ],
      [0, .32, .77, 1],
      dx * .36,
    );
    rim(
      .8,
      lens ? 1.12 : .7,
      [
        w(dark ? .16 : .88),
        k(dark ? .12 : .08),
        w(dark ? .06 : .67),
        w(dark ? .23 : .96),
      ],
      [0, .37, .73, 1],
      dx * .34,
    );
    if (lens) {
      // Side refraction: a broad edge in motion, a thin edge at rest.
      final caustic = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3 + dx.abs() * 1.3
        ..shader = LinearGradient(
          begin: Alignment(-1, dx * .35),
          end: Alignment(1, -dx * .35),
          colors: [
            w(dark ? .24 : .83),
            k(.05),
            w(0),
            w(0),
            k(.07),
            w(dark ? .26 : .83),
          ],
          stops: const [0, .058, .21, .79, .942, 1],
        ).createShader(rect);
      canvas.drawRRect(path.deflate(3), caustic);
      final flare = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..shader = RadialGradient(
          center: Alignment(.77 * dx - .08, -.96),
          radius: .58,
          colors: [w(dark ? .64 : 1), w(0)],
        ).createShader(rect);
      canvas.drawRRect(path.deflate(1.15), flare);
    }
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
