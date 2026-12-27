import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/design_tokens.dart';
import 'package:sitemark/domain/app_links.dart';
import 'package:sitemark/domain/release_check.dart';
import 'package:sitemark/features/settings/settings_section_scaffold.dart';
import 'package:sitemark/features/settings/settings_group.dart';
import 'package:sitemark/features/settings/sections/app_update_panel.dart';
import 'package:sitemark/platform/app_update_controller.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/shared/ui/adaptive_segmented_button.dart';
import 'package:sitemark/shared/ui/adaptive_toast.dart';

/// Fallback version/build used when [PackageInfo.fromPlatform] fails (e.g. in
/// unit tests where no platform plugin is available).
const _fallbackPackageInfo = (version: '1.0.37', buildNumber: '52');

class AboutSectionScreen extends ConsumerStatefulWidget {
  const AboutSectionScreen({super.key});

  @override
  ConsumerState<AboutSectionScreen> createState() => _AboutSectionScreenState();
}

class _AboutSectionScreenState extends ConsumerState<AboutSectionScreen> {
  String _version = _fallbackPackageInfo.version;
  String _buildNumber = _fallbackPackageInfo.buildNumber;
  ReleaseCheckMode _mode = ReleaseCheckMode.auto;
  ReleaseCheckOutcome? _outcome;
  bool _checking = false;
  bool _opening = false;
  bool _metadataLoaded = false;
  bool _metadataAvailable = false;
  bool _modeLoaded = false;
  bool _modeSaving = false;
  bool _useAutomaticOutcome = true;
  AppLifecycleListener? _lifecycle;
  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  ReleaseCheckOutcome? get _effectiveOutcome =>
      _outcome ??
      (_useAutomaticOutcome &&
              !_checking &&
              _metadataAvailable &&
              _modeLoaded &&
              defaultTargetPlatform == TargetPlatform.android
          ? (ref.read(appUpdateControllerProvider).lastCheck ??
                ref.read(automaticUpdateControllerProvider).outcome)
          : null);

  @override
  void initState() {
    super.initState();
    _loadPackageInfo();
    _loadMode();
    if (defaultTargetPlatform == TargetPlatform.android) {
      final controller = ref.read(appUpdateControllerProvider);
      _lifecycle = AppLifecycleListener(
        onResume: controller.refreshInstallPermission,
      );
      unawaited(controller.refreshInstallPermission());
      unawaited(ref.read(automaticUpdateControllerProvider).load());
    }
  }

