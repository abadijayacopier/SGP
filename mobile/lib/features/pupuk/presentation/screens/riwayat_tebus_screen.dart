import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/bluetooth_printer_service.dart';
import '../../../settings/presentation/screens/printer_settings_screen.dart';
import 'kartu_tani_screen.dart';
import 'kasir_penebusan_screen.dart';

/// Layar Kuota Pupuk Bersubsidi e-RDKK, Kasir Penebusan Kios & Riwayat Transaksi
/// 100% Real-Time Neon PostgreSQL (/api/pupuk/alokasi & /api/pupuk/penyaluran) + Cetak Thermal Bluetooth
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

  final TextEditingController _searchAlokasiCtrl = TextEditingController();
  final TextEditingController _searchRiwayatCtrl = TextEditingController();
  String _searchAlokasi = '';
  String _searchRiwayat = '';
  String? _printingNotaId;

  double _totalUrea = 0;
  double _sisaUrea = 0;
  double _totalNpk = 0;
  double _sisaNpk = 0;
  double _totalOrganik = 0;
  double _sisaOrganik = 0;

  bool get _canRedeem {
    final u = AuthSessionService.instance.currentUser;
    if (u == null || u.role == UserRole.petani) return false;
    return u.hasPermission(AppPermissions.kuotaTebus);
  }

  bool get _canCancelTransaction {
    final u = AuthSessionService.instance.currentUser;
    if (u == null) return false;
    return u.role == UserRole.admin ||
        u.role == UserRole.kios ||
        u.hasPermission(AppPermissions.pengesahanDinas);
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _fetchData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchAlokasiCtrl.dispose();
    _searchRiwayatCtrl.dispose();
    super.dispose();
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

  Future<void> _openKasir({Map<String, dynamic>? initialAlokasi}) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => KasirPenebusanScreen(
          alokasiList: _alokasiList,
          initialAlokasi: initialAlokasi,
        ),
      ),
    );
    if (result == true) {
      await _fetchData();
      _tabController.animateTo(1);
    }
  }

  Future<void> _printNota(Map<String, dynamic> r) async {
    final id = r['id']?.toString() ?? r['nomorNota']?.toString() ?? '';
    setState(() => _printingNotaId = id);

    final petani = (r['petani'] as Map<String, dynamic>?) ?? {};
    final poktan = petani['poktan'] as Map<String, dynamic>?;
    final desa = petani['desa']?.toString() ?? '-';
    final poktanNama = poktan?['nama']?.toString();
    final urea = (r['jumlahUreaKg'] as num?)?.toDouble() ?? 0;
    final npk = (r['jumlahNpkKg'] as num?)?.toDouble() ?? 0;
    final org = (r['jumlahOrganikKg'] as num?)?.toDouble() ?? 0;
    final total = (r['totalBiayaRp'] as num?)?.toDouble() ?? ((urea * 2250) + (npk * 2300) + (org * 800));

    final res = await BluetoothPrinterService.instance.printNotaPenebusan(
      nomorNota: r['nomorNota']?.toString() ?? '-',
      tanggal: _formatDateTime(r['tanggalPenyaluran']?.toString() ?? r['createdAt']?.toString() ?? ''),
      namaKios: r['namaKios']?.toString() ?? 'CV. BUMI SUBUR',
      petugasKios: r['petugasKios']?.toString() ?? 'Petugas Kios',
      namaPetani: petani['nama']?.toString() ?? r['namaPetani']?.toString() ?? 'Petani',
      nikPetani: petani['nik']?.toString() ?? '-',
      desaPoktan: poktanNama != null ? '$desa / $poktanNama' : desa,
      pengurusPoktan: r['namaPengurusPoktan']?.toString(),
      ureaKg: urea,
      npkKg: npk,
      organikKg: org,
      totalBiayaRp: total,
      catatan: r['catatan']?.toString(),
    );

    if (!mounted) return;
    setState(() => _printingNotaId = null);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res['message']?.toString() ?? ''),
        backgroundColor: res['success'] == true ? AppColors.primary : AppColors.danger,
        action: res['needsSetup'] == true
            ? SnackBarAction(
                label: 'ATUR PRINTER',
                textColor: Colors.white,
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()),
                ),
              )
            : null,
      ),
    );
  }

  Future<void> _confirmCancelPenyaluran(Map<String, dynamic> r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Batalkan Penebusan?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          'Batalkan nota ${r['nomorNota']}? Jatah kuota petani dan stok kios akan otomatis dikembalikan di database Neon PostgreSQL.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Batalkan Nota'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      final res = await ApiClient.instance.delete('/pupuk/penyaluran', queryParameters: {'id': r['id']});
      if (res.data?['success'] == true) {
        await _fetchData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(res.data?['message']?.toString() ?? 'Penebusan dibatalkan & kuota dikembalikan.'),
              backgroundColor: AppColors.primary,
            ),
          );
        }
      }
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['error'] ?? e.message) : e.message;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$msg'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  String _formatDateTime(String raw) {
    if (raw.isEmpty) return '-';
    try {
      final dt = DateTime.parse(raw).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year} '
          '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.length >= 10 ? raw.substring(0, 10) : raw;
    }
  }

  String _formatRp(double val) {
    final rounded = val.round().toString();
    final reg = RegExp(r'\B(?=(\d{3})+(?!\d))');
    return 'Rp ${rounded.replaceAll(reg, '.')}';
  }

  List<Map<String, dynamic>> get _filteredAlokasi {
    if (_searchAlokasi.trim().isEmpty) return _alokasiList;
    final q = _searchAlokasi.trim().toLowerCase();
    return _alokasiList.where((a) {
      final p = (a['petani'] as Map<String, dynamic>?) ?? {};
      final nama = (p['nama']?.toString() ?? '').toLowerCase();
      final nik = (p['nik']?.toString() ?? '').toLowerCase();
      final desa = (p['desa']?.toString() ?? '').toLowerCase();
      final poktan = (p['poktan']?['nama']?.toString() ?? '').toLowerCase();
      return nama.contains(q) || nik.contains(q) || desa.contains(q) || poktan.contains(q);
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredRiwayat {
    if (_searchRiwayat.trim().isEmpty) return _riwayatList;
    final q = _searchRiwayat.trim().toLowerCase();
    return _riwayatList.where((r) {
      final p = (r['petani'] as Map<String, dynamic>?) ?? {};
      final nama = (p['nama']?.toString() ?? '').toLowerCase();
      final nik = (p['nik']?.toString() ?? '').toLowerCase();
      final nota = (r['nomorNota']?.toString() ?? '').toLowerCase();
      final kios = (r['namaKios']?.toString() ?? '').toLowerCase();
      return nama.contains(q) || nik.contains(q) || nota.contains(q) || kios.contains(q);
    }).toList();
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
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Setting Printer Bluetooth',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()),
            ),
          ),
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
      floatingActionButton: (_canRedeem && !_isLoading)
          ? FloatingActionButton.extended(
              onPressed: () => _openKasir(),
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.point_of_sale_rounded),
              label: const Text('Proses Tebus', style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : null,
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
    final visibleList = _filteredAlokasi;

    return RefreshIndicator(
      onRefresh: _fetchData,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
        itemCount: visibleList.length + 1,
        itemBuilder: (ctx, idx) {
          if (idx == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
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

                const SizedBox(height: 14),
                _buildProgressCard('Pupuk Urea Bersubsidi', _sisaUrea, _totalUrea, AppColors.primary),
                const SizedBox(height: 10),
                _buildProgressCard('NPK Phonska Bersubsidi', _sisaNpk, _totalNpk, AppColors.accentAmber),
                const SizedBox(height: 10),
                _buildProgressCard('Pupuk Organik / Petroganik', _sisaOrganik, _totalOrganik, AppColors.accentBlue),

                const SizedBox(height: 16),
                TextField(
                  controller: _searchAlokasiCtrl,
                  onChanged: (v) => setState(() => _searchAlokasi = v),
                  decoration: InputDecoration(
                    hintText: 'Cari petani, NIK, desa, atau poktan...',
                    hintStyle: const TextStyle(fontSize: 13),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchAlokasi.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchAlokasiCtrl.clear();
                              setState(() => _searchAlokasi = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Daftar Alokasi per Petani (${visibleList.length})',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textMain),
                ),
                const SizedBox(height: 10),
                if (visibleList.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text('Data alokasi petani tidak ditemukan.', style: TextStyle(color: AppColors.textMuted)),
                    ),
                  ),
              ],
            );
          }

          final a = visibleList[idx - 1];
          final petani = (a['petani'] as Map<String, dynamic>?) ?? {};
          final nama = petani['nama']?.toString() ?? 'Petani';
          final nik = petani['nik']?.toString() ?? '';
          final desa = petani['desa']?.toString() ?? '-';
          final sisaU = (a['sisaUreaKg'] as num?)?.toDouble() ?? 0;
          final sisaN = (a['sisaNpkKg'] as num?)?.toDouble() ?? 0;
          final sisaO = (a['sisaOrganikKg'] as num?)?.toDouble() ?? 0;
          final hasQuota = sisaU > 0 || sisaN > 0 || sisaO > 0;

          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 0,
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: AppColors.border),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        radius: 19,
                        backgroundColor: AppColors.primarySurface,
                        child: Icon(Icons.agriculture, color: AppColors.primaryDark, size: 19),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(nama, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textMain)),
                            Text(
                              'Desa $desa • ${a['musimTanam'] ?? 'MT 1'} ${a['tahun'] ?? 2026} (${a['komoditas'] ?? 'Padi'})',
                              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Sisa Kuota: Urea ${sisaU.toStringAsFixed(0)} kg  •  NPK ${sisaN.toStringAsFixed(0)} kg  •  Organik ${sisaO.toStringAsFixed(0)} kg',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (nik.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => KartuTaniScreen(initialNik: nik)),
                            );
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primaryDark,
                            side: const BorderSide(color: AppColors.primaryBorder),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.qr_code_2, size: 16),
                          label: const Text('Kartu Tani', style: TextStyle(fontSize: 12)),
                        ),
                      if (_canRedeem) ...[
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: hasQuota ? () => _openKasir(initialAlokasi: a) : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryDark,
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.point_of_sale_rounded, size: 16),
                          label: Text(
                            hasQuota ? 'Tebus Pupuk' : 'Kuota Habis',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRiwayatTab() {
    final visibleRiwayat = _filteredRiwayat;

    return Column(
      children: [
        if (_riwayatList.isNotEmpty)
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: TextField(
              controller: _searchRiwayatCtrl,
              onChanged: (v) => setState(() => _searchRiwayat = v),
              decoration: InputDecoration(
                hintText: 'Cari nomor nota, nama petani, NIK, atau kios...',
                hintStyle: const TextStyle(fontSize: 13),
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchRiwayat.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchRiwayatCtrl.clear();
                          setState(() => _searchRiwayat = '');
                        },
                      )
                    : null,
                isDense: true,
                filled: true,
                fillColor: AppColors.background,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
        Expanded(
          child: visibleRiwayat.isEmpty
              ? RefreshIndicator(
                  onRefresh: _fetchData,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    children: [
                      const SizedBox(height: 80),
                      const Icon(Icons.receipt_long_outlined, size: 56, color: AppColors.textMuted),
                      const SizedBox(height: 12),
                      const Center(
                        child: Text(
                          'Belum Ada Transaksi Penebusan',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textMain),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _canRedeem
                            ? 'Tekan tombol "+ Proses Tebus" di bawah untuk melayani penebusan pupuk bersubsidi & cetak struk thermal Bluetooth.'
                            : 'Database Neon PostgreSQL belum mencatat transaksi penebusan pupuk di kios untuk musim berjalan.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.45),
                      ),
                      if (_canRedeem) ...[
                        const SizedBox(height: 18),
                        Center(
                          child: ElevatedButton.icon(
                            onPressed: () => _openKasir(),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryDark,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.point_of_sale_rounded),
                            label: const Text('Buka Kasir Penebusan Pupuk', style: TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _fetchData,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
                    itemCount: visibleRiwayat.length,
                    itemBuilder: (ctx, idx) {
                      final r = visibleRiwayat[idx];
                      final id = r['id']?.toString() ?? r['nomorNota']?.toString() ?? '';
                      final petani = (r['petani'] as Map<String, dynamic>?) ?? {};
                      final nama = petani['nama']?.toString() ?? r['namaPetani']?.toString() ?? 'Petani';
                      final nik = petani['nik']?.toString() ?? '-';
                      final kios = r['namaKios']?.toString() ?? '-';
                      final nota = r['nomorNota']?.toString() ?? '-';
                      final tgl = _formatDateTime(r['tanggalPenyaluran']?.toString() ?? r['createdAt']?.toString() ?? '');
                      final urea = (r['jumlahUreaKg'] as num?)?.toDouble() ?? 0;
                      final npk = (r['jumlahNpkKg'] as num?)?.toDouble() ?? 0;
                      final org = (r['jumlahOrganikKg'] as num?)?.toDouble() ?? 0;
                      final total = (r['totalBiayaRp'] as num?)?.toDouble() ??
                          ((urea * 2250) + (npk * 2300) + (org * 800));
                      final isPrinting = _printingNotaId == id;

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
                              Text(nama, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textMain)),
                              Text('NIK: $nik • Kios: $kios', style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                              const Divider(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Urea: ${urea.toStringAsFixed(0)} kg • NPK: ${npk.toStringAsFixed(0)} kg • Org: ${org.toStringAsFixed(0)} kg',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textMain),
                                    ),
                                  ),
                                  Text(
                                    _formatRp(total),
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  ElevatedButton.icon(
                                    onPressed: isPrinting ? null : () => _printNota(r),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF0F766E),
                                      foregroundColor: Colors.white,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: isPrinting
                                        ? const SizedBox(
                                            width: 14,
                                            height: 14,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                          )
                                        : const Icon(Icons.print_rounded, size: 16),
                                    label: Text(
                                      isPrinting ? 'Mencetak...' : 'Cetak Struk',
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  if (_canCancelTransaction) ...[
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      onPressed: () => _confirmCancelPenyaluran(r),
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: AppColors.danger,
                                        side: BorderSide(color: AppColors.danger.withAlpha(120)),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      icon: const Icon(Icons.undo_rounded, size: 16),
                                      label: const Text('Batalkan', style: TextStyle(fontSize: 12)),
                                    ),
                                  ],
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
