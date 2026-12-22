import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as raw_http;
import 'package:path_provider/path_provider.dart';

import 'api_service.dart';
import 'app_http.dart' as app_http;

class InstalledAppVersion {
  final String versionName;
  final int versionCode;

  const InstalledAppVersion({
    required this.versionName,
    required this.versionCode,
  });

  String get displayLabel => 'v$versionCode ($versionName)';
}

class AppUpdateStatus {
  final bool allowed;
  final bool hasUpdate;
  final bool forceUpdate;
  final bool updateRequired;
  final bool hasApk;
  final String? appKey;
  final String? appName;
  final String? latestVersion;
  final String? minVersion;
  final String? downloadUrl;
  final String? releaseNotes;
  final String message;

  const AppUpdateStatus({
    required this.allowed,
    required this.hasUpdate,
    required this.forceUpdate,
    required this.updateRequired,
    required this.hasApk,
    this.appKey,
    this.appName,
    this.latestVersion,
    this.minVersion,
    this.downloadUrl,
    this.releaseNotes,
    required this.message,
  });

  factory AppUpdateStatus.fromJson(Map<String, dynamic> json) {
    return AppUpdateStatus(
      allowed: json['allowed'] != false,
      hasUpdate: json['hasUpdate'] == true,
      forceUpdate: json['forceUpdate'] == true,
      updateRequired: json['updateRequired'] == true,
      hasApk: json['hasApk'] == true,
      appKey: json['appKey']?.toString(),
      appName: json['appName']?.toString(),
      latestVersion: json['latestVersion']?.toString(),
      minVersion: json['minVersion']?.toString(),
      downloadUrl: json['downloadUrl']?.toString(),
      releaseNotes: json['releaseNotes']?.toString(),
      message: json['message']?.toString() ?? 'Checked for updates.',
    );
  }
}

class AppUpdateService {
  AppUpdateService._();

  static final AppUpdateService instance = AppUpdateService._();

  static const String appKey = 'tracker';
  static const MethodChannel _channel = MethodChannel('com.example.tracker/app_update');

  InstalledAppVersion? _cachedVersion;
  bool _isDialogOpen = false;
  String? _dismissedVersionTag;

  Future<InstalledAppVersion> getInstalledVersion() async {
    if (_cachedVersion != null) return _cachedVersion!;

    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('getVersionInfo');
      if (result != null) {
        final versionName = (result['versionName']?.toString() ?? '1.0.0').trim();
        final rawCode = result['versionCode'];
        final versionCode = rawCode is int
            ? rawCode
            : int.tryParse(rawCode?.toString() ?? '1') ?? 1;
        _cachedVersion = InstalledAppVersion(
          versionName: versionName.isNotEmpty ? versionName : '1.0.0',
          versionCode: versionCode,
        );
        return _cachedVersion!;
      }
    } catch (e) {
      debugPrint('AppUpdateService: getVersionInfo failed: $e');
    }

