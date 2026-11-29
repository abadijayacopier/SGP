import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';

/// Daftar Pengajuan e-RDKK & Verifikasi Berkas Lapangan
/// 100% Real-Time dari Neon PostgreSQL (/api/pengajuan)
class PengajuanErdkkScreen extends StatefulWidget {
  const PengajuanErdkkScreen({super.key});

  @override
  State<PengajuanErdkkScreen> createState() => _PengajuanErdkkScreenState();
}

class _PengajuanErdkkScreenState extends State<PengajuanErdkkScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  String _selectedStatus = 'SEMUA';
  List<Map<String, dynamic>> _items = [];

  final List<Map<String, String>> _statusOptions = const [
    {'value': 'SEMUA', 'label': 'Semua'},
    {'value': 'DIAJUKAN_POKTAN', 'label': 'Menunggu PPL'},
    {'value': 'DIVERIFIKASI_PPL', 'label': 'Menunggu Dinas'},
    {'value': 'DISETUJUI_DINAS', 'label': 'Disetujui'},
    {'value': 'DITOLAK', 'label': 'Ditolak'},
  ];

  @override
  void initState() {
    super.initState();
    _fetchPengajuan();
  }

  Future<void> _fetchPengajuan() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final params = <String, dynamic>{};
      if (_selectedStatus != 'SEMUA') {
        params['status'] = _selectedStatus;
      }

      final res = await ApiClient.instance.get('/pengajuan', queryParameters: params);
      if (res.statusCode == 200) {
        final raw = res.data;
        final List list = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
        if (mounted) {
          setState(() {
            _items = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Gagal mengambil data Pengajuan e-RDKK dari server Neon.';
        });
      }
      return;
    }

    if (mounted) setState(() => _isLoading = false);
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'DISETUJUI_DINAS':
        return AppColors.success;
      case 'DIVERIFIKASI_PPL':
        return AppColors.accentBlue;
      case 'DITOLAK':
        return AppColors.danger;
      default:
        return AppColors.accentAmber;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Pengajuan e-RDKK', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchPengajuan),
        ],
      ),
      body: Column(
        children: [
          // Filter Chips Status
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _statusOptions.map((opt) {
                  final active = _selectedStatus == opt['value'];
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(
                        opt['label']!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: active ? Colors.white : AppColors.textMain,
                        ),
                      ),
                      selected: active,
                      selectedColor: AppColors.primary,
                      backgroundColor: AppColors.background,
                      onSelected: (_) {
                        setState(() => _selectedStatus = opt['value']!);
                        _fetchPengajuan();
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          Expanded(
            child: _isLoading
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
                                onPressed: _fetchPengajuan,
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _items.isEmpty
                        ? RefreshIndicator(
                            onRefresh: _fetchPengajuan,
                            child: ListView(
                              children: const [
                                SizedBox(height: 100),
                                Icon(Icons.assignment_turned_in_outlined, size: 56, color: AppColors.textMuted),
                                SizedBox(height: 12),
                                Center(
                                  child: Text(
                                    'Belum Ada Berkas Pengajuan',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textMain),
                                  ),
                                ),
                                SizedBox(height: 6),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 32),
                                  child: Text(
                                    'Tidak ada usulan pengajuan e-RDKK dengan status terpilih pada database Neon PostgreSQL saat ini.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _fetchPengajuan,
                            child: ListView.builder(
                              padding: const EdgeInsets.all(16),
                              itemCount: _items.length,
                              itemBuilder: (ctx, idx) {
                                final item = _items[idx];
                                final status = item['status']?.toString() ?? 'DIAJUKAN_POKTAN';
                                final poktan = item['poktan'] as Map<String, dynamic>?;

                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  elevation: 0,
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: const BorderSide(color: AppColors.border),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              item['nomorPengajuan']?.toString() ?? '-',
                                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: _statusColor(status).withAlpha(25),
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              child: Text(
                                                status.replaceAll('_', ' '),
                                                style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _statusColor(status)),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          item['namaPemilik']?.toString() ?? '-',
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textMain),
                                        ),
                                        Text(
                                          'NIK: ${item['nikPemilik'] ?? '-'} • ${poktan?['nama'] ?? '-'} (Desa ${item['desa'] ?? '-'})',
                                          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                        ),
                                        const Divider(height: 16),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(
                                              'Komoditas: ${item['komoditasRencana'] ?? 'Padi'}',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                            ),
                                            Text(
                                              '${(item['luasHa'] as num?)?.toStringAsFixed(2) ?? '0.00'} Ha • TA ${item['tahunPengajuan'] ?? 2027}',
                                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
