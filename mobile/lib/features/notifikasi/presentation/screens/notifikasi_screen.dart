import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../opt/presentation/screens/laporan_opt_screen.dart';
import '../../../jadwal_tanam/presentation/screens/jadwal_tanam_screen.dart';
import '../../../pengajuan/presentation/screens/pengajuan_erdkk_screen.dart';

/// Pusat Notifikasi Peringatan Dini OPT, Pengingat Jadwal & Log Audit Aktivitas BPP Lembeyan
/// 100% Real-Time dari Neon PostgreSQL (/api/notifikasi)
class NotifikasiScreen extends StatefulWidget {
  const NotifikasiScreen({super.key});

  @override
  State<NotifikasiScreen> createState() => _NotifikasiScreenState();
}

class _NotifikasiScreenState extends State<NotifikasiScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _alerts = [];
  List<Map<String, dynamic>> _auditLogs = [];
  Map<String, dynamic> _counts = {};

  @override
  void initState() {
    super.initState();
    _fetchNotifikasi();
  }

  String _roleCode(UserRole? r) {
    switch (r) {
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

  Future<void> _fetchNotifikasi() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final user = AuthSessionService.instance.currentUser;
      final q = <String, dynamic>{};
      final role = _roleCode(user?.role);
      if (role.isNotEmpty) q['role'] = role;
      if ((user?.desa ?? '').isNotEmpty) q['desa'] = user!.desa;
      if (user?.role == UserRole.petani && user!.id.isNotEmpty) q['petaniId'] = user.id;

      final res = await ApiClient.instance.get('/notifikasi', queryParameters: q);
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final data = res.data as Map<String, dynamic>;
        final rawAlerts = (data['alerts'] as List?) ?? [];
        final rawLogs = (data['auditLogs'] as List?) ?? [];
        final counts = (data['counts'] as Map<String, dynamic>?) ?? {};

        NotificationService.instance.unreadCountNotifier.value =
            (counts['totalUnread'] as num?)?.toInt() ?? 0;

        if (mounted) {
          setState(() {
            _alerts = rawAlerts.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            _auditLogs = rawLogs.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            _counts = counts;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Gagal memuat notifikasi dari server Neon PostgreSQL.';
        });
      }
      return;
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Color _severityColor(String sev) {
    switch (sev) {
      case 'danger':
        return AppColors.danger;
      case 'warning':
        return AppColors.accentAmber;
      case 'info':
        return AppColors.accentBlue;
      default:
        return AppColors.primary;
    }
  }

  IconData _severityIcon(String sev, String cat) {
    if (cat == 'OPT') return Icons.bug_report_rounded;
    if (cat == 'JADWAL') return Icons.event_available_rounded;
    switch (sev) {
      case 'danger':
        return Icons.crisis_alert_rounded;
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'info':
        return Icons.info_outline;
      default:
        return Icons.check_circle_outline;
    }
  }

  void _openAlertTarget(Map<String, dynamic> a) {
    final cat = a['category']?.toString() ?? '';
    final href = a['href']?.toString() ?? '';
    if (cat == 'OPT' || href == '/opt') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const LaporanOptScreen()))
          .then((_) => _fetchNotifikasi());
    } else if (cat == 'JADWAL') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const JadwalTanamScreen()))
          .then((_) => _fetchNotifikasi());
    } else if (href == '/pengajuan') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const PengajuanErdkkScreen()))
          .then((_) => _fetchNotifikasi());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Notifikasi & Peringatan Dini', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchNotifikasi),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _errorMessage != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
                        const SizedBox(height: 12),
                        Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
                        const SizedBox(height: 14),
                        ElevatedButton(
                          onPressed: _fetchNotifikasi,
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                          child: const Text('Muat Ulang'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _fetchNotifikasi,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Ringkasan Antrean & Peringatan
                      Row(
                        children: [
                          _buildCounterBox('Peringatan OPT', '${_counts['optAlertsCount'] ?? 0}', AppColors.danger),
                          const SizedBox(width: 8),
                          _buildCounterBox('Jadwal H-1', '${_counts['jadwalReminderCount'] ?? 0}', AppColors.accentBlue),
                          const SizedBox(width: 8),
                          _buildCounterBox('Verifikasi PPL', '${_counts['menungguPplCount'] ?? 0}', AppColors.accentAmber),
                        ],
                      ),

                      const SizedBox(height: 18),
                      const Text('Pemberitahuan & Peringatan Dini (Live)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      const SizedBox(height: 10),

                      if (_alerts.isEmpty)
                        const Text('Tidak ada notifikasi aktif.', style: TextStyle(color: AppColors.textMuted, fontSize: 12))
                      else
                        ..._alerts.map((a) {
                          final sev = a['severity']?.toString() ?? 'success';
                          final cat = a['category']?.toString() ?? '';
                          final col = _severityColor(sev);
                          final isDanger = sev == 'danger';
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            decoration: BoxDecoration(
                              color: isDanger ? const Color(0xFFFFF1F2) : Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: col.withAlpha(isDanger ? 140 : 80)),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openAlertTarget(a),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(_severityIcon(sev, cat), color: col, size: 22),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            a['title']?.toString() ?? '-',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13,
                                              color: isDanger ? const Color(0xFF9F1239) : AppColors.textMain,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            a['message']?.toString() ?? '',
                                            style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (cat == 'OPT' || cat == 'JADWAL' || a['href'] == '/pengajuan')
                                      const Icon(Icons.chevron_right, size: 18, color: AppColors.textMuted),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),

                      const SizedBox(height: 18),
                      const Text('Log Aktivitas & Audit Trail', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      const SizedBox(height: 10),

                      if (_auditLogs.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: const Text(
                            'Belum ada log audit aktivitas terbaru tercatat di database Neon.',
                            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                          ),
                        )
                      else
                        ..._auditLogs.map((log) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              elevation: 0,
                              color: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: const BorderSide(color: AppColors.border),
                              ),
                              child: ListTile(
                                leading: const Icon(Icons.history, color: AppColors.primary),
                                title: Text(log['action']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                subtitle: Text(
                                  '${log['detail'] ?? ''}\nOleh: ${log['actor'] ?? '-'}',
                                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                ),
                                isThreeLine: true,
                              ),
                            )),
                    ],
                  ),
                ),
    );
  }

  Widget _buildCounterBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            const SizedBox(height: 4),
            Text(value, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }
}
