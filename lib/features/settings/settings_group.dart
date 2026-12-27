import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:sitemark/design_tokens.dart';
import 'package:sitemark/shared/ui/glass_surface.dart';

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              letterSpacing: .25,
            ),
          ),
        ),
        GlassSurface(
          style: GlassSurfaceStyle.content,
          borderRadius: const BorderRadius.all(AppRadius.lg),
          child: Material(
            color: Colors.transparent,
            child: ListTileTheme.merge(
              minLeadingWidth: 24,
              horizontalTitleGap: 12,
              minTileHeight: 52,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              titleTextStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
              subtitleTextStyle: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
              child: Column(children: _withDividers(children)),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _withDividers(List<Widget> entries) {
    return [
      for (final (index, entry) in entries.indexed) ...[
        if (index > 0) const Divider(height: 1, indent: 52, endIndent: 16),
        entry,
      ],
    ];
  }
}

class SettingsEntry extends StatelessWidget {
  const SettingsEntry({
    super.key,
    required this.icon,
    required this.title,
    required this.route,
    this.subtitle,
    this.highlight = false,
  });

  final IconData icon;
  final String title;
  final String route;
  final String? subtitle;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      minTileHeight: 52,
      leading: _Etched(icon),
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(title),
          if (subtitle case final detail?)
            Text(
              detail,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: highlight
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
        ],
      ),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: Theme.of(context).colorScheme.outline,
      ),
      onTap: () => context.push(route),
    );
  }
}

/// First-level boolean toggle: no secondary page, no chevron.
class SettingsSwitchEntry extends StatelessWidget {
  const SettingsSwitchEntry({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? subtitle;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      minTileHeight: 56,
      secondary: _Etched(icon),
      title: Text(title),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
      value: value,
      // Every switch flip ticks (MiHaptic transient language): settings
      // toggles were the quietest controls in the app.
      onChanged: enabled && onChanged != null
          ? (next) {
              HapticFeedback.lightImpact();
              onChanged!(next);
            }
          : null,
    );
  }
}

class _Etched extends StatelessWidget {
  const _Etched(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 24,
      child: OverflowBox(
        maxWidth: 30,
        minWidth: 30,
        maxHeight: 30,
        minHeight: 30,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: palette.surfaceContainerHigh,
            borderRadius: const BorderRadius.all(AppRadius.sm),
          ),
          child: Icon(icon, color: palette.onSurfaceVariant, size: 19),
        ),
      ),
    );
  }
}
