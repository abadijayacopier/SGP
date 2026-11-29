import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';
import 'kartu_tani_screen.dart';

/// Layar Kuota Pupuk Bersubsidi e-RDKK & Riwayat Penebusan Kios
/// 100% Real-Time dari Neon PostgreSQL (/api/pupuk/alokasi & /api/pupuk/penyaluran) — TANPA DUMMY
class RiwayatTebusScreen extends StatefulWidget {
  const RiwayatTebusScreen({super.key});

  @override
  State<RiwayatTebusScreen> createState() => _RiwayatTebusScreenState();
}

class _RiwayatTebusScreenState extends State<RiwayatTebusScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isLoading = true;
  String? _errorMessage;

  List<Map<String, dynamic>> _alokasiList = [];
  List<Map<String, dynamic>> _riwayatList = [];

  double _totalUrea = 0;
  double _sisaUrea = 0;
  double _totalNpk = 0;
  double _sisaNpk = 0;
  double _totalOrganik = 0;
  double _sisaOrganik = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchData();
  }

  Future<void> _fetchData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final user = AuthSessionService.instance.currentUser;
    final isPetani = user?.role == UserRole.petani && user?.nik != null;

    try {
      final results = await Future.wait([
        ApiClient.instance.get('/pupuk/alokasi'),
        ApiClient.instance.get('/pupuk/penyaluran'),
      ]);

      final alokasiRes = results[0];
      final penyaluranRes = results[1];

      // 1. Parse Alokasi Real Neon
      List<Map<String, dynamic>> parsedAlokasi = [];
      if (alokasiRes.statusCode == 200) {
        final raw = alokasiRes.data;
        final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
        for (final item in items) {
          final m = Map<String, dynamic>.from(item as Map);
          if (isPetani) {
            final pNik = m['petani']?['nik']?.toString() ?? '';
            if (pNik != user!.nik) continue;
          }
          parsedAlokasi.add(m);
        }
      }

      double tU = 0, sU = 0, tN = 0, sN = 0, tO = 0, sO = 0;
      for (final a in parsedAlokasi) {
        tU += (a['jatahUreaKg'] as num?)?.toDouble() ?? 0.0;
        sU += (a['sisaUreaKg'] as num?)?.toDouble() ?? 0.0;
        tN += (a['jatahNpkKg'] as num?)?.toDouble() ?? 0.0;
        sN += (a['sisaNpkKg'] as num?)?.toDouble() ?? 0.0;
        tO += (a['jatahOrganikKg'] as num?)?.toDouble() ?? 0.0;
        sO += (a['sisaOrganikKg'] as num?)?.toDouble() ?? 0.0;
      }

      // 2. Parse Penyaluran Real Neon
      List<Map<String, dynamic>> parsedRiwayat = [];
      if (penyaluranRes.statusCode == 200) {
        final raw = penyaluranRes.data;
        final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
        for (final item in items) {
          final m = Map<String, dynamic>.from(item as Map);
          if (isPetani) {
            final pNik = m['petani']?['nik']?.toString() ?? '';
            if (pNik != user!.nik) continue;
          }
          parsedRiwayat.add(m);
        }
      }

      if (mounted) {
        setState(() {
          _alokasiList = parsedAlokasi;
          _riwayatList = parsedRiwayat;
          _totalUrea = tU;
          _sisaUrea = sU;
          _totalNpk = tN;
          _sisaNpk = sN;
          _totalOrganik = tO;
          _sisaOrganik = sO;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Gagal terhubung ke database Neon PostgreSQL. Periksa koneksi internet Anda.';
        });
      }
    }
  }

  String _formatDate(String raw) {
    if (raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
    } catch (_) {
      return raw.length >= 10 ? raw.substring(0, 10) : raw;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Pupuk Bersubsidi & e-RDKK', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Segarkan dari Neon',
            onPressed: _fetchData,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.accentYellow,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(text: 'Kuota e-RDKK (${_alokasiList.length})', icon: const Icon(Icons.analytics_outlined)),
            Tab(text: 'Riwayat Tebus (${_riwayatList.length})', icon: const Icon(Icons.receipt_long_outlined)),
          ],
        ),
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
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _fetchData,
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildQuotaTab(),
                    _buildRiwayatTab(),
                  ],
                ),
    );
  }

  Widget _buildQuotaTab() {
    return RefreshIndicator(
      onRefresh: _fetchData,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Header Card Real Neon
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF047857), Color(0xFF065F46)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Rekapitulasi Real Kuota e-RDKK (Neon)',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_alokasiList.length} data alokasi petani aktif terdaftar di BPP Lembeyan',
                  style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _buildSummaryPill('Urea Sisa', '${_sisaUrea.toStringAsFixed(0)} kg'),
                    const SizedBox(width: 8),
                    _buildSummaryPill('NPK Sisa', '${_sisaNpk.toStringAsFixed(0)} kg'),
                    const SizedBox(width: 8),
                    _buildSummaryPill('Organik', '${_sisaOrganik.toStringAsFixed(0)} kg'),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),
          _buildProgressCard('Pupuk Urea Bersubsidi', _sisaUrea, _totalUrea, AppColors.primary),
          const SizedBox(height: 10),
          _buildProgressCard('NPK Phonska Bersubsidi', _sisaNpk, _totalNpk, AppColors.accentAmber),
          const SizedBox(height: 10),
          _buildProgressCard('Pupuk Organik / Petroganik', _sisaOrganik, _totalOrganik, AppColors.accentBlue),

          const SizedBox(height: 18),
          Text(
            'Daftar Alokasi per Petani (${_alokasiList.length})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textMain),
          ),
          const SizedBox(height: 10),

          if (_alokasiList.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('Belum ada data alokasi e-RDKK di database Neon.', style: TextStyle(color: AppColors.textMuted)),
              ),
            )
          else
            ..._alokasiList.take(50).map((a) {
              final petani = (a['petani'] as Map<String, dynamic>?) ?? {};
              final nama = petani['nama']?.toString() ?? 'Petani';
              final nik = petani['nik']?.toString() ?? '';
              final desa = petani['desa']?.toString() ?? '-';

              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: AppColors.border),
                ),
                child: ListTile(
                  onTap: nik.isEmpty
                      ? null
                      : () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => KartuTaniScreen(initialNik: nik)),
                          );
                        },
                  leading: const CircleAvatar(
                    backgroundColor: AppColors.primarySurface,
                    child: Icon(Icons.agriculture, color: AppColors.primaryDark, size: 20),
                  ),
                  title: Text(nama, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  subtitle: Text(
                    'Desa $desa • ${a['musimTanam'] ?? 'MT 1'} ${a['tahun'] ?? 2026} (${a['komoditas'] ?? 'Padi'})\nUrea: ${(a['sisaUreaKg'] as num?)?.toStringAsFixed(0) ?? 0}kg | NPK: ${(a['sisaNpkKg'] as num?)?.toStringAsFixed(0) ?? 0}kg | Org: ${(a['sisaOrganikKg'] as num?)?.toStringAsFixed(0) ?? 0}kg',
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.4),
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.qr_code_2, color: AppColors.primary),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRiwayatTab() {
    if (_riwayatList.isEmpty) {
      return RefreshIndicator(
        onRefresh: _fetchData,
        child: ListView(
          children: const [
            SizedBox(height: 100),
            Icon(Icons.receipt_long_outlined, size: 56, color: AppColors.textMuted),
            SizedBox(height: 12),
            Center(
              child: Text(
                'Belum Ada Transaksi Penebusan',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textMain),
              ),
            ),
            SizedBox(height: 6),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                'Database Neon PostgreSQL belum mencatat transaksi penebusan pupuk di kios untuk musim berjalan.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _fetchData,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _riwayatList.length,
        itemBuilder: (ctx, idx) {
          final r = _riwayatList[idx];
          final petani = (r['petani'] as Map<String, dynamic>?) ?? {};
          final nama = petani['nama']?.toString() ?? r['namaPetani']?.toString() ?? 'Petani';
          final kios = r['namaKios']?.toString() ?? '-';
          final nota = r['nomorNota']?.toString() ?? '-';
          final tgl = _formatDate(r['tanggalPenyaluran']?.toString() ?? r['createdAt']?.toString() ?? '');
          final urea = (r['jumlahUreaKg'] as num?)?.toDouble() ?? 0;
          final npk = (r['jumlahNpkKg'] as num?)?.toDouble() ?? 0;
          final org = (r['jumlahOrganikKg'] as num?)?.toDouble() ?? 0;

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
                      Text(nota, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primaryDark)),
                      Text(tgl, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(nama, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textMain)),
                  Text('Kios: $kios', style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                  const Divider(height: 16),
                  Text(
                    'Urea: ${urea.toStringAsFixed(0)} kg • NPK: ${npk.toStringAsFixed(0)} kg • Organik: ${org.toStringAsFixed(0)} kg',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSummaryPill(String label, String value) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(35),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
          ],
        ),
      ),
    );
  }

  Widget _buildProgressCard(String title, double sisa, double total, Color color) {
    final ratio = total > 0 ? (sisa / total).clamp(0.0, 1.0) : 0.0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              Text(
                '${sisa.toStringAsFixed(0)} / ${total.toStringAsFixed(0)} kg',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: color),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: ratio,
            backgroundColor: color.withAlpha(35),
            valueColor: AlwaysStoppedAnimation<Color>(color),
            minHeight: 6,
            borderRadius: BorderRadius.circular(6),
          ),
        ],
      ),
    );
  }
}
