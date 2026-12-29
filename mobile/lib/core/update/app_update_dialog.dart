import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/update/app_update_service.dart';

Future<void> showAppUpdateDialog({
  required BuildContext context,
  required AppUpdateService updateService,
  required InstalledAppVersion installed,
  required AppUpdateRelease release,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: !release.forceUpdate,
    builder: (_) => AppUpdateDialog(
      updateService: updateService,
      installed: installed,
      release: release,
    ),
  );
}

class AppUpdateDialog extends StatefulWidget {
  final AppUpdateService updateService;
  final InstalledAppVersion installed;
  final AppUpdateRelease release;

  const AppUpdateDialog({
    super.key,
    required this.updateService,
    required this.installed,
    required this.release,
  });

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

enum _UpdatePhase {
  idle,
  downloading,
  verifying,
  awaitingPermission,
  error,
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  _UpdatePhase _phase = _UpdatePhase.idle;
  double? _downloadProgress;
  String? _verifiedApkPath;
  String? _statusMessage;
  CancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel('dialog_disposed');
    super.dispose();
  }

  Future<void> _startUpdate() async {
    if (_phase == _UpdatePhase.downloading ||
        _phase == _UpdatePhase.verifying) {
      return;
    }

    if (_verifiedApkPath != null) {
      await _launchInstaller(_verifiedApkPath!);
      return;
    }

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;

    setState(() {
      _phase = _UpdatePhase.downloading;
      _downloadProgress = 0;
      _statusMessage = 'Downloading update package...';
    });

    try {
      final apkPath = await widget.updateService.downloadAndVerifyApk(
        widget.release,
        cancelToken: cancelToken,
        onProgress: (progress) {
          if (!mounted) return;
          setState(() {
            _downloadProgress = progress;
            if (progress != null && progress >= 1.0) {
              _phase = _UpdatePhase.verifying;
              _statusMessage = 'Verifying package signature (SHA-256)...';
            }
          });
        },
      );
      if (!mounted) return;
      _verifiedApkPath = apkPath;
      await _launchInstaller(apkPath);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _launchInstaller(String apkPath) async {
    try {
      final outcome = await widget.updateService.installVerifiedApk(apkPath);
      if (!mounted) return;
      if (outcome == ApkInstallOutcome.permissionRequired) {
        setState(() {
          _phase = _UpdatePhase.awaitingPermission;
          _statusMessage =
              'Enable "Allow from this source" in Android Settings, then return here and tap Install Update.';
        });
      } else {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _statusMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _handleDismiss() {
    _cancelToken?.cancel('user_dismissed');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accentColor(context);
    final muted = AppTheme.mutedTextColor(context);
    final isBusy = _phase == _UpdatePhase.downloading ||
        _phase == _UpdatePhase.verifying;
    final canDismiss = !widget.release.forceUpdate && !isBusy;
    final percentText = _downloadProgress != null
        ? '${(_downloadProgress! * 100).round()}%'
        : '';

    return PopScope(
      canPop: canDismiss,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(Icons.system_update, color: accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.release.forceUpdate
                    ? 'Update Required'
                    : 'Update Available',
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${widget.installed.displayLabel}  →  ${widget.release.displayLabel}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: accent,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.release.releaseNotes,
                style: const TextStyle(fontSize: 14),
              ),
              const SizedBox(height: 12),
              Text(
                'Your login session and unsynced offline entries stay safe during an in-place update.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
              if (isBusy) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(value: _downloadProgress),
                const SizedBox(height: 8),
                Text(
                  percentText.isNotEmpty && _phase == _UpdatePhase.downloading
                      ? 'Downloading update… $percentText'
                      : (_statusMessage ?? 'Preparing update…'),
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
              if (_phase == _UpdatePhase.awaitingPermission &&
                  _statusMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: const TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
              if (_phase == _UpdatePhase.error && _statusMessage != null) ...[
                const SizedBox(height: 14),
                Text(
                  _statusMessage!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.errorColor,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (!widget.release.forceUpdate)
            TextButton(
              onPressed: _handleDismiss,
              child: Text(isBusy ? 'Cancel' : 'Later'),
            ),
          ElevatedButton.icon(
            onPressed: isBusy ? null : _startUpdate,
            icon: Icon(
              _verifiedApkPath != null ? Icons.install_mobile : Icons.download,
            ),
            label: Text(
              _verifiedApkPath != null
                  ? 'Install Update'
                  : (_phase == _UpdatePhase.error
                      ? 'Retry Download'
                      : 'Update Now'),
            ),
          ),
        ],
      ),
    );
  }
}
