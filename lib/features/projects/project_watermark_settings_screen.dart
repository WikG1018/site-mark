import 'dart:io';

import 'package:intl/intl.dart' show DateFormat;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:sitemark/app.dart';
import 'package:sitemark/data/app_database.dart';
import 'package:sitemark/design_tokens.dart';
import 'package:sitemark/l10n/app_strings.dart';
import 'package:sitemark/shared/ui/adaptive_progress.dart';
import 'package:sitemark/shared/ui/adaptive_toast.dart';
import 'package:sitemark/shared/ui/adaptive_page_scaffold.dart';
import 'package:sitemark/shared/ui/adaptive_segmented_button.dart';
import 'package:sitemark/motion.dart';
import 'package:sitemark/shared/theme/accent_choice_chip.dart'
    show AccentChoiceChip;
import 'package:sitemark/shared/theme/accent_swatches.dart'
    show accentSwatches, accentLabel;

class ProjectWatermarkSettingsScreen extends ConsumerStatefulWidget {
  const ProjectWatermarkSettingsScreen({super.key, required this.projectId});

  final String projectId;

  @override
  ConsumerState<ProjectWatermarkSettingsScreen> createState() =>
      _ProjectWatermarkSettingsScreenState();
}

class _ProjectWatermarkSettingsScreenState
    extends ConsumerState<ProjectWatermarkSettingsScreen> {
  String? _position;
  double? _opacity;
  int? _accentColorArgb;
  double? _fontScale;
  bool _saving = false;
  late Future<Project?> _projectFuture;
  late Future<CaptureRecord?> _preview;

  void _load() {
    final db = ref.read(databaseProvider);
    _projectFuture = db.projectById(widget.projectId);
    _preview = _loadPreview(db, widget.projectId);
  }

  Future<CaptureRecord?> _loadPreview(AppDatabase db, String projectId) async {
    // The preview can fail before the project FutureBuilder mounts its child.
    // A missing preview must never prevent editing the project settings.
    try {
      return await db.latestPreviewOriginal(projectId);
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProjectWatermarkSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _load();
      _saving = false;
      _position = null;
      _opacity = null;
      _accentColorArgb = null;
      _fontScale = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final database = ref.watch(databaseProvider);
    final strings = AppStrings.of(context);
    return AdaptivePageScaffold.raw(
      title: strings.projectWatermarkSettings,
      iosBodyPadding: EdgeInsets.zero,
      body: FutureBuilder<Project?>(
        key: ValueKey(widget.projectId),
        future: _projectFuture,
        builder: (context, snapshot) {
          final project = snapshot.data;
          final waitingForProject =
              project == null &&
              snapshot.connectionState == ConnectionState.waiting;
          final projectLoadFailed = project == null && snapshot.hasError;
          if (project == null) {
            if (waitingForProject) {
              return const Center(child: AdaptiveProgressIndicator());
            }
            return _ResourceUnavailableState(
              key: projectLoadFailed
                  ? const Key('project-load-error')
                  : const Key('project-not-found'),
              icon: projectLoadFailed
                  ? Icons.cloud_off_outlined
                  : Icons.folder_off_outlined,
              message: projectLoadFailed
                  ? strings.projectLoadFailed
                  : strings.projectNotFound,
            );
          }
          _position ??= project.watermarkPosition;
          // Restored backups can carry the other platform's wider values
          // (opacity up to 1.0, font scale down to 0.75). The render pipeline
          // accepts them, but the sliders below are limited to this platform's
          // range — clamp only the displayed initial value so the Slider stays
          // in bounds until the user picks a new one.
          _opacity ??= project.watermarkOpacity.clamp(0.20, 0.95);
          _accentColorArgb ??= project.watermarkAccentColorArgb;
          _fontScale ??= project.watermarkFontScale.clamp(0.80, 1.60);
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                strings.watermarkPreviewTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: const BorderRadius.all(AppRadius.sm),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Container(
                    key: const Key('watermark-preview'),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF8D9AA5), Color(0xFF4E5A65)],
                      ),
                    ),
                    child: FutureBuilder<CaptureRecord?>(
                      key: ValueKey(project.id),
                      future: _preview,
                      builder: (context, snapshot) {
                        final capture = snapshot.data;
                        final time =
                            capture?.watermarkTime ?? capture?.capturedAt;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            CustomPaint(painter: _PreviewGridPainter()),
                            if (capture != null)
                              Image.file(
                                File(capture.originalPath),
                                key: ValueKey(capture.id),
                                excludeFromSemantics: true,
                                fit: BoxFit.cover,
                                cacheWidth:
                                    (MediaQuery.sizeOf(context).width *
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ))
                                        .ceil()
                                        .clamp(256, 1080),
                                errorBuilder: (_, _, _) =>
                                    const SizedBox.shrink(),
                              ),
                            AnimatedAlign(
                              key: const Key('watermark-preview-position'),
                              duration: AppMotion.durationOf(
                                context,
                                AppMotion.pageTransition,
                              ),
                              curve: AppMotion.dockGlide,
                              alignment: _position == 'bottomRight'
                                  ? Alignment.bottomRight
                                  : Alignment.bottomLeft,
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _WatermarkPreviewCard(
                                    title: project.name,
                                    content: capture == null
                                        ? '${strings.workLocation} · ${strings.workContent}'
                                        : '${capture.workLocation} · ${capture.workContent}',
                                    time: time == null
                                        ? strings.watermarkTime
                                        : DateFormat(
                                            'yyyy-MM-dd HH:mm',
                                          ).format(time.toLocal()),
                                    opacity: _opacity!,
                                    accentColor: Color(_accentColorArgb!),
                                    fontScale: _fontScale!,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                strings.watermarkSettingsHint,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              const SizedBox(height: 28),
              Text(
                strings.watermarkPosition,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              AdaptiveSegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'bottomLeft',
                    icon: const Icon(Icons.align_horizontal_left),
                    label: Text(strings.bottomLeft),
                  ),
                  ButtonSegment(
                    value: 'bottomRight',
                    icon: const Icon(Icons.align_horizontal_right),
                    label: Text(strings.bottomRight),
                  ),
                ],
                selected: {_position!},
                onSelectionChanged: (selection) {
                  setState(() => _position = selection.single);
                },
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.watermarkOpacity,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text('${(_opacity! * 100).round()}%'),
                ],
              ),
              Slider.adaptive(
                value: _opacity!,
                min: 0.2,
                max: 0.95,
                divisions: 15,
                label: '${(_opacity! * 100).round()}%',
                onChanged: (value) => setState(() => _opacity = value),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      strings.watermarkFontSize,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text('${(_fontScale! * 100).round()}%'),
                ],
              ),
              Slider.adaptive(
                key: const Key('project-font-scale-slider'),
                value: _fontScale!,
                min: 0.80,
                max: 1.60,
                divisions: 16,
                label: '${(_fontScale! * 100).round()}%',
                onChanged: (value) => setState(() => _fontScale = value),
              ),
              const SizedBox(height: 20),
              Text(
                strings.accentColor,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final swatch in accentSwatches)
                    AccentChoiceChip(
                      key: swatch.key,
                      argb: swatch.argb,
                      label: accentLabel(strings, swatch.argb),
                      selected: _accentColorArgb == swatch.argb,
                      onSelected: () =>
                          setState(() => _accentColorArgb = swatch.argb),
                    ),
                ],
              ),
              const SizedBox(height: 36),
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(database),
                icon: _saving
                    ? const AdaptiveProgressIndicator(size: 18)
                    : const Icon(Icons.check),
                label: Text(strings.save),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _save(AppDatabase database) async {
    final route = ModalRoute.of(context);
    if (_saving || route == null || !route.isCurrent) return;
    final project = _projectFuture;
    setState(() => _saving = true);
    try {
      await database.updateProjectWatermarkSettings(
        projectId: widget.projectId,
        position: _position!,
        opacity: _opacity!,
        accentColorArgb: _accentColorArgb!,
        fontScale: _fontScale!,
      );
    } catch (_) {
      if (mounted && project == _projectFuture && route.isCurrent) {
        showAppToast(
          context,
          AppStrings.of(context).watermarkSettingsSaveFailed,
        );
      }
      return;
    } finally {
      if (mounted && project == _projectFuture) setState(() => _saving = false);
    }
    // A popped page stays mounted during its reverse transition.
    if (mounted &&
        project == _projectFuture &&
        route.isCurrent &&
        context.canPop()) {
      context.pop();
    }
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

class _WatermarkPreviewCard extends StatelessWidget {
  const _WatermarkPreviewCard({
    required this.title,
    required this.content,
    required this.time,
    required this.opacity,
    required this.accentColor,
    required this.fontScale,
  });

  final String title, content, time;
  final double opacity;
  final Color accentColor;
  final double fontScale;

  @override
  Widget build(BuildContext context) {
    final baseStyle = TextStyle(
      color: Colors.white,
      fontSize: 11 * fontScale,
      height: 1.4,
    );
    return Container(
      key: const Key('watermark-preview-panel'),
      constraints: const BoxConstraints(maxWidth: 236),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xff081412).withValues(alpha: opacity),
        borderRadius: const BorderRadius.all(AppRadius.xs),
        border: Border(left: BorderSide(color: accentColor, width: 3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: baseStyle.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            content,
            style: baseStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            time,
            style: baseStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _PreviewGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.10)
      ..strokeWidth = 1;
    const step = 24.0;
    for (var x = 0.0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
