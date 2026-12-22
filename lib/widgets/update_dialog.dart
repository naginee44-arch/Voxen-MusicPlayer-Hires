import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../theme/app_theme.dart';

enum _UpdatePhase {
  checking,
  upToDate,
  downloading,
  needPermission,
  installing,
  error,
}

class UpdateCheckDialog extends StatefulWidget {
  const UpdateCheckDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const UpdateCheckDialog(),
    );
  }

  @override
  State<UpdateCheckDialog> createState() => _UpdateCheckDialogState();
}

class _UpdateCheckDialogState extends State<UpdateCheckDialog> {
  final AppUpdateService _service = AppUpdateService();

  _UpdatePhase _phase = _UpdatePhase.checking;
  UpdateCheckResult? _checkResult;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedApkPath;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _runCheck();
  }

  Future<void> _runCheck() async {
    setState(() {
      _phase = _UpdatePhase.checking;
      _errorText = null;
    });

    final result = await _service.checkForUpdate();
    if (!mounted) return;
    _checkResult = result;

    if (result.hasError) {
      setState(() {
        _phase = _UpdatePhase.error;
        _errorText = result.errorMessage;
      });
      return;
    }

    if (result.isNewer) {
      // Newer APK detected on GitHub Releases -> auto-download & install immediately!
      await _startDownloadAndInstall(
        downloadUrl: result.downloadUrl,
        fallbackTotal: result.remoteSizeBytes,
      );
    } else {
      setState(() {
        _phase = _UpdatePhase.upToDate;
      });
    }
  }

  Future<void> _startDownloadAndInstall({
    String? downloadUrl,
    int fallbackTotal = 0,
  }) async {
    setState(() {
      _phase = _UpdatePhase.downloading;
      _receivedBytes = 0;
      _totalBytes = fallbackTotal;
      _errorText = null;
    });

    try {
      final apkPath = await _service.downloadApk(
        downloadUrl: downloadUrl,
        fallbackTotalBytes: fallbackTotal,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );
      if (!mounted) return;
      _downloadedApkPath = apkPath;
      await _triggerInstall(apkPath);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorText = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _triggerInstall(String apkPath) async {
    final res = await _service.installApk(apkPath);
    if (!mounted) return;
    if (res == 'NEED_PERMISSION') {
      setState(() {
        _phase = _UpdatePhase.needPermission;
      });
    } else if (res == 'INSTALLING') {
      setState(() {
        _phase = _UpdatePhase.installing;
      });
    } else {
      setState(() {
        _phase = _UpdatePhase.error;
        _errorText = 'เปิดหน้าติดตั้งไม่สำเร็จ ($res)';
      });
    }
  }

  String _formatMb(int bytes) {
    if (bytes <= 0) return '0.0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _formatDate(DateTime? dt) {
    if (dt == null) return '-';
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year;
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final progress = _totalBytes > 0
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;
    final pct = progress != null ? (progress * 100).round() : null;

    return AlertDialog(
      backgroundColor: AppTheme.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Icon(
            _phase == _UpdatePhase.upToDate
                ? Icons.check_circle_rounded
                : _phase == _UpdatePhase.error
                    ? Icons.error_outline_rounded
                    : Icons.system_update_rounded,
            color: _phase == _UpdatePhase.error
                ? Colors.redAccent
                : AppTheme.accentCyan,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'อัปเดต Voxen',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_phase == _UpdatePhase.checking) ...[
            const Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: AppTheme.accentCyan,
                  ),
                ),
                SizedBox(width: 14),
                Expanded(
                  child: Text(
                    'กำลังตรวจสอบไฟล์ล่าสุดจาก GitHub Releases...',
                    style: TextStyle(fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ] else if (_phase == _UpdatePhase.downloading) ...[
            const Text(
              'พบเวอร์ชันใหม่! กำลังดาวน์โหลดอัปเดตอัตโนมัติ...',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.accentCyan,
              ),
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                valueColor:
                    const AlwaysStoppedAnimation<Color>(AppTheme.accentCyan),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _totalBytes > 0
                      ? '${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)}'
                      : _formatMb(_receivedBytes),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
                if (pct != null)
                  Text(
                    '$pct%',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.accentCyan,
                    ),
                  ),
              ],
            ),
          ] else if (_phase == _UpdatePhase.needPermission) ...[
            const Text(
              'ดาวน์โหลดเสร็จแล้ว! กรุณาเปิดสิทธิ์ "อนุญาตติดตั้งแอปที่ไม่รู้จัก" ให้ Voxen แล้วกดปุ่มติดตั้งด้านล่างอีกครั้งครับ',
              style: TextStyle(fontSize: 13.5),
            ),
          ] else if (_phase == _UpdatePhase.installing) ...[
            const Text(
              'ดาวน์โหลดเสร็จแล้ว กำลังเปิดหน้าติดตั้งอัปเดตครับ',
              style: TextStyle(fontSize: 13.5, color: AppTheme.accentCyan),
            ),
          ] else if (_phase == _UpdatePhase.upToDate) ...[
            const Text(
              'แอปของคุณเป็นเวอร์ชันล่าสุดแล้ว',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            if (_checkResult != null)
              Text(
                'บน GitHub${_checkResult!.remoteVersionTag != null ? ' (${_checkResult!.remoteVersionTag})' : ''}: ${_formatDate(_checkResult!.remoteLastModified)} (${_formatMb(_checkResult!.remoteSizeBytes)})\n'
                'ในเครื่อง (v${_checkResult!.installedVersion}): ${_formatDate(_checkResult!.installedUpdateTime)} (${_formatMb(_checkResult!.installedSizeBytes)})',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                  height: 1.45,
                ),
              ),
          ] else if (_phase == _UpdatePhase.error) ...[
            Text(
              _errorText ?? 'เกิดข้อผิดพลาดระหว่างตรวจสอบอัปเดต',
              style: const TextStyle(fontSize: 13.5, color: Colors.redAccent),
            ),
          ],
        ],
      ),
      actions: [
        if (_phase == _UpdatePhase.upToDate) ...[
          TextButton(
            onPressed: () => _startDownloadAndInstall(
              downloadUrl: _checkResult?.downloadUrl,
              fallbackTotal: _checkResult?.remoteSizeBytes ?? 0,
            ),
            child: const Text(
              'ดาวน์โหลดซ้ำ',
              style: TextStyle(color: AppTheme.textSecondary),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ตกลง'),
          ),
        ] else if (_phase == _UpdatePhase.needPermission) ...[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ปิด'),
          ),
          FilledButton(
            onPressed: _downloadedApkPath == null
                ? null
                : () => _triggerInstall(_downloadedApkPath!),
            child: const Text('ติดตั้งเลย'),
          ),
        ] else if (_phase == _UpdatePhase.installing) ...[
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ปิด'),
          ),
        ] else if (_phase == _UpdatePhase.error) ...[
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('ปิด'),
          ),
          FilledButton(
            onPressed: _runCheck,
            child: const Text('ลองใหม่'),
          ),
        ],
      ],
    );
  }
}

