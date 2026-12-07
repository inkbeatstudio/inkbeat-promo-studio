import 'dart:io';

import 'package:flutter/material.dart';
import 'package:project_core/project_core.dart';

import '../export/exporter.dart';
import '../strings.dart';
import '../theme.dart';

sealed class ExportOutcome {
  const ExportOutcome();
}

class ExportSucceeded extends ExportOutcome {
  const ExportSucceeded(this.result);

  final ExportResult result;
}

class ExportWasCancelled extends ExportOutcome {
  const ExportWasCancelled();
}

class ExportError extends ExportOutcome {
  const ExportError(this.message, {required this.usedHardware});

  final String message;
  final bool usedHardware;
}

Future<ExportOutcome?> runExportDialog(
  BuildContext context, {
  required Exporter exporter,
  required Project project,
  required String outputPath,
  required ExportPreset preset,
  required bool preferHardware,
}) {
  return showDialog<ExportOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ExportDialog(
      exporter: exporter,
      project: project,
      outputPath: outputPath,
      preset: preset,
      preferHardware: preferHardware,
    ),
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({
    required this.exporter,
    required this.project,
    required this.outputPath,
    required this.preset,
    required this.preferHardware,
  });

  final Exporter exporter;
  final Project project;
  final String outputPath;
  final ExportPreset preset;
  final bool preferHardware;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  final CancelToken _cancel = CancelToken();
  ExportProgress _progress = const ExportProgress(ExportPhase.preparing, 0, 0);

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    ExportOutcome outcome;
    try {
      final r = await widget.exporter.export(
        widget.project,
        widget.outputPath,
        widget.preset,
        preferHardware: widget.preferHardware,
        cancel: _cancel,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      outcome = ExportSucceeded(r);
    } on ExportCancelled {
      outcome = const ExportWasCancelled();
    } on ExportNoSpace catch (e) {
      final text = mounted ? S.of(context).notEnoughSpace(formatBytes(e.requiredBytes), formatBytes(e.availableBytes)) : '$e';
      outcome = ExportError(text, usedHardware: false);
    } catch (e) {
      final text = '$e';
      final missingMedia = text.contains('inkbeat_media') || text.contains('mfplat') || text.contains('MFStartup');
      outcome = ExportError(missingMedia && mounted ? S.of(context).mediaUnavailable : text, usedHardware: !missingMedia && widget.preferHardware);
    }
    if (mounted) Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final p = _progress;
    final label = switch (p.phase) {
      ExportPhase.preparing => s.preparing,
      ExportPhase.encoding => s.framesProgress(p.framesDone, p.framesTotal),
      ExportPhase.finalizing => s.finalizing,
    };
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(s.exporting),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              LinearProgressIndicator(
                key: const Key('exportProgress'),
                value: p.phase == ExportPhase.encoding ? p.fraction : null,
              ),
              const SizedBox(height: Space.m),
              Text(label, style: TextStyle(color: c.muted)),
              const SizedBox(height: Space.xs),
              Text(_shortName(widget.outputPath), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (Platform.isAndroid || Platform.isIOS) ...<Widget>[
                const SizedBox(height: Space.s),
                Text(s.exportKeepOpen, style: TextStyle(color: c.muted, fontSize: 12)),
              ],
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('cancelExport'),
            onPressed: _cancel.isCancelled ? null : () => setState(_cancel.cancel),
            child: Text(s.cancel),
          ),
        ],
      ),
    );
  }
}

String formatBytes(int bytes) {
  const mb = 1024 * 1024;
  const gb = 1024 * mb;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  return '${(bytes / mb).toStringAsFixed(bytes < 10 * mb ? 1 : 0)} MB';
}

String _shortName(String path) => path.split(RegExp(r'[\\/]')).last;

Future<void> showInFolder(String path) async {
  if (Platform.isWindows) {
    await Process.start('explorer.exe', <String>['/select,', path]);
  }
}
