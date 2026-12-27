// lib/features/settings/sections/nas_sync_section_screen.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/background/nas_background_scheduler.dart';
import 'package:sitemark/data/nas_sync_database.dart';
import 'package:sitemark/domain/nas_sync.dart';
import 'package:sitemark/features/settings/app_setting_controller.dart';
import 'package:sitemark/features/settings/settings_section_scaffold.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/shared/ui/adaptive_dialog.dart';
import 'package:sitemark/shared/ui/adaptive_progress.dart';
import 'package:sitemark/shared/ui/adaptive_segmented_button.dart';
import 'package:sitemark/shared/ui/adaptive_toast.dart';
import 'package:sitemark/src/rust/api/nas.dart' as rust_api;
import 'package:sitemark/src/rust/nas.dart' as rust;
import 'package:sitemark/workflow/nas_sync_service.dart'
    show NasImportCandidate, NasSyncSnapshot;

/// NAS sync configuration (settings, data & safety). The password lives in
/// secure storage only — the form keeps it in memory and writes it through
/// the credential store on save.
class NasSyncSectionScreen extends ConsumerStatefulWidget {
  const NasSyncSectionScreen({super.key});

  @override
  ConsumerState<NasSyncSectionScreen> createState() =>
      _NasSyncSectionScreenState();
}

class _NasSyncSectionScreenState extends ConsumerState<NasSyncSectionScreen> {
  final _hostController = TextEditingController();
  final _portController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _rootController = TextEditingController();

  String _protocol = 'webdav';
  bool _secureTls = true;
  bool _acceptInvalidTls = false;
  bool _wifiOnly = true;
  bool _enabled = false;
  String _syncMode = 'upload_only';
  String? _knownFingerprint;
  bool _passwordSet = false;
  bool _loaded = false;
  bool _saving = false;
  bool _testing = false;
  bool _retrying = false;
  int _pendingCount = 0;
  int _failedCount = 0;
  int _uploadedCount = 0;
  String? _lastFailureCode;
  bool _hostKeyBlocked = false;
  StreamSubscription? _stateSubscription;

  @override
  void initState() {
    super.initState();
    _stateSubscription = ref
        .read(nasSyncCoordinatorProvider)
        .state
        .listen(_applySnapshot);
    _load();
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _rootController.dispose();
    super.dispose();
  }

  void _applySnapshot(NasSyncSnapshot snapshot) {
    if (!mounted) return;
    setState(() {
      _pendingCount = snapshot.pendingCount;
      _failedCount = snapshot.failedCount;
      _uploadedCount = snapshot.uploadedCount;
      _lastFailureCode = snapshot.lastFailureCode;
      _hostKeyBlocked = snapshot.hostKeyBlocked;
    });
  }

