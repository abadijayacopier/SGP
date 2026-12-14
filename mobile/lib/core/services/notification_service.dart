import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/api_client.dart';
import 'app_preferences_service.dart';
import 'auth_session_service.dart';

/// Layanan Notifikasi Real-Time Android (Peringatan Dini Wabah OPT, Jadwal Tanam H-1, & Verifikasi BPP)
/// Menggunakan Native Android NotificationChannel (tanpa perlu setup Firebase/FCM dulu, dan siap upgrade ke FCM).
class NotificationService {
  static final NotificationService instance = NotificationService._();
  NotificationService._();

  static const MethodChannel _channel = MethodChannel('com.bpplembeyan.pertanian_mobile/notifications');
  static const String _keySeenAlertIds = 'sgp_seen_alert_ids_v1';

  Timer? _pollingTimer;
  bool _isChecking = false;

  /// Notifier reaktif agar badge lonceng di Beranda & daftar alert ikut ter-update otomatis
  final ValueNotifier<int> unreadCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<List<Map<String, dynamic>>> urgentAlertsNotifier =
      ValueNotifier<List<Map<String, dynamic>>>([]);

  Future<bool> hasPermission() async {
    try {
      final res = await _channel.invokeMethod<bool>('hasPermission');
      return res ?? true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> requestPermission() async {
    try {
      final res = await _channel.invokeMethod<bool>('requestPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> showLocalNotification({
    required int id,
    required String title,
    required String body,
    bool urgent = false,
  }) async {
    if (!AppPreferencesService.instance.notificationsEnabled) return false;
    try {
      final res = await _channel.invokeMethod<bool>('showNotification', {
        'id': id,
        'title': title,
        'body': body,
        'urgent': urgent,
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Mulai polling berkala setiap 60 detik saat aplikasi aktif
  void startPolling() {
    _pollingTimer?.cancel();
    checkNow(triggerSystemNotif: true);
    _pollingTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      checkNow(triggerSystemNotif: true);
    });
  }

  void stopPolling() {
    _pollingTimer?.cancel();
    _pollingTimer = null;
  }

  String _roleToApiCode(UserRole? role) {
    switch (role) {
      case UserRole.admin:
        return 'ADMIN_DINAS';
      case UserRole.ppl:
        return 'PPL';
      case UserRole.poktan:
        return 'POKTAN';
      case UserRole.gapoktan:
        return 'GAPOKTAN';
      case UserRole.kios:
        return 'KIOS';
      case UserRole.petani:
        return 'PETANI';
      default:
        return '';
    }
  }

  /// Tarik notifikasi terbaru dari /api/notifikasi dan tampilkan banner sistem Android untuk alert baru
  Future<void> checkNow({bool triggerSystemNotif = true}) async {
    if (_isChecking) return;
    _isChecking = true;

    try {
      final user = AuthSessionService.instance.currentUser;
      final q = <String, dynamic>{};
      final roleCode = _roleToApiCode(user?.role);
      if (roleCode.isNotEmpty) q['role'] = roleCode;
      if ((user?.desa ?? '').isNotEmpty) q['desa'] = user!.desa;
      if (user?.role == UserRole.petani && user!.id.isNotEmpty) {
        q['petaniId'] = user.id;
      }

      final res = await ApiClient.instance.get('/notifikasi', queryParameters: q);
      if (res.statusCode != 200 || res.data is! Map || res.data['success'] != true) {
        return;
      }

      final data = res.data as Map<String, dynamic>;
      final counts = (data['counts'] as Map<String, dynamic>?) ?? {};
      final rawAlerts = ((data['alerts'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final totalUnread = (counts['totalUnread'] as num?)?.toInt() ?? rawAlerts.length;
      unreadCountNotifier.value = totalUnread;

      final urgentList = rawAlerts.where((a) {
        final sev = a['severity']?.toString() ?? '';
        return a['urgent'] == true || sev == 'danger' || a['category'] == 'OPT';
      }).toList();
      urgentAlertsNotifier.value = urgentList;

      if (!triggerSystemNotif || !AppPreferencesService.instance.notificationsEnabled) {
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final seen = (prefs.getStringList(_keySeenAlertIds) ?? <String>[]).toSet();
      final newlySeen = <String>[];
      int shownCount = 0;

      for (final alert in rawAlerts) {
        final id = alert['id']?.toString() ?? '';
        if (id.isEmpty || seen.contains(id)) continue;

        final sev = alert['severity']?.toString() ?? 'info';
        final cat = alert['category']?.toString() ?? '';
        final isUrgent = alert['urgent'] == true || sev == 'danger' || cat == 'OPT';

        // Kirim notifikasi sistem untuk peringatan penting (OPT, Jadwal H-1, Verifikasi/Stok)
        if (sev != 'success' && shownCount < 3) {
          final notifId = id.hashCode.abs() % 900000 + 1000;
          await showLocalNotification(
            id: notifId,
            title: alert['title']?.toString() ?? 'Pemberitahuan BPP Lembeyan',
            body: alert['message']?.toString() ?? '',
            urgent: isUrgent,
          );
          shownCount++;
        }
        newlySeen.add(id);
      }

      if (newlySeen.isNotEmpty) {
        final merged = [...seen, ...newlySeen];
        // Simpan maksimal 80 ID terakhir agar hemat penyimpanan
        final trimmed = merged.length > 80 ? merged.sublist(merged.length - 80) : merged;
        await prefs.setStringList(_keySeenAlertIds, trimmed);
      }
    } catch (_) {
      // Abaikan diam-diam saat offline di sawah
    } finally {
      _isChecking = false;
    }
  }

  Future<bool> sendTestNotification() async {
    final granted = await requestPermission();
    if (!granted) return false;
    return await showLocalNotification(
      id: 99901,
      title: 'Tes Notifikasi Peringatan Dini BPP Lembeyan',
      body: 'Notifikasi status bar & peringatan wabah OPT aktif di perangkat Anda.',
      urgent: true,
    );
  }

  /// Reset riwayat seen agar notifikasi aktif bisa dikirim ulang saat pengujian
  Future<void> clearSeenAlerts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keySeenAlertIds);
  }
}
