import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/app_theme.dart';

void main() {
  test('neutral content keeps custom accents and Material You opt-in', () {
    const brand = Color(0xff37c58b);
    const blue = Color(0xff1565c0);
    final light = buildLightTheme(seedColor: brand);
    final dark = buildDarkTheme(seedColor: brand);
    expect(light.colorScheme.surface, Colors.white);
    expect(light.scaffoldBackgroundColor, const Color(0xfff2f4f6));
    expect(dark.colorScheme.surface, const Color(0xff1d2126));
    expect(
      buildLightTheme(seedColor: blue).colorScheme.primary,
      isNot(light.colorScheme.primary),
    );
    final dynamic = ColorScheme.fromSeed(seedColor: Colors.purple);
    expect(
      buildLightTheme(seedColor: brand, dynamicColor: dynamic).colorScheme,
      dynamic,
    );
    for (final theme in [light, dark]) {
      final text = theme.textTheme.bodySmall!.color!.computeLuminance();
      final bg = theme.colorScheme.surface.computeLuminance();
      expect(
        ((text > bg ? text : bg) + .05) / ((text > bg ? bg : text) + .05),
        greaterThan(4.5),
      );
    }
  });

  testWidgets(
    'cupertino bridge carries the resolved dark material brightness down',
    (tester) async {
      Brightness? observed;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.from(
            colorScheme: ColorScheme.fromSeed(
              seedColor: Colors.blue,
              brightness: Brightness.dark,
            ),
          ),
          builder: bridgeCupertinoTheme,
          home: Builder(
            builder: (context) {
              observed = CupertinoTheme.of(context).brightness;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      // CupertinoDynamicColors (large-title nav bars) resolve against this
      // brightness; a light default left a light bar over dark content.
      expect(observed, Brightness.dark);
    },
  );

  testWidgets('cupertino bridge stays light with a light theme', (
    tester,
  ) async {
    Brightness? observed;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.from(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.light,
          ),
        ),
        builder: bridgeCupertinoTheme,
        home: Builder(
          builder: (context) {
            observed = CupertinoTheme.of(context).brightness;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(observed, Brightness.light);
  });
}
