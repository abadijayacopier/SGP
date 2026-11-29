import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';

/// Pusat Notifikasi & Log Audit Aktivitas BPP Lembeyan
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

  Future<void> _fetchNotifikasi() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiClient.instance.get('/notifikasi');
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final data = res.data as Map<String, dynamic>;
        final rawAlerts = (data['alerts'] as List?) ?? [];
        final rawLogs = (data['auditLogs'] as List?) ?? [];
        final counts = (data['counts'] as Map<String, dynamic>?) ?? {};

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
    } catch (e) {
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
      case 'warning':
        return AppColors.accentAmber;
      case 'info':
        return AppColors.accentBlue;
      default:
        return AppColors.primary;
    }
  }

  IconData _severityIcon(String sev) {
    switch (sev) {
      case 'warning':
        return Icons.warning_amber_rounded;
      case 'info':
        return Icons.info_outline;
      default:
        return Icons.check_circle_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Notifikasi & Audit BPP', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
                      // Ringkasan Antrean
                      Row(
                        children: [
                          _buildCounterBox('Verifikasi PPL', '${_counts['menungguPplCount'] ?? 0}', AppColors.accentAmber),
                          const SizedBox(width: 8),
                          _buildCounterBox('Otorisasi Dinas', '${_counts['menungguDinasCount'] ?? 0}', AppColors.accentBlue),
                          const SizedBox(width: 8),
                          _buildCounterBox('Disetujui SK', '${_counts['disetujuiCount'] ?? 0}', AppColors.primary),
                        ],
                      ),

                      const SizedBox(height: 18),
                      const Text('Pemberitahuan Sistem (Live Neon)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                      const SizedBox(height: 10),

                      if (_alerts.isEmpty)
                        const Text('Tidak ada notifikasi aktif.', style: TextStyle(color: AppColors.textMuted, fontSize: 12))
                      else
                        ..._alerts.map((a) {
                          final sev = a['severity']?.toString() ?? 'success';
                          final col = _severityColor(sev);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: col.withAlpha(80)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(_severityIcon(sev), color: col, size: 22),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(a['title']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                      const SizedBox(height: 4),
                                      Text(
                                        a['message']?.toString() ?? '',
                                        style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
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
