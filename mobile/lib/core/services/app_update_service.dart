import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../constants/app_colors.dart';
import '../network/api_client.dart';

class AppVersionInfo {
  final String versionName;
  final int buildNumber;

  const AppVersionInfo({required this.versionName, required this.buildNumber});
}

class RemoteReleaseInfo {
  final String latestVersion;
  final int buildNumber;
  final String apkUrl;
  final String releaseNotes;
  final bool forceUpdate;
  final int fileSizeBytes;

  RemoteReleaseInfo({
    required this.latestVersion,
    required this.buildNumber,
    required this.apkUrl,
    required this.releaseNotes,
    required this.forceUpdate,
    required this.fileSizeBytes,
  });

  factory RemoteReleaseInfo.fromJson(Map<String, dynamic> json) {
    return RemoteReleaseInfo(
      latestVersion: json['latestVersion']?.toString() ?? '1.0.0',
      buildNumber: (json['buildNumber'] as num?)?.toInt() ?? 1,
      apkUrl: json['apkUrl']?.toString() ?? '',
      releaseNotes: json['releaseNotes']?.toString() ?? 'Peningkatan performa dan pembaruan fitur terbaru.',
      forceUpdate: json['forceUpdate'] == true,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Layanan Pembaruan Aplikasi Otomatis (OTA In-App APK Downloader & Installer)
/// Memeriksa versi terbaru dari /api/mobile/version, menampilkan notifikasi update,
/// mengunduh APK langsung di dalam aplikasi dengan progress bar, dan membuka pemasang Android.
class AppUpdateService {
  static final AppUpdateService instance = AppUpdateService._();
  AppUpdateService._();

  static const MethodChannel _channel = MethodChannel('com.bpplembeyan.pertanian_mobile/updater');
  bool _hasCheckedThisSession = false;

  Future<AppVersionInfo> getInstalledVersion() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (res != null) {
        return AppVersionInfo(
          versionName: res['versionName']?.toString() ?? '1.1.0',
          buildNumber: (res['buildNumber'] as num?)?.toInt() ?? 2,
        );
      }
    } catch (e) {
      debugPrint('getAppVersion fallback: $e');
    }
    return const AppVersionInfo(versionName: '1.1.0', buildNumber: 2);
  }

  Future<bool> _installLocalApk(String filePath) async {
    try {
      final res = await _channel.invokeMethod<bool>('installApk', {'path': filePath});
      return res == true;
    } catch (e) {
      debugPrint('installApk native error: $e');
      return false;
    }
  }

  bool _isRemoteNewer(AppVersionInfo current, RemoteReleaseInfo remote) {
    if (remote.buildNumber > current.buildNumber) return true;
    // Bandingkan semantic version (misal 1.2.0 > 1.1.0)
    final curParts = current.versionName.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final remParts = remote.latestVersion.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final maxLen = curParts.length > remParts.length ? curParts.length : remParts.length;
    for (int i = 0; i < maxLen; i++) {
      final c = i < curParts.length ? curParts[i] : 0;
      final r = i < remParts.length ? remParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }
    return false;
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }

  /// Cek pembaruan otomatis saat buka aplikasi (atau manual dari Pengaturan)
  Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
    if (!manual && _hasCheckedThisSession) return;
    _hasCheckedThisSession = true;

    try {
      final current = await getInstalledVersion();
      final res = await ApiClient.instance.get('/mobile/version');

      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final data = Map<String, dynamic>.from(res.data['data'] as Map);
        final remote = RemoteReleaseInfo.fromJson(data);

        if (remote.apkUrl.isNotEmpty && _isRemoteNewer(current, remote)) {
          if (!context.mounted) return;
          await _showUpdateAvailableDialog(context, current, remote);
          return;
        } else if (manual && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Aplikasi sudah versi terbaru (v${current.versionName} • Build ${current.buildNumber}).'),
              backgroundColor: AppColors.primaryDark,
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Check update error: $e');
      if (manual && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal memeriksa pembaruan. Pastikan koneksi internet aktif.'),
            backgroundColor: AppColors.danger,
          ),
        );
      }
    }
  }

  Future<void> _showUpdateAvailableDialog(
    BuildContext context,
    AppVersionInfo current,
    RemoteReleaseInfo remote,
  ) async {
    final sizeLabel = _formatBytes(remote.fileSizeBytes);

    await showDialog<void>(
      context: context,
      barrierDismissible: !remote.forceUpdate,
      builder: (ctx) => PopScope(
        canPop: !remote.forceUpdate,
        child: AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: AppColors.primarySurface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.system_update_rounded, color: AppColors.primaryDark, size: 26),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Pembaruan Tersedia',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: AppColors.textMain),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primarySurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.primaryBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'v${current.versionName}  →  v${remote.latestVersion}',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.primaryDark),
                    ),
                    if (sizeLabel.isNotEmpty) ...[
                      const Text('  •  ', style: TextStyle(color: AppColors.textMuted)),
                      Text(sizeLabel, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Silakan perbarui aplikasi SGP Lembeyan agar fitur terbaru dan sinkronisasi data berjalan optimal:',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMain, height: 1.4),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 130),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    remote.releaseNotes,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted, height: 1.4),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            if (!remote.forceUpdate)
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Nanti Saja', style: TextStyle(color: AppColors.textMuted)),
              ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryDark,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                _startDownloadAndInstall(context, remote);
              },
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Update Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _startDownloadAndInstall(BuildContext context, RemoteReleaseInfo remote) async {
    final cancelToken = CancelToken();
    double progress = 0.0;
    int receivedBytes = 0;
    int totalBytes = remote.fileSizeBytes;
    bool isCompleted = false;
    String? errorMsg;
    String? savedApkPath;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) {
        bool started = false;

        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            if (!started) {
              started = true;
              Future.microtask(() async {
                try {
                  final dir = await getTemporaryDirectory();
                  final filePath = '${dir.path}/sgp_lembeyan_v${remote.latestVersion}.apk';
                  final oldFile = File(filePath);
                  if (await oldFile.exists()) {
                    await oldFile.delete();
                  }

                  final downloadDio = Dio(
                    BaseOptions(
                      followRedirects: true,
                      maxRedirects: 8,
                      connectTimeout: const Duration(seconds: 20),
                      receiveTimeout: const Duration(minutes: 5),
                    ),
                  );

                  await downloadDio.download(
                    remote.apkUrl,
                    filePath,
                    cancelToken: cancelToken,
                    onReceiveProgress: (received, total) {
                      final effTotal = total > 0 ? total : remote.fileSizeBytes;
                      if (dialogCtx.mounted) {
                        setDialogState(() {
                          receivedBytes = received;
                          totalBytes = effTotal;
                          progress = effTotal > 0 ? (received / effTotal).clamp(0.0, 1.0) : 0.0;
                        });
                      }
                    },
                  );

                  savedApkPath = filePath;
                  if (dialogCtx.mounted) {
                    setDialogState(() {
                      progress = 1.0;
                      isCompleted = true;
                    });
                  }

                  // Langsung luncurkan Pemasang APK resmi Android
                  await _installLocalApk(filePath);
                } on DioException catch (e) {
                  if (CancelToken.isCancel(e)) {
                    if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                    return;
                  }
                  if (dialogCtx.mounted) {
                    setDialogState(() {
                      errorMsg = 'Unduhan terhenti. Periksa kestabilan koneksi internet Anda.';
                    });
                  }
                } catch (e) {
                  if (dialogCtx.mounted) {
                    setDialogState(() {
                      errorMsg = 'Gagal mengunduh pembaruan: $e';
                    });
                  }
                }
              });
            }

            final pct = (progress * 100).round();
            final recStr = _formatBytes(receivedBytes);
            final totStr = _formatBytes(totalBytes);

            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              title: Row(
                children: [
                  Icon(
                    errorMsg != null
                        ? Icons.error_outline
                        : (isCompleted ? Icons.check_circle : Icons.downloading_rounded),
                    color: errorMsg != null
                        ? AppColors.danger
                        : (isCompleted ? AppColors.success : AppColors.primaryDark),
                    size: 26,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      errorMsg != null
                          ? 'Gagal Mengunduh'
                          : (isCompleted ? 'Siap Memasang' : 'Mengunduh Pembaruan'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (errorMsg != null) ...[
                    Text(errorMsg!, style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted)),
                  ] else ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'SGP Lembeyan v${remote.latestVersion}',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMain),
                        ),
                        Text(
                          '$pct%',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progress > 0 ? progress : null,
                        minHeight: 10,
                        backgroundColor: AppColors.primarySurface,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppColors.primaryDark),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isCompleted
                          ? 'Unduhan selesai! Ikuti layar pemasangan Android untuk menyelesaikan update.'
                          : (totStr.isNotEmpty
                              ? 'Terunduh $recStr dari $totStr...'
                              : 'Menghubungkan ke server rilis...'),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                    ),
                  ],
                ],
              ),
              actions: [
                if (errorMsg != null) ...[
                  TextButton(
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: const Text('Tutup'),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
                    onPressed: () async {
                      final uri = Uri.parse(remote.apkUrl);
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    icon: const Icon(Icons.open_in_browser, size: 16),
                    label: const Text('Unduh via Browser'),
                  ),
                ] else if (isCompleted) ...[
                  TextButton(
                    onPressed: () => Navigator.pop(dialogCtx),
                    child: const Text('Tutup'),
                  ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
                    onPressed: () {
                      if (savedApkPath != null) {
                        _installLocalApk(savedApkPath!);
                      }
                    },
                    icon: const Icon(Icons.install_mobile, size: 18),
                    label: const Text('Pasang Sekarang'),
                  ),
                ] else ...[
                  TextButton(
                    onPressed: () {
                      cancelToken.cancel('Dibatalkan pengguna');
                    },
                    child: const Text('Batalkan', style: TextStyle(color: AppColors.danger)),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}
