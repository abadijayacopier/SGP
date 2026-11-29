import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/services/auth_session_service.dart';

/// Kartu Tani Digital & Cek Kuota Pupuk e-RDKK
/// 100% Real-Time Sinkron dengan Neon PostgreSQL (/api/cek-kuota & /api/petani) — TANPA DATA DUMMY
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
  String _nomorKartu = '';
  String _namaPetani = '';
  String _nik = '';
  String _namaPoktan = '';
  String _ketuaPoktan = '';
  String _desa = '';
  String _alamat = '';
  String _statusVerifikasi = '';
  double _luasHa = 0.0;

  double _jatahUrea = 0.0;
  double _sisaUrea = 0.0;
  double _jatahNpk = 0.0;
  double _sisaNpk = 0.0;
  double _jatahOrganik = 0.0;
  double _sisaOrganik = 0.0;

  bool _isLoading = true;
  bool _hasLoadedData = false;
  String? _errorMessage;
  String? _dataSourceInfo;

  List<Map<String, dynamic>> _alokasiDetail = [];
  List<Map<String, dynamic>> _lahanList = [];
  List<Map<String, dynamic>> _riwayatTebus = [];
  List<Map<String, dynamic>> _availableFarmers = [];

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final user = AuthSessionService.instance.currentUser;
    final isPetaniUser = user?.role == UserRole.petani;

    // 1. Jika bukan petani (Admin/PPL/Poktan/Kios), siapkan daftar petani real dari Neon
    if (!isPetaniUser) {
      await _loadAvailableFarmers();
    }

    // 2. Tentukan NIK awal yang akan dimuat secara real-time dari Neon
    String targetNik = '';
    if (widget.farmerData != null) {
      targetNik = widget.farmerData!['nik']?.toString() ?? '';
    } else if (widget.initialNik != null && widget.initialNik!.isNotEmpty) {
      targetNik = widget.initialNik!;
    } else if (isPetaniUser && user?.nik != null && user!.nik!.isNotEmpty) {
      targetNik = user.nik!;
    } else if (_availableFarmers.isNotEmpty) {
      targetNik = _availableFarmers.first['nik']?.toString() ?? '';
    }

    if (targetNik.isNotEmpty) {
      await _fetchRealDataFromNeon(targetNik);
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _hasLoadedData = false;
          _errorMessage = 'Belum ada data petani tersinkronisasi. Pastikan perangkat terhubung ke internet untuk menarik data dari Neon PostgreSQL.';
        });
      }
    }
  }

  Future<void> _loadAvailableFarmers() async {
    // Coba tarik langsung dari Neon /api/petani
    try {
      final res = await ApiClient.instance.get('/petani');
      if (res.statusCode == 200) {
        final dynamic raw = res.data;
        List<dynamic> items = [];
        if (raw is List) {
          items = raw;
        } else if (raw is Map && raw['data'] is List) {
          items = raw['data'];
        }
        if (items.isNotEmpty && mounted) {
          setState(() {
            _availableFarmers = items.map((e) {
              final map = Map<String, dynamic>.from(e as Map);
              final poktan = map['poktan'] as Map<String, dynamic>?;
              return {
                'id': map['id']?.toString() ?? '',
                'nik': map['nik']?.toString() ?? '',
                'nama': map['nama']?.toString() ?? '',
                'desa': map['desa']?.toString() ?? '',
                'poktan_nama': poktan?['nama']?.toString() ?? '-',
                'luas_lahan': (map['totalLuasLahan'] as num?)?.toDouble() ?? 0.0,
              };
            }).toList();
          });
          return;
        }
      }
    } catch (_) {}

    // Fallback: ambil dari cache SQLite (hasil sync Neon sebelumnya)
    try {
      final db = await AppDatabase.instance.database;
      final list = await db.query('cached_petani', orderBy: 'nama ASC');
      if (mounted) {
        setState(() {
          _availableFarmers = list.map((e) => Map<String, dynamic>.from(e)).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _fetchRealDataFromNeon(String queryNik) async {
    if (queryNik.isEmpty) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await ApiClient.instance.get('/cek-kuota', queryParameters: {'q': queryNik});
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final data = res.data as Map<String, dynamic>;
        final verifiedDoc = data['verifiedDocument'] as Map<String, dynamic>?;
        final petani = data['petani'] as Map<String, dynamic>?;

        if (petani != null) {
          final poktan = petani['poktan'] as Map<String, dynamic>?;
          final alokasiList = (petani['alokasiPupuk'] as List?) ?? [];
          final lahanRaw = (petani['lahan'] as List?) ?? [];
          final penyaluranList = (petani['penyaluranPupuk'] as List?) ?? [];

          double jatahUrea = 0.0;
          double sisaUrea = 0.0;
          double jatahNpk = 0.0;
          double sisaNpk = 0.0;
          double jatahOrganik = 0.0;
          double sisaOrganik = 0.0;
          double totalLuasTanamAlokasi = 0.0;

          final List<Map<String, dynamic>> parsedAlokasi = [];
          for (final item in alokasiList) {
            final a = Map<String, dynamic>.from(item as Map);
            final jU = (a['jatahUreaKg'] as num?)?.toDouble() ?? 0.0;
            final sU = (a['sisaUreaKg'] as num?)?.toDouble() ?? jU;
            final jN = (a['jatahNpkKg'] as num?)?.toDouble() ?? 0.0;
            final sN = (a['sisaNpkKg'] as num?)?.toDouble() ?? jN;
            final jO = (a['jatahOrganikKg'] as num?)?.toDouble() ?? 0.0;
            final sO = (a['sisaOrganikKg'] as num?)?.toDouble() ?? jO;
            final lT = (a['luasTanamHa'] as num?)?.toDouble() ?? 0.0;

            jatahUrea += jU;
            sisaUrea += sU;
            jatahNpk += jN;
            sisaNpk += sN;
            jatahOrganik += jO;
            sisaOrganik += sO;
            totalLuasTanamAlokasi += lT;

            parsedAlokasi.add({
              'tahun': a['tahun'] ?? 2026,
              'musimTanam': a['musimTanam']?.toString() ?? 'MT 1',
              'komoditas': a['komoditas']?.toString() ?? 'Padi',
              'luasTanamHa': lT,
              'jatahUreaKg': jU,
              'sisaUreaKg': sU,
              'jatahNpkKg': jN,
              'sisaNpkKg': sN,
              'jatahOrganikKg': jO,
              'sisaOrganikKg': sO,
              'status': a['status']?.toString() ?? 'AKTIF',
            });
          }

          final List<Map<String, dynamic>> parsedLahan = lahanRaw.map((e) {
            final l = Map<String, dynamic>.from(e as Map);
            return {
              'kodeLahan': l['kodeLahan']?.toString() ?? '-',
              'namaLahan': l['namaLahan']?.toString() ?? 'Lahan Sawah',
              'komoditas': l['komoditas']?.toString() ?? 'Padi',
              'luasHa': (l['luasHa'] as num?)?.toDouble() ?? 0.0,
              'luasM2': (l['luasM2'] as num?)?.toDouble() ?? 0.0,
              'statusIrigasi': l['statusIrigasi']?.toString() ?? '-',
              'batasUtara': l['batasUtara']?.toString() ?? '-',
              'batasSelatan': l['batasSelatan']?.toString() ?? '-',
              'batasTimur': l['batasTimur']?.toString() ?? '-',
              'batasBarat': l['batasBarat']?.toString() ?? '-',
            };
          }).toList();

          final List<Map<String, dynamic>> parsedPenyaluran = penyaluranList.map((e) {
            final p = Map<String, dynamic>.from(e as Map);
            return {
              'nomorNota': p['nomorNota']?.toString() ?? '-',
              'tanggal': _formatTanggal(p['tanggalPenyaluran']?.toString() ?? p['createdAt']?.toString() ?? ''),
              'kios': p['namaKios']?.toString() ?? '-',
              'urea': (p['jumlahUreaKg'] as num?)?.toDouble() ?? 0.0,
              'npk': (p['jumlahNpkKg'] as num?)?.toDouble() ?? 0.0,
              'organik': (p['jumlahOrganikKg'] as num?)?.toDouble() ?? 0.0,
              'totalBiayaRp': (p['totalBiayaRp'] as num?)?.toDouble() ?? 0.0,
              'status': p['status']?.toString() ?? 'SELESAI',
            };
          }).toList();

          final double rawLuas = (petani['totalLuasLahan'] as num?)?.toDouble() ?? 0.0;
          final double effectiveLuas = rawLuas > 0 ? rawLuas : totalLuasTanamAlokasi;

          if (mounted) {
            setState(() {
              _nomorKartu = verifiedDoc?['nomor']?.toString() ?? 'KT-LMB-${queryNik.substring(queryNik.length > 6 ? queryNik.length - 6 : 0)}';
              _namaPetani = petani['nama']?.toString() ?? '-';
              _nik = petani['nik']?.toString() ?? queryNik;
              _namaPoktan = poktan?['nama']?.toString() ?? '-';
              _ketuaPoktan = poktan?['ketua']?.toString() ?? '';
              _desa = petani['desa']?.toString() ?? '-';
              _alamat = petani['alamat']?.toString() ?? '';
              _statusVerifikasi = petani['statusVerifikasi']?.toString() ?? 'TERVERIFIKASI';
              _luasHa = effectiveLuas;

              _jatahUrea = jatahUrea;
              _sisaUrea = sisaUrea;
              _jatahNpk = jatahNpk;
              _sisaNpk = sisaNpk;
              _jatahOrganik = jatahOrganik;
              _sisaOrganik = sisaOrganik;

              _alokasiDetail = parsedAlokasi;
              _lahanList = parsedLahan;
              _riwayatTebus = parsedPenyaluran;
              _hasLoadedData = true;
              _dataSourceInfo = 'Terhubung Real-Time • Neon PostgreSQL (bpplembeyan.vercel.app)';
              _isLoading = false;
            });
            return;
          }
        }
      }
    } catch (e) {
      debugPrint('Fetch real Kartu Tani from Neon failed: $e');
    }

    // Fallback offline murni dari cache SQLite (hanya identitas hasil sinkronisasi, tanpa angka kuota palsu)
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        'cached_petani',
        where: 'nik = ?',
        whereArgs: [queryNik],
        limit: 1,
      );
      if (rows.isNotEmpty && mounted) {
        final r = rows.first;
        setState(() {
          _nomorKartu = 'OFFLINE-CACHE';
          _namaPetani = r['nama']?.toString() ?? '-';
          _nik = r['nik']?.toString() ?? queryNik;
          _namaPoktan = r['poktan_nama']?.toString() ?? '-';
          _desa = r['desa']?.toString() ?? '-';
          _luasHa = (r['luas_lahan'] as num?)?.toDouble() ?? 0.0;
          _jatahUrea = 0;
          _sisaUrea = 0;
          _jatahNpk = 0;
          _sisaNpk = 0;
          _jatahOrganik = 0;
          _sisaOrganik = 0;
          _alokasiDetail = [];
          _lahanList = [];
          _riwayatTebus = [];
          _hasLoadedData = true;
          _dataSourceInfo = 'Mode Offline • Hubungkan internet untuk memuat kuota pupuk terbaru dari Neon';
          _isLoading = false;
        });
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isLoading = false;
        _hasLoadedData = false;
        _errorMessage = 'Gagal mengambil data Kartu Tani ($queryNik) dari server Neon. Periksa koneksi internet lalu tekan Muat Ulang.';
      });
    }
  }

  String _formatTanggal(String iso) {
    if (iso.isEmpty) return '-';
    try {
      final dt = DateTime.parse(iso).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
    } catch (_) {
      return iso.length >= 10 ? iso.substring(0, 10) : iso;
    }
  }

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
            height: 500,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Pilih Petani Neon (${_availableFarmers.length})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Cari nama petani atau 16 digit NIK...',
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
                        final d = (p['desa'] ?? '').toString().toLowerCase();
                        return n.contains(q) || k.contains(q) || d.contains(q);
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
                                final nextNik = p['nik']?.toString() ?? '';
                                if (nextNik.isNotEmpty) {
                                  _fetchRealDataFromNeon(nextNik);
                                }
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
          if (!isPetaniUser)
            IconButton(
              icon: const Icon(Icons.people_outline),
              tooltip: 'Pilih Petani',
              onPressed: _availableFarmers.isEmpty ? null : _showFarmerPickerModal,
            ),
          IconButton(
            icon: _isLoading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : const Icon(Icons.refresh),
            tooltip: 'Segarkan dari Neon',
            onPressed: _nik.isNotEmpty ? () => _fetchRealDataFromNeon(_nik) : _bootstrap,
          ),
        ],
      ),
      body: _isLoading && !_hasLoadedData
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primary),
                  SizedBox(height: 12),
                  Text('Memuat data real Kartu Tani dari Neon...', style: TextStyle(color: AppColors.textMuted, fontSize: 13)),
                ],
              ),
            )
          : !_hasLoadedData
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 52, color: AppColors.textMuted),
                        const SizedBox(height: 12),
                        Text(
                          _errorMessage ?? 'Data Kartu Tani belum tersedia.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _bootstrap,
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                          icon: const Icon(Icons.refresh),
                          label: const Text('Muat Ulang dari Neon'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: () => _fetchRealDataFromNeon(_nik),
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Badge Status Sumber Data Real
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
                                Icon(
                                  _dataSourceInfo!.contains('Real-Time') ? Icons.verified_outlined : Icons.wifi_off,
                                  size: 16,
                                  color: _dataSourceInfo!.contains('Real-Time') ? AppColors.primary : AppColors.accentAmber,
                                ),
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

                        // Pemilih Petani Khusus Petugas (Admin/PPL/Poktan/Kios)
                        if (!isPetaniUser && _availableFarmers.isNotEmpty)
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
                                        const Text('Petani Ditampilkan (Database Neon):', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                        Text(
                                          '$_namaPetani • $_nik',
                                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textMain),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Text('Ganti', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 12)),
                                  const SizedBox(width: 4),
                                  const Icon(Icons.arrow_forward_ios, size: 12, color: AppColors.primary),
                                ],
                              ),
                            ),
                          ),

                        // 1. KARTU TANI DIGITAL RESMI (Real Data Neon)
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
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'KARTU TANI DIGITAL',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.2,
                                        ),
                                      ),
                                      Text(
                                        _nomorKartu.isNotEmpty ? 'No: $_nomorKartu' : 'BPP Kecamatan Lembeyan',
                                        style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontFamily: 'monospace'),
                                      ),
                                    ],
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withAlpha(50),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      _statusVerifikasi.isNotEmpty ? _statusVerifikasi : 'AKTIF',
                                      style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 20),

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
                                            letterSpacing: 0.4,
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
                                          'Poktan $_namaPoktan • Desa $_desa',
                                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                                        ),
                                        if (_alamat.isNotEmpty) ...[
                                          const SizedBox(height: 2),
                                          Text(
                                            'Alamat: $_alamat${_ketuaPoktan.isNotEmpty ? ' • Ketua: $_ketuaPoktan' : ''}',
                                            style: const TextStyle(color: Colors.white60, fontSize: 10),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                        const SizedBox(height: 4),
                                        Text(
                                          'Luas Terdaftar: ${_luasHa.toStringAsFixed(2)} Ha',
                                          style: const TextStyle(color: Color(0xFFA7F3D0), fontSize: 11.5, fontWeight: FontWeight.bold),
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
                                      data: 'https://bpplembeyan.vercel.app/cek-kuota?q=$_nik',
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

                        // 2. SISA KUOTA PUPUK SUBSIDI REAL (DARI NEON alokasiPupuk)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Alokasi Kuota Pupuk Bersubsidi',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textMain),
                            ),
                            Text(
                              _alokasiDetail.isNotEmpty
                                  ? '${_alokasiDetail.first['musimTanam']} ${_alokasiDetail.first['tahun']}'
                                  : 'e-RDKK 2026',
                              style: const TextStyle(fontSize: 12, color: AppColors.primaryDark, fontWeight: FontWeight.bold),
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

                        // Detail per Musim Tanam dari Neon
                        if (_alokasiDetail.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          ..._alokasiDetail.map((a) => Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: AppColors.primarySurface,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        '${a['musimTanam']} ${a['tahun']}',
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Komoditas: ${a['komoditas']} • Luas Tanam: ${(a['luasTanamHa'] as num).toStringAsFixed(2)} Ha',
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textMain),
                                          ),
                                          Text(
                                            'Urea: ${(a['sisaUreaKg'] as num).toStringAsFixed(0)}/${(a['jatahUreaKg'] as num).toStringAsFixed(0)} kg • NPK: ${(a['sisaNpkKg'] as num).toStringAsFixed(0)}/${(a['jatahNpkKg'] as num).toStringAsFixed(0)} kg • Org: ${(a['sisaOrganikKg'] as num).toStringAsFixed(0)}/${(a['jatahOrganikKg'] as num).toStringAsFixed(0)} kg',
                                            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              )),
                        ],

                        const SizedBox(height: 18),

                        // 3. DAFTAR PETAK LAHAN TERPETAKAN REAL (DARI NEON lahan[])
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
                              Row(
                                children: [
                                  const Icon(Icons.layers_outlined, color: AppColors.primary, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Petak Lahan Spasial Terdaftar (${_lahanList.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (_lahanList.isEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(10)),
                                  child: const Text(
                                    'Belum ada poligon petak sawah terpetakan untuk petani ini di database GIS.',
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                )
                              else
                                ..._lahanList.map((l) => Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: AppColors.background,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  '${l['namaLahan']} (${l['kodeLahan']})',
                                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.textMain),
                                                ),
                                              ),
                                              Text(
                                                '${(l['luasHa'] as num).toStringAsFixed(2)} Ha',
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primaryDark),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            'Komoditas: ${l['komoditas']} • ${(l['luasM2'] as num).toStringAsFixed(0)} m² • ${l['statusIrigasi']}',
                                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Batas U: ${l['batasUtara']} | S: ${l['batasSelatan']} | T: ${l['batasTimur']} | B: ${l['batasBarat']}',
                                            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                    )),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        // 4. RIWAYAT PENEBUSAN PUPUK REAL (DARI NEON penyaluranPupuk[])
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
                              Row(
                                children: [
                                  const Icon(Icons.receipt_long_outlined, color: AppColors.primary, size: 18),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Riwayat Penebusan di Kios (${_riwayatTebus.length})',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              if (_riwayatTebus.isEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(10)),
                                  child: const Text(
                                    'Belum ada transaksi penebusan pupuk tercatat untuk petani ini di database Neon.',
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                )
                              else
                                ..._riwayatTebus.map((r) => Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(r['nomorNota'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                                Text('${r['kios']} • ${r['tanggal']}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                              ],
                                            ),
                                          ),
                                          Text(
                                            'U: ${(r['urea'] as num).toStringAsFixed(0)}kg | N: ${(r['npk'] as num).toStringAsFixed(0)}kg',
                                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primaryDark),
                                          ),
                                        ],
                                      ),
                                    )),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),
                      ],
                    ),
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
              backgroundColor: color.withAlpha(38),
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