  Future<void> _load() async {
    final database = ref.read(databaseProvider);
    final config = await database.nasSyncConfig();
    final password = await ref.read(nasCredentialStoreProvider).read();
    final states = await database.allNasUploadStates();
    if (!mounted) return;
    setState(() {
      _protocol = config.protocol;
      _hostController.text = config.host;
      _portController.text = config.port?.toString() ?? '';
      _usernameController.text = config.username;
      _rootController.text = config.rootPath;
      _secureTls = config.secureTls;
      _acceptInvalidTls = config.acceptInvalidTls;
      _wifiOnly = config.wifiOnly;
      _enabled = config.enabled;
      _syncMode = config.syncMode;
      _knownFingerprint = config.knownSftpFingerprint;
      _passwordSet = password != null && password.isNotEmpty;
      _pendingCount = states
          .where((row) => row.status == NasUploadStatus.pending)
          .length;
      _failedCount = states
          .where((row) => row.status == NasUploadStatus.failed)
          .length;
      _uploadedCount = states
          .where((row) => row.status == NasUploadStatus.uploaded)
          .length;
      for (final row in states) {
        final code = row.failureCode;
        if (code == null) continue;
        if (code == 'host_key_changed') _hostKeyBlocked = true;
        if (row.status == NasUploadStatus.failed) _lastFailureCode = code;
      }
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    if (!_loaded) {
      return SettingsSectionScaffold(
        title: strings.nasSync,
        body: const Center(child: AdaptiveProgressIndicator()),
      );
    }
    return SettingsSectionScaffold(
      title: strings.nasSync,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            key: const Key('nas-enable-switch'),
            title: Text(strings.nasEnable),
            value: _enabled,
            onChanged: (value) => _setEnabled(value),
          ),
          const SizedBox(height: 12),
          Text(
            strings.nasProtocol,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          AdaptiveSegmentedButton<String>(
            key: const Key('nas-protocol-segmented'),
            style: segmentTapTargetStyle,
            segments: [
              ButtonSegment(
                value: 'webdav',
                label: Text(strings.nasProtocolWebdav),
              ),
              ButtonSegment(
                value: 'sftp',
                label: Text(strings.nasProtocolSftp),
              ),
              ButtonSegment(value: 'smb', label: Text(strings.nasProtocolSmb)),
            ],
            selected: {_protocol},
            onSelectionChanged: (value) =>
                setState(() => _protocol = value.first),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('nas-host-field'),
            controller: _hostController,
            decoration: InputDecoration(
              labelText: strings.nasHost,
              hintText: strings.nasHostHint,
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('nas-port-field'),
            controller: _portController,
            decoration: InputDecoration(
              labelText: strings.nasPort,
              hintText: _portHint(strings),
              counterText: '',
            ),
            keyboardType: TextInputType.number,
            maxLength: 5,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('nas-username-field'),
            controller: _usernameController,
            decoration: InputDecoration(labelText: strings.nasUsername),
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('nas-password-field'),
            controller: _passwordController,
            decoration: InputDecoration(
              labelText: strings.nasPassword,
              helperText: _passwordSet ? strings.nasPasswordKeepHint : null,
              suffixIcon: _passwordSet
                  ? IconButton(
                      key: const Key('nas-clear-password'),
                      tooltip: strings.nasClearPassword,
                      icon: const Icon(Icons.clear),
                      onPressed: _busy ? null : () => _clearPassword(strings),
                    )
                  : null,
            ),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('nas-root-field'),
            controller: _rootController,
            decoration: InputDecoration(
              labelText: strings.nasRootPath,
              hintText: _rootHint(strings),
            ),
            autocorrect: false,
            enableSuggestions: false,
          ),
          if (_protocol == 'webdav') ...[
            const SizedBox(height: 8),
            SwitchListTile.adaptive(
              title: Text(strings.nasSecureTls),
              value: _secureTls,
              onChanged: (value) => setState(() => _secureTls = value),
            ),
            if (_secureTls)
              SwitchListTile.adaptive(
                title: Text(strings.nasAcceptInvalidTls),
                value: _acceptInvalidTls,
                onChanged: (value) => setState(() => _acceptInvalidTls = value),
              ),
          ],
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            key: const Key('nas-wifi-only-switch'),
            title: Text(strings.nasWifiOnly),
            value: _wifiOnly,
            onChanged: (value) => setState(() => _wifiOnly = value),
          ),
          const SizedBox(height: 8),
          Text(
            strings.nasSyncDirection,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          AdaptiveSegmentedButton<String>(
            key: const Key('nas-sync-direction'),
            style: segmentTapTargetStyle,
            segments: [
              ButtonSegment(
                value: 'upload_only',
                label: Text(strings.nasSyncDirectionUploadOnly),
              ),
              ButtonSegment(
                value: 'two_way',
                label: Text(strings.nasSyncDirectionTwoWay),
              ),
            ],
            selected: {_syncMode},
            onSelectionChanged: (value) =>
                setState(() => _syncMode = value.first),
          ),
          const SizedBox(height: 8),
          Text(
            strings.nasSyncDirectionHelp,
            key: const Key('nas-sync-direction-help'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_syncMode == 'two_way') ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('nas-import-button'),
              onPressed: _busy || !_enabled
                  ? null
                  : () => _importFromNas(strings),
              icon: const Icon(Icons.download_outlined),
              label: Text(strings.nasImportFromNas),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('nas-test-connection-button'),
                  onPressed: _busy ? null : () => _testConnection(strings),
                  icon: const Icon(Icons.wifi_tethering),
                  label: Text(strings.nasTestConnection),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('nas-save-button'),
                  onPressed: _busy ? null : () => _save(strings),
                  icon: const Icon(Icons.save_outlined),
                  label: Text(strings.nasSave),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            strings.nasQueueSummary(
              _pendingCount,
              _failedCount,
              _uploadedCount,
            ),
            key: const Key('nas-queue-summary'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (_lastFailureCode != null) ...[
            const SizedBox(height: 4),
            Text(
              key: const Key('nas-last-failure'),
              '${strings.nasLastFailureLabel}: ${_errorText(strings, _lastFailureCode!)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          if (_hostKeyBlocked) ...[
            const SizedBox(height: 8),
            Text(
              key: const Key('nas-host-key-blocked'),
              strings.nasHostKeyBlockedBanner,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
          if (_lastFailureCode != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                key: const Key('nas-fix-failure'),
                onPressed: _busy ? null : () => _fixFailure(strings),
                child: Text(_fixLabel(strings)),
              ),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('nas-retry-button'),
            onPressed: _failedCount > 0 && !_busy ? () => _retryFailed() : null,
            child: Text(strings.nasRetryFailed),
          ),
          const SizedBox(height: 8),
          Text(
            strings.nasPrivacyNote,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          ExpansionTile(
            key: const Key('nas-usage'),
            title: Text(strings.nasUsageTitle),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  strings.nasUsageBody,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  String _portHint(AppStrings strings) => switch (_protocol) {
    'sftp' => strings.nasPortHintSftp,
    'smb' => strings.nasPortHintSmb,
    _ => strings.nasPortHintWebdav,
  };

  String _rootHint(AppStrings strings) =>
      _protocol == 'smb' ? strings.nasSmbRootPathHint : strings.nasRootPathHint;

  int? _parsedPort() {
    final text = _portController.text.trim();
    if (text.isEmpty) return null;
    return int.tryParse(text);
  }

  rust.NasConfig _configFromForm(String password) => rust.NasConfig(
    protocol: switch (_protocol) {
      'sftp' => rust.NasProtocol.sftp,
      'smb' => rust.NasProtocol.smb,
      _ => rust.NasProtocol.webdav,
    },
    host: _hostController.text.trim(),
    port: _parsedPort(),
    username: _usernameController.text.trim(),
    password: password,
    rootPath: _rootController.text.trim().isEmpty
        ? '/'
        : _rootController.text.trim(),
    secureTls: _secureTls,
    acceptInvalidTls: _acceptInvalidTls,
    knownSftpFingerprint: _knownFingerprint,
  );

  bool get _busy => _saving || _testing || _retrying;

  /// Ports outside 1–65535 never reach Rust: u16 decoding would surface as
  /// an opaque transport error instead of a friendly message.
  bool _hasPortError() {
    final text = _portController.text.trim();
    if (text.isEmpty) return false;
    final port = int.tryParse(text);
    return port == null || port < 1 || port > 65535;
  }

  Future<bool> _ensureLocalNetwork(AppStrings strings, String host) async {
    final allowed = await ref
        .read(localNetworkAccessProvider)
        .ensureForHost(host);
    if (allowed) return true;
    if (!mounted) return false;
    showAppToast(context, strings.nasLocalNetworkRequired);
    return false;
  }

  Future<void> _persistFingerprint(String fingerprint) async {
    await ref
        .read(databaseProvider)
        .saveNasSyncConfig(
          protocol: _protocol,
          host: _hostController.text.trim(),
          port: _parsedPort(),
          username: _usernameController.text.trim(),
          rootPath: _rootController.text.trim().isEmpty
              ? '/'
              : _rootController.text.trim(),
          secureTls: _secureTls,
          acceptInvalidTls: _acceptInvalidTls,
          knownSftpFingerprint: fingerprint,
          wifiOnly: _wifiOnly,
          enabled: _enabled,
          syncMode: _syncMode,
        );
  }

  Future<void> _testConnection(AppStrings strings) async {
    final host = _hostController.text.trim();
    if (host.isEmpty) {
      showAppToast(context, strings.nasHostRequired);
      return;
    }
    if (_hasPortError()) {
      showAppToast(context, strings.nasPortInvalid);
      return;
    }
    if (!await _ensureLocalNetwork(strings, host)) return;
    setState(() => _testing = true);
    // The probe must reflect what uploads would actually use: an untouched
    // password field means the stored credential, not an empty one.
    var password = _passwordController.text;
    if (password.isEmpty) {
      password = await ref.read(nasCredentialStoreProvider).read() ?? '';
    }
    final config = _configFromForm(password);
    String? failure;
    var cancelled = false;
    try {
      final details = await rust_api.nasTestConnection(config: config);
      final fingerprint = details.sftpFingerprint;
      if (fingerprint != null && fingerprint != _knownFingerprint) {
        final accepted = await _confirmFingerprint(fingerprint, strings);
        if (!accepted) {
          cancelled = true;
          return;
        }
        setState(() => _knownFingerprint = fingerprint);
        await _persistFingerprint(fingerprint);
      }
    } on rust.NasError catch (error) {
      failure = error.code.name;
    } on Object {
      // Anything outside the Rust taxonomy (bridge/transport breakage)
      // degrades to the same friendly category as a protocol error.
      failure = 'protocol_error';
    } finally {
      if (mounted) setState(() => _testing = false);
    }
    if (!mounted || cancelled) return;
    showAppToast(
      context,
      failure == null ? strings.nasTestSucceeded : _errorText(strings, failure),
    );
  }

  Future<bool> _confirmFingerprint(
    String fingerprint,
    AppStrings strings,
  ) async {
    final accepted = await showAppDialog<bool>(
      context: context,
      title: Text(strings.nasFingerprintTitle),
      content: Text(strings.nasFingerprintBody(fingerprint)),
      actions: [
        AppDialogAction(
          label: MaterialLocalizations.of(context).cancelButtonLabel,
          result: false,
        ),
        AppDialogAction(
          key: const Key('nas-fingerprint-accept'),
          label: strings.nasFingerprintAccept,
          result: true,
          isDefault: true,
        ),
      ],
    );
    return accepted ?? false;
  }

  Future<void> _save(AppStrings strings) async {
    final host = _hostController.text.trim();
    if (host.isEmpty && _enabled) {
      showAppToast(context, strings.nasHostRequired);
      return;
    }
    if (_hasPortError()) {
      showAppToast(context, strings.nasPortInvalid);
      return;
    }
    final typedPassword = _passwordController.text;
    if (_enabled && !_passwordSet && typedPassword.isEmpty) {
      showAppToast(context, strings.nasPasswordRequired);
      return;
    }
    if (host.isNotEmpty && !await _ensureLocalNetwork(strings, host)) return;
    setState(() => _saving = true);
    var targetChanged = false;
    try {
      final database = ref.read(databaseProvider);
      final previous = await database.nasSyncConfig();
      targetChanged =
          previous.host.isNotEmpty &&
          (previous.protocol != _protocol ||
              previous.host != host ||
              previous.port != _parsedPort() ||
              previous.rootPath !=
                  (_rootController.text.trim().isEmpty
                      ? '/'
                      : _rootController.text.trim()));
      final store = ref.read(nasCredentialStoreProvider);
      await database.saveNasSyncConfig(
        protocol: _protocol,
        host: host,
        port: _parsedPort(),
        username: _usernameController.text.trim(),
        rootPath: _rootController.text.trim().isEmpty
            ? '/'
            : _rootController.text.trim(),
        secureTls: _secureTls,
        acceptInvalidTls: _acceptInvalidTls,
        knownSftpFingerprint: _knownFingerprint,
        wifiOnly: _wifiOnly,
        enabled: _enabled,
        syncMode: _syncMode,
      );
      if (mounted) ref.invalidate(nasEnabledProvider);
      if (typedPassword.isNotEmpty) {
        await store.write(typedPassword);
        _passwordController.clear();
      } else if (!_passwordSet) {
        await store.delete();
      }
      if (_enabled) {
        // Keep the periodic catch-up armed so queued work drains after
        // the process is killed.
        try {
          await scheduleNasBackgroundDrain(enabled: true);
        } on Object {
          // Best-effort: foreground drain still runs.
        }
      } else {
        try {
          await cancelNasBackgroundDrain();
        } on Object {
          // Best-effort: a failed cancel leaves a no-op periodic task.
        }
      }
    } on Object {
      if (!mounted) return;
      showAppToast(context, strings.nasSaveFailed);
      return;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    setState(() => _passwordSet = true);
    showAppToast(
      context,
      targetChanged ? strings.nasRequeuedForTargetChange : strings.nasSaved,
    );
  }

  Future<void> _setEnabled(bool value) async {
    // Enabling with no target would flip the switch while nothing was
    // persisted; keep the switch off until a host exists.
    if (value && _hostController.text.trim().isEmpty) {
      showAppToast(context, AppStrings.of(context).nasHostRequired);
      return;
    }
    // Enabling without a credential would burn the queue on config_invalid.
    if (value && !_passwordSet && _passwordController.text.isEmpty) {
      showAppToast(context, AppStrings.of(context).nasPasswordRequired);
      return;
    }
    setState(() => _enabled = value);
    // Persist immediately: the toggle is the master switch of the queue.
    await _save(AppStrings.of(context));
  }

  Future<void> _clearPassword(AppStrings strings) async {
    setState(() => _saving = true);
    try {
      await ref.read(nasCredentialStoreProvider).delete();
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _passwordSet = false;
          _passwordController.clear();
        });
      }
    }
    if (!mounted) return;
    showAppToast(context, strings.nasPasswordCleared);
  }

  Future<void> _retryFailed() async {
    setState(() => _retrying = true);
    try {
      await ref.read(nasSyncCoordinatorProvider).retryFailedUploads();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _importFromNas(AppStrings strings) async {
    setState(() => _retrying = true);
    List<NasImportCandidate> candidates;
    try {
      candidates = await ref
          .read(nasSyncCoordinatorProvider)
          .previewNasImport();
    } catch (_) {
      if (mounted) {
        setState(() => _retrying = false);
        showAppToast(context, strings.nasSaveFailed);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _retrying = false);
    if (candidates.isEmpty) {
      showAppToast(context, strings.nasImportPickerEmpty);
      return;
    }
    final selected = await _pickImportProjects(strings, candidates);
    if (selected == null || selected.isEmpty || !mounted) return;
    setState(() => _retrying = true);
    var imported = 0;
    try {
      imported = await ref
          .read(nasSyncCoordinatorProvider)
          .importNasProjects(selected);
    } catch (_) {
      if (mounted) showAppToast(context, strings.nasSaveFailed);
      return;
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
    if (!mounted) return;
    showAppToast(
      context,
      imported == 0
          ? strings.nasImportNothing
          : strings.nasImportedCount(imported),
    );
  }

  Future<List<NasImportCandidate>?> _pickImportProjects(
    AppStrings strings,
    List<NasImportCandidate> candidates,
  ) {
    final checked = {
      for (final candidate in candidates) candidate.projectKey: true,
    };
    return showDialog<List<NasImportCandidate>>(
      context: context,
      animationStyle: AppMotion.dialogStyleOf(context),
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: Text(strings.nasImportPickerTitle),
              content: SizedBox(
                width: 360,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: candidates.length,
                  itemBuilder: (context, index) {
                    final candidate = candidates[index];
                    final subtitle = candidate.existsLocally
                        ? strings.nasImportProjectSubtitle(candidate.photoCount)
                        : '${strings.nasImportNewProjectTag} · '
                              '${strings.nasImportProjectSubtitle(candidate.photoCount)}';
                    return CheckboxListTile(
                      key: Key('nas-import-${candidate.projectKey}'),
                      value: checked[candidate.projectKey] ?? false,
                      title: Text(candidate.projectKey),
                      subtitle: Text(subtitle),
                      onChanged: (value) {
                        setState(() {
                          checked[candidate.projectKey] = value ?? false;
                        });
                      },
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                ),
                FilledButton(
                  key: const Key('nas-import-confirm'),
                  onPressed: () {
                    final selected = candidates
                        .where(
                          (candidate) => checked[candidate.projectKey] ?? false,
                        )
                        .toList();
                    Navigator.of(dialogContext).pop(selected);
                  },
                  child: Text(strings.nasImportConfirm),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _errorText(AppStrings strings, String code) => switch (code) {
    'connection_failed' => strings.nasErrorConnectionFailed,
    'auth_failed' => strings.nasErrorAuthFailed,
    'timeout' => strings.nasErrorTimeout,
    'tls_error' => strings.nasErrorTlsError,
    'tls_unsupported' => strings.nasErrorTlsUnsupported,
    'host_key_changed' => strings.nasErrorHostKeyChanged,
    'quota_insufficient' => strings.nasErrorQuotaInsufficient,
    'path_invalid' => strings.nasErrorPathInvalid,
    'local_io' => strings.nasErrorLocalIo,
    'config_invalid' => strings.nasErrorConfigInvalid,
    _ => strings.nasErrorProtocolError,
  };

  String _fixLabel(AppStrings strings) => switch (_lastFailureCode) {
    'host_key_changed' => strings.nasFixConnectionTest,
    'auth_failed' || 'config_invalid' => strings.nasFixCheckPassword,
    _ => strings.nasFixRetry,
  };

  Future<void> _fixFailure(AppStrings strings) async {
    switch (_lastFailureCode) {
      case 'host_key_changed':
        await _testConnection(strings);
      case 'auth_failed' || 'config_invalid':
        if (!mounted) return;
        showAppToast(context, strings.nasPasswordRequired);
      default:
        await _retryFailed();
    }
  }
}