  Future<void> _loadPackageInfo() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() {
        _version = info.version.isEmpty
            ? _fallbackPackageInfo.version
            : info.version;
        _buildNumber = info.buildNumber.isEmpty
            ? _fallbackPackageInfo.buildNumber
            : info.buildNumber;
        _metadataAvailable =
            parseVersion(info.version) != null &&
            int.tryParse(info.buildNumber) != null;
      });
    } catch (_) {
      // 无平台插件时保留 fallback 常量；关于区块仍可正常渲染。
    } finally {
      if (mounted) setState(() => _metadataLoaded = true);
    }
  }

  Future<void> _loadMode() async {
    try {
      final mode = await ref.read(releaseCheckModeStoreProvider).read();
      if (!mounted) return;
      setState(() => _mode = mode);
    } catch (_) {
      if (!mounted) return;
      setState(() => _mode = ReleaseCheckMode.auto);
    } finally {
      if (mounted) setState(() => _modeLoaded = true);
    }
  }

  Future<void> _setMode(ReleaseCheckMode mode) async {
    if (_checking ||
        !_modeLoaded ||
        _modeSaving ||
        ref.read(appUpdateControllerProvider).busy) {
      return;
    }
    setState(() {
      _mode = mode;
      _outcome = null;
      _useAutomaticOutcome = false;
      _modeSaving = true;
    });
    try {
      await ref.read(releaseCheckModeStoreProvider).write(mode);
      if (mounted) ref.read(appUpdateControllerProvider).rememberCheck(null);
    } catch (_) {
      // 写失败不发请求。下次打开读失败会回到自动。
    } finally {
      if (mounted) setState(() => _modeSaving = false);
    }
  }

  Future<void> _onCheckTap(BuildContext context) async {
    if (_checking ||
        _opening ||
        !_metadataLoaded ||
        !_modeLoaded ||
        _modeSaving ||
        ref.read(appUpdateControllerProvider).busy) {
      return;
    }
    if (!_metadataAvailable) {
      setState(() => _outcome = const ReleaseCheckOutcome.failed());
      return;
    }
    await _checkForUpdates();
  }

  Future<void> _checkForUpdates() async {
    setState(() {
      _checking = true;
      _outcome = null;
      _useAutomaticOutcome = false;
    });
    try {
      final outcome = await ref
          .read(releaseLookupProvider)
          .check(localVersion: _version, mode: _mode);
      if (!mounted) return;
      setState(() {
        _checking = false;
        _outcome = outcome;
      });
      if (defaultTargetPlatform == TargetPlatform.android) {
        ref
            .read(appUpdateControllerProvider)
            .rememberCheck(outcome.hasUpdate ? outcome : null);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _outcome = const ReleaseCheckOutcome.failed();
      });
    }
  }

  Future<void> _openReleasePage(BuildContext context) async {
    final outcome = _effectiveOutcome;
    if (outcome == null || _opening) return;
    setState(() => _opening = true);
    try {
      final uri = await ref
          .read(releaseLookupProvider)
          .resolveReleasePage(outcome);
      if (!context.mounted) return;
      if (uri == null) {
        showAppToast(context, AppStrings.of(context).openLinkFailed);
        return;
      }
      final opened = await ref.read(externalLinkServiceProvider).open(uri);
      if (!opened && context.mounted) {
        showAppToast(context, AppStrings.of(context).openLinkFailed);
      }
    } catch (_) {
      if (context.mounted) {
        showAppToast(context, AppStrings.of(context).openLinkFailed);
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openRepository(BuildContext context) async {
    try {
      final opened = await ref
          .read(externalLinkServiceProvider)
          .open(siteMarkRepositoryUri);
      if (!opened && context.mounted) {
        showAppToast(context, AppStrings.of(context).openLinkFailed);
      }
    } catch (_) {
      if (context.mounted) {
        showAppToast(context, AppStrings.of(context).openLinkFailed);
      }
    }
  }

  String? _statusText(AppStrings strings) {
    if (_checking) return strings.checkingForUpdates;
    final outcome = _effectiveOutcome;
    if (outcome == null) return null;
    return switch (outcome.status) {
      ReleaseCheckStatus.upToDate => strings.upToDate,
      ReleaseCheckStatus.updateAvailable => strings.newVersionFound(
        outcome.versionLabel ?? '',
      ),
      ReleaseCheckStatus.failed => strings.checkForUpdatesFailed,
    };
  }

  bool get _showIosNote =>
      !_checking &&
      _outcome?.hasUpdate == true &&
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final update = ref.watch(appUpdateControllerProvider);
    final android = defaultTargetPlatform == TargetPlatform.android;
    final automatic = android
        ? ref.watch(automaticUpdateControllerProvider)
        : null;
    return ListenableBuilder(
      listenable: Listenable.merge([update.phaseChanges, ?automatic]),
      builder: (context, _) {
        final status = _statusText(strings);
        final outcome = _effectiveOutcome;
        final available = outcome?.downloadForBuild(_buildNumber);
        final panel = android && (available != null || update.download != null);
        final theme = Theme.of(context);
        final sourceTitle = switch (_mode) {
          ReleaseCheckMode.auto => strings.releaseCheckAutomatic,
          ReleaseCheckMode.official => strings.releaseCheckOfficialOnly,
          ReleaseCheckMode.mirror => strings.releaseCheckMirrorFirst,
        };
        final sourcePicker = AdaptiveSegmentedButton<ReleaseCheckMode>(
          key: const Key('release-check-mode'),
          style: segmentTapTargetStyle,
          segments: [
            ButtonSegment(
              value: ReleaseCheckMode.auto,
              label: Text(strings.releaseCheckAutomatic),
            ),
            ButtonSegment(
              value: ReleaseCheckMode.official,
              label: Text(strings.releaseCheckOfficialOnly),
            ),
            ButtonSegment(
              value: ReleaseCheckMode.mirror,
              label: Text(strings.releaseCheckMirrorFirst),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (selection) =>
              unawaited(_setMode(selection.single)),
        );
        final locked = _checking || !_modeLoaded || _modeSaving || update.busy;
        return SettingsSectionScaffold(
          title: strings.about,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: const BorderRadius.all(AppRadius.sm),
                      child: Image.asset(
                        'assets/branding/sitemark-icon.png',
                        height: 52,
                        width: 52,
                        cacheWidth: 180,
                        excludeFromSemantics: true,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            strings.appName,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          DefaultTextStyle(
                            style: theme.textTheme.bodyMedium!.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            child: Wrap(
                              spacing: 6,
                              children: [
                                Text(strings.version),
                                Text('$_version+$_buildNumber'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SettingsGroup(
                title: strings.softwareUpdate,
                children: [
                  if (automatic != null)
                    SwitchListTile.adaptive(
                      key: const Key('automatic-update-switch'),
                      secondary: const Icon(Icons.autorenew_rounded),
                      title: Text(strings.automaticUpdateChecks),
                      subtitle: Text(
                        strings.automaticUpdateChecksHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      value: automatic.enabled,
                      onChanged: !automatic.loaded || automatic.saving
                          ? null
                          : (value) async {
                              final saved = await automatic.setEnabled(value);
                              if (!saved && context.mounted) {
                                showAppToast(
                                  context,
                                  strings.updatePreferenceSaveFailed,
                                );
                              }
                              if (saved && value) {
                                unawaited(automatic.checkOnForeground());
                              }
                            },
                    ),
                  ListTile(
                    key: const Key('check-for-updates'),
                    leading: Icon(
                      Icons.system_update_rounded,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    title: Text(strings.checkForUpdates),
                    subtitle:
                        status == null ||
                            (panel &&
                                !_checking &&
                                outcome?.status != ReleaseCheckStatus.failed)
                        ? null
                        : Text(status),
                    trailing: _checking
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    onTap:
                        _checking ||
                            _opening ||
                            !_metadataLoaded ||
                            !_modeLoaded ||
                            _modeSaving ||
                            update.busy
                        ? null
                        : () => unawaited(_onCheckTap(context)),
                  ),
                  if (android &&
                      (outcome?.hasUpdate == true ||
                          update.download != null)) ...[
                    AppUpdatePanel(
                      controller: update,
                      mode: _mode,
                      available: available,
                    ),
                    if (outcome?.hasUpdate == true &&
                        outcome?.downloadForBuild(_buildNumber) == null &&
                        update.download == null)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(strings.updatePackageUnavailable),
                      ),
                  ],
                  if (outcome?.hasUpdate == true)
                    Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: TextButton(
                        key: const Key('open-release-page'),
                        onPressed: _opening
                            ? null
                            : () => unawaited(_openReleasePage(context)),
                        child: Text(strings.openReleasePage),
                      ),
                    ),
                  if (_showIosNote)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        strings.iosPackageNote,
                        key: const Key('ios-release-note'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  if (android)
                    ExpansionTile(
                      key: const Key('update-source-options'),
                      enabled: !locked,
                      leading: const Icon(Icons.public_outlined),
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: Wrap(
                        spacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(strings.updateSource),
                          Text(
                            sourceTitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      children: [
                        IgnorePointer(ignoring: locked, child: sourcePicker),
                      ],
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Text(strings.updateSource),
                          const SizedBox(height: 8),
                          IgnorePointer(ignoring: locked, child: sourcePicker),
                        ],
                      ),
                    ),
                ],
              ),
              SettingsGroup(
                title: strings.appInfo,
                children: [
                  ExpansionTile(
                    leading: const Icon(Icons.shield_outlined),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    title: Text(strings.privacyDetails),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Text(
                        strings.privacyStatements,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        strings.privacySummary,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (android) ...[
                        const SizedBox(height: 8),
                        Text(
                          strings.updatePrivacyNotice,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                  ListTile(
                    key: const Key('github-repository-link'),
                    leading: const Icon(Icons.source_outlined),
                    title: Text(strings.repository),
                    subtitle: const Text(siteMarkRepositoryUrl),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () => _openRepository(context),
                  ),
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: Text(strings.license),
                    subtitle: Text(strings.licenseValue),
                  ),
                  ExpansionTile(
                    shape: const Border(),
                    collapsedShape: const Border(),
                    key: const Key('font-credit'),
                    leading: const Icon(Icons.text_fields_outlined),
                    title: Text(strings.fontCredit),
                    subtitle: Text(strings.fontCreditValue),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      Text(
                        strings.fontCreditDetail,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  ListTile(
                    leading: const Icon(Icons.article_outlined),
                    title: Text(strings.licenses),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: strings.appName,
                      applicationVersion: '$_version+$_buildNumber',
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
