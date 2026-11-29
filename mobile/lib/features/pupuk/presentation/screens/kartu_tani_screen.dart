import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/services/auth_session_service.dart';

/// Kartu Tani Digital & Cek Kuota Pupuk e-RDKK
/// Terintegrasi Dinamis dengan Neon PostgreSQL & SQLite Offline
class KartuTaniScreen extends StatefulWidget {
  final Map<String, dynamic>? farmerData;
  final String? initialNik;
  final String? initialName;
  final String? initialPoktan;
  final String? initialDesa;
  final double? initialLuasHa;

  const KartuTaniScreen({
    super.key,
    this.farmerData,
    this.initialNik,
    this.initialName,
    this.initialPoktan,
    this.initialDesa,
    this.initialLuasHa,
  });

  @override
  State<KartuTaniScreen> createState() => _KartuTaniScreenState();
}

class _KartuTaniScreenState extends State<KartuTaniScreen> {
  String _namaPetani = '';
  String _nik = '';
  String _namaPoktan = '';
  String _desa = '';
  double _luasHa = 0.0;

  double _jatahUrea = 0.0;
  double _sisaUrea = 0.0;
  double _jatahNpk = 0.0;
  double _sisaNpk = 0.0;
  double _jatahOrganik = 0.0;
  double _sisaOrganik = 0.0;

  bool _isLoading = false;
  String? _dataSourceInfo;
  List<Map<String, dynamic>> _riwayatTebus = [];
  List<Map<String, dynamic>> _availableFarmers = [];

  @override
  void initState() {
    super.initState();
    _initFarmerData();
    _loadAvailableFarmers();
  }

  void _initFarmerData() {
    if (widget.farmerData != null) {
      final f = widget.farmerData!;
      _namaPetani = f['nama']?.toString() ?? f['name']?.toString() ?? 'Petani';
      _nik = f['nik']?.toString() ?? '';
      _namaPoktan = f['poktan']?['nama']?.toString() ?? f['poktan_nama']?.toString() ?? 'Poktan Mandiri';
      _desa = f['desa']?.toString() ?? 'Kediren';
      _luasHa = (f['totalLuasLahan'] as num?)?.toDouble() ??
          (f['luas_lahan'] as num?)?.toDouble() ??
          (f['luasHa'] as num?)?.toDouble() ??
          1.0;
      _calculateDefaultQuotas(_luasHa);
      _fetchRealDataFromServer(_nik);
      return;
    }

    if (widget.initialNik != null && widget.initialNik!.isNotEmpty) {
      _nik = widget.initialNik!;
      _namaPetani = widget.initialName ?? 'Petani';
      _namaPoktan = widget.initialPoktan ?? 'Poktan Sri Mulyo';
      _desa = widget.initialDesa ?? 'Kediren';
      _luasHa = widget.initialLuasHa ?? 1.25;
      _calculateDefaultQuotas(_luasHa);
      _fetchRealDataFromServer(_nik);
      return;
    }

    // Cek pengguna yang sedang login
    final user = AuthSessionService.instance.currentUser;
    if (user != null && user.role == UserRole.petani && user.nik != null && user.nik!.isNotEmpty) {
      _nik = user.nik!;
      _namaPetani = user.name;
      _namaPoktan = user.poktanName ?? 'Poktan Sri Mulyo';
      _desa = user.desa ?? 'Kediren';
      _luasHa = user.totalLuasLahan ?? 1.25;
      _calculateDefaultQuotas(_luasHa);
      _fetchRealDataFromServer(_nik);
    } else {
      // Default: Muat petani pertama dari database lokal
      _loadFirstFarmerFromDb();
    }
  }

  void _calculateDefaultQuotas(double luas) {
    // Standar e-RDKK Pertanian Lembeyan per Hektar per Tahun:
    // Urea: ~150 kg/Ha, NPK: ~120 kg/Ha, Organik: ~200 kg/Ha
    final effectiveLuas = luas > 0 ? luas : 1.0;
    _jatahUrea = (effectiveLuas * 150).roundToDouble();
    _sisaUrea = _jatahUrea;
    _jatahNpk = (effectiveLuas * 120).roundToDouble();
    _sisaNpk = _jatahNpk;
    _jatahOrganik = (effectiveLuas * 200).roundToDouble();
    _sisaOrganik = _jatahOrganik;
    _dataSourceInfo = 'Estimasi alokasi e-RDKK berdasar luas lahan ($effectiveLuas Ha)';
  }

