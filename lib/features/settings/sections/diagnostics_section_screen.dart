import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/features/settings/settings_section_scaffold.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/shared/ui/adaptive_toast.dart';
import 'package:sitemark/shared/ui/adaptive_dialog.dart';

class DiagnosticsSectionScreen extends ConsumerWidget {
  const DiagnosticsSectionScreen({
    super.key,
    this.onGenerateAndShare,
    this.onClear,
  });

  final Future<void> Function(BuildContext context)? onGenerateAndShare;
  final Future<void> Function(BuildContext context)? onClear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppStrings.of(context);
    return SettingsSectionScaffold(
      title: strings.diagnosticsAndFeedback,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            elevation: 0,
            color: Theme.of(context).colorScheme.surfaceContainerLowest,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          strings.privacyProtection,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(strings.diagnosticsStoredLocally),
                  const SizedBox(height: 6),
                  Text(
                    strings.diagnosticBundlePrivacyNotice,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            strings.diagnosticsRetentionHint,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onGenerateAndShare == null
                ? () => _generateAndShare(context, ref)
                : () => onGenerateAndShare!(context),
            icon: const Icon(Icons.ios_share_outlined),
            label: Text(strings.generateAndShareDiagnosticBundle),
          ),
          TextButton(
            onPressed: onClear == null
                ? () => _clear(context, ref)
                : () => onClear!(context),
            child: Text(strings.clearLocalDiagnostics),
          ),
          const SizedBox(height: 12),
          ExpansionTile(
            leading: const Icon(Icons.help_outline_rounded),
            title: Text(strings.platformDifferences),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.backgroundProcessingDescription),
              if (defaultTargetPlatform == TargetPlatform.iOS) ...[
                const SizedBox(height: 8),
                Text(strings.backgroundProcessingIosNote),
              ],
              const SizedBox(height: 8),
              Text(strings.photoLibraryDeleteConfirmationNote),
              const SizedBox(height: 8),
              Text(strings.locationAccuracyNote),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _generateAndShare(BuildContext context, WidgetRef ref) async {
    final strings = AppStrings.of(context);
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: Text(strings.shareDiagnosticBundleTitle),
      content: Text(strings.shareDiagnosticBundleContent),
      actions: [
        AppDialogAction(label: strings.cancel, result: false),
        AppDialogAction(
          label: strings.confirmGenerate,
          result: true,
          isDefault: true,
        ),
      ],
    );
    if (confirmed != true || !context.mounted) return;
    try {
      final service = await ref.read(diagnosticBundleServiceProvider.future);
      final dropped = ref.read(diagnosticRecorderProvider).droppedCount;
      final path = await service.generate(droppedEventCount: dropped);
      await ref.read(shareFileServiceProvider).shareFile(path);
    } catch (_) {
      if (!context.mounted) return;
      showAppToast(context, strings.diagnosticBundleFailed);
    }
  }

  Future<void> _clear(BuildContext context, WidgetRef ref) async {
    final strings = AppStrings.of(context);
    final confirmed = await showAppDialog<bool>(
      context: context,
      title: Text(strings.clearDiagnosticsTitle),
      content: Text(strings.clearDiagnosticsContent),
      actions: [
        AppDialogAction(label: strings.cancel, result: false),
        AppDialogAction(
          label: strings.clear,
          result: true,
          isDestructive: true,
        ),
      ],
    );
    if (confirmed != true) return;
    final service = await ref.read(diagnosticBundleServiceProvider.future);
    await service.clear();
  }
}
