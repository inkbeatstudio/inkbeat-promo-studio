import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../app_services.dart';
import '../strings.dart';
import '../theme.dart';
import '../version.dart';
import 'updater.dart';

Future<void> showUpdateDialog(BuildContext context, AppServices services, ReleaseInfo release) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(services: services, release: release),
  );
}

enum _Stage { info, downloading, ready, failed }

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({required this.services, required this.release});

  final AppServices services;
  final ReleaseInfo release;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  _Stage _stage = _Stage.info;
  int _done = 0;
  int _total = 0;
  String _error = '';
  File? _file;
  UpdateToken? _token;

  bool get _installable => !widget.services.portable && widget.release.canInstall && widget.services.updater != null;

  Future<void> _download() async {
    final updater = widget.services.updater;
    if (updater == null) return;
    final token = UpdateToken();
    setState(() {
      _stage = _Stage.downloading;
      _token = token;
      _done = 0;
      _total = widget.release.installer?.size ?? 0;
    });
    try {
      final dir = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}InkBeat-update');
      final file = await updater.downloadInstaller(widget.release, dir, cancel: token, onProgress: (d, t) {
        if (mounted) {
          setState(() {
            _done = d;
            _total = t;
          });
        }
      });
      if (!mounted) return;
      setState(() {
        _file = file;
        _stage = _Stage.ready;
      });
    } on UpdateCancelled {
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _stage = _Stage.failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = InkBeatThemeColors.of(context);
    final t = Theme.of(context).textTheme;
    final r = widget.release;
    final fraction = _total > 0 ? (_done / _total).clamp(0.0, 1.0) : null;

    final body = switch (_stage) {
      _Stage.info => <Widget>[
          Text(s.updateFromTo(appVersion, r.version.toString()), style: t.bodyLarge),
          if (r.notes.isNotEmpty) ...<Widget>[
            const SizedBox(height: Space.m),
            Text(s.whatsNew, style: t.titleSmall),
            const SizedBox(height: Space.xs),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(child: SelectableText(r.notes, style: t.bodyMedium)),
            ),
          ],
          const SizedBox(height: Space.m),
          Text(
            _installable ? s.updateInstallHint : (widget.services.portable ? s.updatePortableHint : s.updateManualHint),
            style: t.bodySmall?.copyWith(color: c.muted),
          ),
        ],
      _Stage.downloading => <Widget>[
          LinearProgressIndicator(key: const Key('updateProgress'), value: fraction),
          const SizedBox(height: Space.m),
          Text(s.downloadingUpdate(_mb(_done), _mb(_total)), style: TextStyle(color: c.muted)),
        ],
      _Stage.ready => <Widget>[
          Text(s.updateReady, style: t.bodyLarge),
          const SizedBox(height: Space.s),
          Text(s.updateReadyHint, style: t.bodySmall?.copyWith(color: c.muted)),
        ],
      _Stage.failed => <Widget>[
          Text(s.updateFailed, style: t.bodyLarge?.copyWith(color: c.danger)),
          const SizedBox(height: Space.s),
          SelectableText(_error, style: t.bodySmall?.copyWith(color: c.muted)),
        ],
    };

    final actions = switch (_stage) {
      _Stage.info => <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.later)),
          if (_installable)
            FilledButton(key: const Key('downloadUpdate'), onPressed: _download, child: Text(s.downloadAndInstall))
          else
            FilledButton(
              key: const Key('openReleasePage'),
              onPressed: () {
                unawaited(openInBrowser(r.pageUrl));
                Navigator.of(context).pop();
              },
              child: Text(s.openDownloadPage),
            ),
        ],
      _Stage.downloading => <Widget>[
          TextButton(
            onPressed: (_token?.isCancelled ?? true) ? null : () => setState(() => _token?.cancel()),
            child: Text(s.cancel),
          ),
        ],
      _Stage.ready => <Widget>[
          TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.later)),
          FilledButton(
            key: const Key('installUpdate'),
            onPressed: () {
              final f = _file;
              if (f != null) unawaited(launchInstallerAndExit(f));
            },
            child: Text(s.installAndRestart),
          ),
        ],
      _Stage.failed => <Widget>[
          TextButton(
            onPressed: () {
              unawaited(openInBrowser(r.pageUrl));
              Navigator.of(context).pop();
            },
            child: Text(s.openDownloadPage),
          ),
          FilledButton(onPressed: _download, child: Text(s.tryAgain)),
        ],
    };

    return PopScope(
      canPop: _stage != _Stage.downloading,
      child: AlertDialog(
        title: Text(s.updateAvailable(r.version.toString())),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: body),
        ),
        actions: actions,
      ),
    );
  }
}

String _mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