    _cachedVersion = const InstalledAppVersion(versionName: '1.0.0', versionCode: 1);
    return _cachedVersion!;
  }

  Future<AppUpdateStatus> checkForUpdate() async {
    final installed = await getInstalledVersion();
    final uri = Uri.parse('${ApiService.baseUrl}/check-app-version?appKey=$appKey');

    final response = await app_http.get(
      uri,
      headers: {
        'Accept': 'application/json',
        'x-bf-app-key': appKey,
        'x-app-version': installed.versionName,
        'x-app-build': installed.versionCode.toString(),
      },
    ).timeout(const Duration(seconds: 12));

    if (response.statusCode == 200 || response.statusCode == 426) {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return AppUpdateStatus.fromJson(decoded);
      }
      if (decoded is Map) {
        return AppUpdateStatus.fromJson(Map<String, dynamic>.from(decoded));
      }
    }

    throw Exception('Update check failed (HTTP ${response.statusCode})');
  }

  Future<String> downloadApk({
    required String downloadUrl,
    required void Function(double? progress, int receivedBytes, int? totalBytes) onProgress,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final targetFile = File('${tempDir.path}/tracker_update.apk');
    if (await targetFile.exists()) {
      await targetFile.delete();
    }

    final client = raw_http.Client();
    IOSink? sink;
    try {
      final request = raw_http.Request('GET', Uri.parse(downloadUrl));
      final streamed = await client.send(request).timeout(const Duration(seconds: 30));

      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw Exception('Download failed (HTTP ${streamed.statusCode})');
      }

      final totalBytes = streamed.contentLength;
      int receivedBytes = 0;
      sink = targetFile.openWrite();

      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final progress =
            (totalBytes != null && totalBytes > 0) ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;
        onProgress(progress, receivedBytes, totalBytes);
      }

      await sink.flush();
      await sink.close();
      sink = null;

      return targetFile.path;
    } catch (e) {
      await sink?.close();
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<String> installApk(String filePath) async {
    final result = await _channel.invokeMethod<String>(
      'installApk',
      {'filePath': filePath},
    );
    return result ?? 'launched';
  }

  Future<void> checkOnStartup(BuildContext context) async {
    if (_isDialogOpen) return;
    try {
      final status = await checkForUpdate();
      if (!context.mounted) return;
      final isForced = status.forceUpdate || status.updateRequired || !status.allowed;
      final hasDownload = (status.downloadUrl ?? '').isNotEmpty;
      if (!hasDownload) return;

      if (isForced) {
        await showUpdateDialog(context, initialStatus: status, isForced: true);
        return;
      }

      if (status.hasUpdate) {
        final versionTag = status.latestVersion ?? 'latest';
        if (_dismissedVersionTag == versionTag) return;
        await showUpdateDialog(context, initialStatus: status, isForced: false);
      }
    } catch (e) {
      debugPrint('AppUpdateService: startup check skipped: $e');
    }
  }

  Future<void> showUpdateDialog(
    BuildContext context, {
    AppUpdateStatus? initialStatus,
    bool? isForced,
  }) async {
    if (_isDialogOpen || !context.mounted) return;
    _isDialogOpen = true;

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: !(isForced ?? false),
        builder: (ctx) => _AppUpdateDialog(
          initialStatus: initialStatus,
          forcedOverride: isForced,
          onDismissedVersion: (versionTag) {
            _dismissedVersionTag = versionTag;
          },
        ),
      );
    } finally {
      _isDialogOpen = false;
    }
  }
}

class _AppUpdateDialog extends StatefulWidget {
  final AppUpdateStatus? initialStatus;
  final bool? forcedOverride;
  final void Function(String versionTag) onDismissedVersion;

