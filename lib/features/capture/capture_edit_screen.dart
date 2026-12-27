import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/data/app_database.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/shared/ui/adaptive_progress.dart';
import 'package:sitemark/shared/ui/adaptive_toast.dart';
import 'package:sitemark/shared/ui/adaptive_page_scaffold.dart';
import 'package:sitemark/workflow/capture_workflow.dart';
import 'package:sitemark/features/capture/watermark_time_field.dart';

class CaptureEditScreen extends ConsumerStatefulWidget {
  const CaptureEditScreen({
    super.key,
    required this.projectId,
    required this.captureId,
  });

  final String projectId;
  final String captureId;

  @override
  ConsumerState<CaptureEditScreen> createState() => _CaptureEditScreenState();
}

class _CaptureEditScreenState extends ConsumerState<CaptureEditScreen> {
  final _formKey = GlobalKey<FormState>();
  final _location = TextEditingController();
  final _content = TextEditingController();
  final _photographer = TextEditingController();
  final _notes = TextEditingController();
  bool _initialized = false;
  bool _working = false;
  DateTime? _watermarkTime;
  late Future<CaptureRecord?> _captureFuture;

  @override
  void initState() {
    super.initState();
    _captureFuture = ref.read(databaseProvider).captureById(widget.captureId);
  }

  @override
  void didUpdateWidget(covariant CaptureEditScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.captureId != widget.captureId) {
      _initialized = false;
      _working = false;
      _captureFuture = ref.read(databaseProvider).captureById(widget.captureId);
    }
  }

  @override
  void dispose() {
    _location.dispose();
    _content.dispose();
    _photographer.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _initialize(CaptureRecord capture) {
    if (_initialized) return;
    _initialized = true;
    _location.text = capture.workLocation;
    _content.text = capture.workContent;
    _photographer.text = capture.photographer;
    _notes.text = capture.notes ?? '';
    _watermarkTime = capture.watermarkTime;
  }

  Future<void> _save() async {
    final route = ModalRoute.of(context);
    if (_working ||
        route == null ||
        !route.isCurrent ||
        !_formKey.currentState!.validate()) {
      return;
    }
    final capture = _captureFuture;
    setState(() => _working = true);
    try {
      await ref
          .read(captureWorkflowProvider)
          .regenerateCapture(
            captureId: widget.captureId,
            edits: CaptureEdits(
              workLocation: _location.text,
              workContent: _content.text,
              photographer: _photographer.text,
              notes: _notes.text.trim().isEmpty ? null : _notes.text,
              watermarkTime: _watermarkTime,
              updateWatermarkTime: true,
            ),
          );
    } catch (_) {
      if (mounted && capture == _captureFuture && route.isCurrent) {
        showAppToast(context, AppStrings.of(context).regenerationFailed);
      }
      return;
    } finally {
      if (mounted && capture == _captureFuture) {
        setState(() => _working = false);
      }
    }
    if (!mounted || capture != _captureFuture || !route.isCurrent) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/projects/${widget.projectId}/captures/${widget.captureId}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return FutureBuilder<CaptureRecord?>(
      key: ValueKey(widget.captureId),
      future: _captureFuture,
      builder: (context, snapshot) {
        final capture = snapshot.data;
        final waitingForCapture =
            capture == null &&
            snapshot.connectionState == ConnectionState.waiting;
        final captureLoadFailed = capture == null && snapshot.hasError;
        final captureMissing =
            capture == null && !waitingForCapture && !captureLoadFailed;
        if (capture != null) _initialize(capture);
        return AdaptivePageScaffold.raw(
          title: strings.editRecord,
          bottomNavigationBar: capture == null
              ? null
              : SafeArea(
                  minimum: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                  child: FilledButton.icon(
                    onPressed: _working ? null : _save,
                    icon: _working
                        ? const AdaptiveProgressIndicator(size: 18)
                        : const Icon(Icons.auto_awesome_outlined),
                    label: Text(strings.regenerateWatermark),
                  ),
                ),
          body: waitingForCapture
              ? const Center(child: AdaptiveProgressIndicator())
              : captureLoadFailed
              ? _ResourceUnavailableState(
                  key: const Key('capture-load-error'),
                  icon: Icons.cloud_off_outlined,
                  message: strings.captureLoadFailed,
                )
              : captureMissing
              ? _ResourceUnavailableState(
                  key: const Key('capture-not-found'),
                  icon: Icons.photo_outlined,
                  message: strings.captureNotFound,
                )
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      _EditField(
                        fieldKey: const Key('edit-work-location'),
                        controller: _location,
                        label: strings.workLocation,
                        error: strings.requiredField,
                      ),
                      const SizedBox(height: 16),
                      _EditField(
                        fieldKey: const Key('edit-work-content'),
                        controller: _content,
                        label: strings.workContent,
                        error: strings.requiredField,
                        maxLines: 2,
                      ),
                      const SizedBox(height: 16),
                      _EditField(
                        fieldKey: const Key('edit-photographer'),
                        controller: _photographer,
                        label: strings.photographer,
                        error: strings.requiredField,
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _notes,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: strings.notesOptional,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(strings.immutableEvidence),
                        ),
                      ),
                      WatermarkTimeField(
                        value: _watermarkTime,
                        originalTime: capture!.capturedAt,
                        enabled: !_working,
                        onChanged: (value) =>
                            setState(() => _watermarkTime = value),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _ResourceUnavailableState extends StatelessWidget {
  const _ResourceUnavailableState({
    super.key,
    required this.icon,
    required this.message,
  });

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _EditField extends StatelessWidget {
  const _EditField({
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.error,
    this.maxLines = 1,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String error;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      maxLines: maxLines,
      decoration: InputDecoration(labelText: label),
      validator: (value) =>
          value == null || value.trim().isEmpty ? error : null,
    );
  }
}