  Future<void> _loadFirstFarmerFromDb() async {
    setState(() => _isLoading = true);
    try {
      final db = await AppDatabase.instance.database;
      final list = await db.query('cached_petani', limit: 1);
      if (list.isNotEmpty) {
        final p = list.first;
        setState(() {
          _nik = p['nik']?.toString() ?? '3520033010900002';
          _namaPetani = p['nama']?.toString() ?? 'SUPRIYANTO';
          _namaPoktan = p['poktan_nama']?.toString() ?? 'Poktan Sri Mulyo';
          _desa = p['desa']?.toString() ?? 'Kediren';
          _luasHa = (p['luas_lahan'] as num?)?.toDouble() ?? 1.85;
          _calculateDefaultQuotas(_luasHa);
        });
        _fetchRealDataFromServer(_nik);
      }
    } catch (_) {
      // Abaikan jika database belum siap
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadAvailableFarmers() async {
    try {
      final db = await AppDatabase.instance.database;
      final list = await db.query('cached_petani', orderBy: 'nama ASC');
      if (mounted) {
        setState(() {
          _availableFarmers = list;
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchRealDataFromServer(String queryNik) async {
    if (queryNik.isEmpty) return;

    setState(() => _isLoading = true);

    try {
      // 1. Panggil endpoint resmi cek-kuota Neon PostgreSQL
      final res = await ApiClient.instance.get('/cek-kuota', queryParameters: {'q': queryNik});
      if (res.statusCode == 200 && res.data != null && res.data['success'] == true) {
        final data = res.data;
        final petani = data['petani'] as Map<String, dynamic>?;

        if (petani != null) {
          final alokasiList = (petani['alokasiPupuk'] as List?) ?? [];
          final penyaluranList = (petani['penyaluranPupuk'] as List?) ?? [];

          double totalUrea = 0.0;
          double totalNpk = 0.0;
          double totalOrganik = 0.0;

          for (final a in alokasiList) {
            totalUrea += (a['ureaKg'] as num?)?.toDouble() ?? (a['kuotaUrea'] as num?)?.toDouble() ?? 0.0;
            totalNpk += (a['npkKg'] as num?)?.toDouble() ?? (a['kuotaNpk'] as num?)?.toDouble() ?? 0.0;
            totalOrganik += (a['organikKg'] as num?)?.toDouble() ?? (a['kuotaOrganik'] as num?)?.toDouble() ?? 0.0;
          }

          double tebusUrea = 0.0;
          double tebusNpk = 0.0;
          double tebusOrganik = 0.0;
          List<Map<String, dynamic>> tebusHistory = [];

          for (final p in penyaluranList) {
            final u = (p['jumlahUrea'] as num?)?.toDouble() ?? 0.0;
            final n = (p['jumlahNpk'] as num?)?.toDouble() ?? 0.0;
            final o = (p['jumlahOrganik'] as num?)?.toDouble() ?? 0.0;
            tebusUrea += u;
            tebusNpk += n;
            tebusOrganik += o;

            tebusHistory.add({
              'nomorNota': p['nomorNota'] ?? 'NOTA-${p['id']}',
              'tanggal': p['tanggalPenyaluran'] ?? p['createdAt'] ?? '',
              'kios': p['namaKios'] ?? 'CV. Bumi Subur',
              'urea': u,
              'npk': n,
              'organik': o,
            });
          }

          if (mounted) {
            setState(() {
              _namaPetani = petani['nama'] ?? _namaPetani;
              _nik = petani['nik'] ?? _nik;
              _namaPoktan = petani['poktan']?['nama'] ?? _namaPoktan;
              _desa = petani['desa'] ?? _desa;
              _luasHa = (petani['totalLuasLahan'] as num?)?.toDouble() ?? _luasHa;

              if (totalUrea > 0 || totalNpk > 0 || totalOrganik > 0) {
                _jatahUrea = totalUrea;
                _sisaUrea = (totalUrea - tebusUrea).clamp(0.0, totalUrea);
                _jatahNpk = totalNpk;
                _sisaNpk = (totalNpk - tebusNpk).clamp(0.0, totalNpk);
                _jatahOrganik = totalOrganik;
                _sisaOrganik = (totalOrganik - tebusOrganik).clamp(0.0, totalOrganik);
                _dataSourceInfo = '✅ Terhubung Real-Time ke Database Neon PostgreSQL';
              } else {
                _calculateDefaultQuotas(_luasHa);
                _dataSourceInfo = 'Data petani valid di Neon, alokasi pupuk dihitung otomatis';
              }
              _riwayatTebus = tebusHistory;
              _isLoading = false;
            });
            return;
          }
        }
      }
    } catch (e) {
      debugPrint('Sync cek-kuota error: $e');
    }

    // Fallback: cari dari SQLite
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        'cached_petani',
        where: 'nik = ? OR nik LIKE ?',
        whereArgs: [queryNik, '%$queryNik%'],
        limit: 1,
      );

      if (rows.isNotEmpty && mounted) {
        final r = rows.first;
        setState(() {
          _namaPetani = r['nama'] as String;
          _nik = r['nik'] as String;
          _namaPoktan = r['poktan_nama'] as String;
          _desa = r['desa'] as String;
          _luasHa = (r['luas_lahan'] as num?)?.toDouble() ?? 1.0;
          _calculateDefaultQuotas(_luasHa);
          _dataSourceInfo = '📁 Data Offline Tersimpan di Memori Smartphone (SQLite)';
          _isLoading = false;
        });
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isLoading = false;
        _dataSourceInfo = 'Mode Offline: Kuota dihitung berdasarkan luas lahan ($luasHaStr Ha)';
      });
    }
  }

  String get luasHaStr => _luasHa > 0 ? _luasHa.toStringAsFixed(2) : '1.25';

  void _showFarmerPickerModal() {
    final searchCtrl = TextEditingController();
    List<Map<String, dynamic>> filtered = List.from(_availableFarmers);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            top: 20,
            left: 20,
            right: 20,
          ),
          child: SizedBox(
            height: 480,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Pilih Petani Terdaftar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Ketik nama atau 16 digit NIK...',
                    prefixIcon: const Icon(Icons.search, color: AppColors.primary),
                    filled: true,
                    fillColor: AppColors.background,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    isDense: true,
                  ),
                  onChanged: (val) {
                    final q = val.toLowerCase().trim();
                    setModalState(() {
                      filtered = _availableFarmers.where((p) {
                        final n = (p['nama'] ?? '').toString().toLowerCase();
                        final k = (p['nik'] ?? '').toString();
                        return n.contains(q) || k.contains(q);
                      }).toList();
                    });
                  },
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: filtered.isEmpty
                      ? const Center(
                          child: Text('Tidak ada petani yang cocok.', style: TextStyle(color: AppColors.textMuted)),
                        )
                      : ListView.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (ctx, idx) {
                            final p = filtered[idx];
                            final isSelected = p['nik'] == _nik;
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: isSelected ? AppColors.primary : AppColors.primarySurface,
                                child: Icon(Icons.person, color: isSelected ? Colors.white : AppColors.primaryDark),
                              ),
                              title: Text(p['nama'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                              subtitle: Text(
                                'NIK: ${p['nik']} • ${p['poktan_nama']} (${p['desa']})',
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                              ),
                              trailing: isSelected ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
                              onTap: () {
                                Navigator.pop(ctx);
                                setState(() {
                                  _nik = p['nik']?.toString() ?? '';
                                  _namaPetani = p['nama']?.toString() ?? '';
                                  _namaPoktan = p['poktan_nama']?.toString() ?? '';
                                  _desa = p['desa']?.toString() ?? '';
                                  _luasHa = (p['luas_lahan'] as num?)?.toDouble() ?? 1.0;
                                  _calculateDefaultQuotas(_luasHa);
                                });
                                _fetchRealDataFromServer(_nik);
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;
    final isPetaniUser = user?.role == UserRole.petani;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Kartu Tani Digital e-RDKK', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.people_outline),
            tooltip: 'Ganti Petani',
            onPressed: _showFarmerPickerModal,
          ),
          IconButton(
            icon: _isLoading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Icon(Icons.refresh),
            tooltip: 'Segarkan dari Server',
            onPressed: () => _fetchRealDataFromServer(_nik),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Status Sumber Data (Neon / SQLite)
            if (_dataSourceInfo != null)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.primaryBorder),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_done_outlined, size: 16, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _dataSourceInfo!,
                        style: const TextStyle(fontSize: 11, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),

            // Selector Petani untuk Petugas (Admin/PPL/Kios/Poktan)
            if (!isPetaniUser)
              InkWell(
                onTap: _showFarmerPickerModal,
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.switch_account_outlined, color: AppColors.primary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Petani yang Ditampilkan:', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                            Text(
                              '$_namaPetani (NIK: $_nik)',
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textMain),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const Text('Ganti', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 12)),
                      const Icon(Icons.arrow_forward_ios, size: 12, color: AppColors.primary),
                    ],
                  ),
                ),
              ),

            // 1. KARTU TANI DIGITAL (Desain Fisik Resmi Kemenpan / BPP Lembeyan)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF064E3B), Color(0xFF047857), Color(0xFF059669)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33064E3B),
                    blurRadius: 16,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'KARTU TANI DIGITAL',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.2,
                            ),
                          ),
                          Text(
                            'BPP Kecamatan Lembeyan - Kab. Magetan',
                            style: TextStyle(color: Colors.white70, fontSize: 10),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(50),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Text(
                          'e-RDKK 2026',
                          style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _namaPetani.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'NIK: $_nik',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$_namaPoktan • Desa $_desa',
                              style: const TextStyle(color: Colors.white70, fontSize: 11),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Luas Sawah Terdaftar: $luasHaStr Ha',
                              style: const TextStyle(color: Color(0xFFA7F3D0), fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: const [
                            BoxShadow(color: Color(0x1F000000), blurRadius: 6, offset: Offset(0, 3)),
                          ],
                        ),
                        child: QrImageView(
                          data: 'https://sgp-lembeyan.magetan.go.id/cek-kuota?q=$_nik',
                          version: QrVersions.auto,
                          size: 72.0,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 2. STATUS SISA KUOTA PUPUK SUBSIDI (e-RDKK MT 1 / MT 2 / MT 3)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Alokasi Kuota Pupuk Subsidi 2026',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textMain),
                ),
                Text(
                  'Luas: $luasHaStr Ha',
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 10),

            Row(
              children: [
                _buildQuotaCard('PUPUK UREA', _sisaUrea, _jatahUrea, AppColors.primary),
                const SizedBox(width: 8),
                _buildQuotaCard('NPK PHONSKA', _sisaNpk, _jatahNpk, AppColors.accentAmber),
                const SizedBox(width: 8),
                _buildQuotaCard('ORGANIK', _sisaOrganik, _jatahOrganik, AppColors.accentBlue),
              ],
            ),

            const SizedBox(height: 20),

            // 3. RIWAYAT PENEBUSAN PUPUK
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.history, color: AppColors.primary, size: 18),
                      SizedBox(width: 8),
                      Text('Riwayat Penebusan di Kios Resmi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_riwayatTebus.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(10)),
                      child: const Center(
                        child: Text(
                          'Belum ada transaksi penebusan pupuk musim ini. Kuota masih utuh dan siap ditebus di kios resmi.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                        ),
                      ),
                    )
                  else
                    ..._riwayatTebus.map((r) => Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(r['nomorNota'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                  Text('${r['kios']} • ${r['tanggal']}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                ],
                              ),
                              Text(
                                'U: ${r['urea']}kg | N: ${r['npk']}kg',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primaryDark),
                              ),
                            ],
                          ),
                        )),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // 4. TOMBOL PETUNJUK & SCAN
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryDark,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Kartu Tani atas nama $_namaPetani siap diverifikasi petugas KPL CV. Bumi Subur.'),
                      backgroundColor: AppColors.primary,
                    ),
                  );
                },
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(
                  isPetaniUser ? 'Tunjukkan QR Ini ke Petugas Kios' : 'Verifikasi Penebusan di Kios',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),

            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildQuotaCard(String label, double sisa, double total, Color color) {
    final percent = total > 0 ? (sisa / total).clamp(0.0, 1.0) : 0.0;

    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(color: Color(0x0D000000), blurRadius: 4, offset: Offset(0, 2)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: color),
            ),
            const SizedBox(height: 6),
            Text(
              '${sisa.toStringAsFixed(0)} Kg',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textMain),
            ),
            const SizedBox(height: 2),
            Text(
              'Jatah: ${total.toStringAsFixed(0)} Kg',
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: percent,
              backgroundColor: color.withOpacity(0.15),
              valueColor: AlwaysStoppedAnimation<Color>(color),
              minHeight: 4,
              borderRadius: BorderRadius.circular(4),
            ),
          ],
        ),
      ),
    );
  }
}
