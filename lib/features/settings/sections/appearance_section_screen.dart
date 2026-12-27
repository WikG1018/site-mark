// lib/features/settings/sections/appearance_section_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitemark/features/settings/app_setting_controller.dart';
import 'package:sitemark/features/settings/settings_section_scaffold.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/shared/ui/adaptive_progress.dart';
import 'package:sitemark/shared/ui/adaptive_segmented_button.dart';
import 'package:sitemark/shared/ui/theme_reveal.dart';
import 'package:sitemark/shared/theme/accent_choice_chip.dart';
import 'package:sitemark/shared/theme/accent_swatches.dart';

class AppearanceSectionScreen extends ConsumerWidget {
  const AppearanceSectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppStrings.of(context);
    final asyncSettings = ref.watch(appSettingControllerProvider);
    final settings = asyncSettings.value;
    if (settings == null) {
      return SettingsSectionScaffold(
        title: strings.appearance,
        body: const Center(child: AdaptiveProgressIndicator()),
      );
    }
    return ThemeReveal(
      child: SettingsSectionScaffold(
        title: strings.appearance,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(strings.theme, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ThemeRevealTrigger(
              child: AdaptiveSegmentedButton<String>(
                key: const Key('theme-segmented'),
                style: segmentTapTargetStyle,
                segments: [
                  ButtonSegment(
                    value: 'system',
                    label: Text(
                      strings.systemTheme,
                      key: const Key('theme-system'),
                    ),
                  ),
                  ButtonSegment(
                    value: 'light',
                    label: Text(
                      strings.lightTheme,
                      key: const Key('theme-light'),
                    ),
                  ),
                  ButtonSegment(
                    value: 'dark',
                    label: Text(
                      strings.darkTheme,
                      key: const Key('theme-dark'),
                    ),
                  ),
                ],
                selected: {settings.themeMode},
                onSelectionChanged: (selection) => ref
                    .read(appSettingControllerProvider.notifier)
                    .update((s) => s.copyWith(themeMode: selection.single)),
              ),
            ),
            const SizedBox(height: 8),
            if (!settings.useDynamicColor) ...[
              const SizedBox(height: 12),
              Text(
                strings.appThemeColor,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, box) {
                  // Nine swatches: keep a balanced 3 x 3 grid at phone widths.
                  final cell = (box.maxWidth - 16) / 3;
                  final threeAcross =
                      cell >= 96 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 16 &&
                      strings.locale.languageCode == 'zh';
                  return Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final swatch in accentSwatches)
                        SizedBox(
                          width: threeAcross ? cell : null,
                          child: AccentChoiceChip(
                            key: swatch.key,
                            argb: swatch.argb,
                            label: accentLabel(strings, swatch.argb),
                            selected: settings.appSeedColorArgb == swatch.argb,
                            onSelected: () => ref
                                .read(appSettingControllerProvider.notifier)
                                .update(
                                  (s) =>
                                      s.copyWith(appSeedColorArgb: swatch.argb),
                                ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
            SwitchListTile.adaptive(
              key: const Key('dynamic-color-switch'),
              title: Text(strings.dynamicColorTitle),
              subtitle: Text(strings.dynamicColorSubtitle),
              value: settings.useDynamicColor,
              onChanged: (value) => ref
                  .read(appSettingControllerProvider.notifier)
                  .update((s) => s.copyWith(useDynamicColor: value)),
            ),
          ],
        ),
      ),
    );
  }
}