  const _AppUpdateDialog({
    this.initialStatus,
    this.forcedOverride,
    required this.onDismissedVersion,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  InstalledAppVersion? _installed;
  AppUpdateStatus? _status;
  bool _checking = false;
  bool _downloading = false;
  double? _progress;
  int _receivedBytes = 0;
  int? _totalBytes;
  String? _downloadedApkPath;
  bool _needsInstallPermission = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _init();
  }

  Future<void> _init() async {
    final installed = await AppUpdateService.instance.getInstalledVersion();
    if (mounted) {
      setState(() {
        _installed = installed;
      });
    }
    if (_status == null) {
      await _runCheck();
    }
  }

  Future<void> _runCheck() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _errorText = null;
    });
    try {
      final status = await AppUpdateService.instance.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _status = status;
        _checking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _errorText = 'Unable to check for updates. Please verify your internet connection.';
      });
    }
  }

  Future<void> _startDownloadAndInstall() async {
    final downloadUrl = _status?.downloadUrl?.trim() ?? '';
    if (downloadUrl.isEmpty) {
      setState(() {
        _errorText = 'No APK download link is configured on the server yet.';
      });
      return;
    }

    setState(() {
      _downloading = true;
      _progress = 0;
      _receivedBytes = 0;
      _totalBytes = null;
      _errorText = null;
      _needsInstallPermission = false;
    });

    try {
      final path = await AppUpdateService.instance.downloadApk(
        downloadUrl: downloadUrl,
        onProgress: (progress, received, total) {
          if (!mounted) return;
          setState(() {
            _progress = progress;
            _receivedBytes = received;
            _totalBytes = total;
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedApkPath = path;
      });

      await _triggerInstall(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _errorText = 'Download failed: $e';
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    try {
      final res = await AppUpdateService.instance.installApk(path);
      if (!mounted) return;
      if (res == 'needs_permission') {
        setState(() {
          _needsInstallPermission = true;
          _errorText =
              'Please allow "Install unknown apps" for Tracker in Android Settings, then tap Install Downloaded APK.';
        });
      } else {
        setState(() {
          _needsInstallPermission = false;
          _errorText = null;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorText = 'Could not launch APK installer: $e';
      });
    }
  }

  String _formatBytes(int bytes) {
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final isForced = widget.forcedOverride ??
        (_status != null &&
            (_status!.forceUpdate || _status!.updateRequired || !_status!.allowed));
    final hasUpdate = _status?.hasUpdate == true || isForced;
    final hasApk = _status?.hasApk == true && (_status?.downloadUrl ?? '').isNotEmpty;

    return PopScope(
      canPop: !isForced && !_downloading,
      child: Dialog(
        backgroundColor: const Color(0xFF1F0936),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: hasUpdate
                ? const Color(0xFFEC4899).withValues(alpha: 0.5)
                : const Color(0xFF22C55E).withValues(alpha: 0.4),
            width: 1.2,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (hasUpdate ? const Color(0xFFEC4899) : const Color(0xFF22C55E))
                          .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      _checking
                          ? Icons.sync_rounded
                          : hasUpdate
                              ? Icons.system_update_rounded
                              : Icons.verified_rounded,
                      color: hasUpdate ? const Color(0xFFF472B6) : const Color(0xFF4ADE80),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _checking
                              ? 'Checking for Updates...'
                              : isForced
                                  ? 'Update Required'
                                  : hasUpdate
                                      ? 'App Update Available'
                                      : 'Tracker App',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _installed != null
                              ? 'Installed: ${_installed!.displayLabel}'
                              : 'Checking installed version...',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.65),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_checking) ...[
                const Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: CircularProgressIndicator(color: Color(0xFFF472B6)),
                  ),
                ),
              ] else ...[
                if (_status != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Server Version',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.65),
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              (_status!.latestVersion?.isNotEmpty ?? false)
                                  ? _status!.latestVersion!
                                  : 'Not uploaded',
                              style: TextStyle(
                                color: hasUpdate
                                    ? const Color(0xFFFBBF24)
                                    : const Color(0xFF4ADE80),
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _status!.message,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                        if ((_status!.releaseNotes ?? '').trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            _status!.releaseNotes!.trim(),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 12,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (_downloading) ...[
                  const SizedBox(height: 14),
                  LinearProgressIndicator(
                    value: _progress,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFEC4899)),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _totalBytes != null && _totalBytes! > 0
                        ? 'Downloading APK... ${((_progress ?? 0) * 100).round()}% (${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes!)})'
                        : 'Downloading APK... ${_formatBytes(_receivedBytes)}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
                if (_errorText != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      _errorText!,
                      style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 18),
              if (!_checking && !_downloading) ...[
                if (_downloadedApkPath != null && _needsInstallPermission)
                  ElevatedButton.icon(
                    onPressed: () => _triggerInstall(_downloadedApkPath!),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF22C55E),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.install_mobile_rounded, size: 18),
                    label: const Text(
                      'Install Downloaded APK',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  )
                else if (hasUpdate && hasApk)
                  ElevatedButton.icon(
                    onPressed: _startDownloadAndInstall,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEC4899),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(
                      'Update Now${(_status?.latestVersion ?? '').isNotEmpty ? ' (${_status!.latestVersion})' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _runCheck,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Check Again'),
                  ),
                if (!isForced) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () {
                      final tag = _status?.latestVersion;
                      if (tag != null && tag.isNotEmpty) {
                        widget.onDismissedVersion(tag);
                      }
                      Navigator.of(context).pop();
                    },
                    child: Text(
                      hasUpdate ? 'Later' : 'Close',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.72)),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
