import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sitemark/shared/ui/theme_reveal.dart';
import 'package:sitemark/motion.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('appearance touch reveals next theme, reduced=$reduced', (
      t,
    ) async {
      final night = ValueNotifier(false);
      addTearDown(night.dispose);
      await t.pumpWidget(
        ValueListenableBuilder(
          valueListenable: night,
          builder: (context, value, _) => MaterialApp(
            themeAnimationDuration: Duration.zero,
            themeMode: value ? ThemeMode.dark : ThemeMode.light,
            darkTheme: ThemeData.dark(),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reduced),
                child: ThemeReveal(
                  child: Scaffold(
                    body: Center(
                      child: ThemeRevealTrigger(
                        child: TextButton(
                          onPressed: () => night.value = !night.value,
                          child: const Text('theme'),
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
      await t.pumpAndSettle();
      await t.tap(find.text('theme'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      final reveal = find.byKey(const Key('appearance-reveal'));
      expect(reveal, reduced ? findsNothing : findsOneWidget);
      await t.pump(AppMotion.themeReveal ~/ 3);
      await t.tap(find.text('theme'));
      await t.pumpAndSettle();
      expect(reveal, findsNothing);
      expect(night.value, isFalse);
      expect(t.takeException(), isNull);
    });
  }
}
