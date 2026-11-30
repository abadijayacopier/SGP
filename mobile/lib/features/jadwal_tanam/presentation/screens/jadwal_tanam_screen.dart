import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/database/app_database.dart';
import '../../../../core/services/auth_session_service.dart';

/// Buku Catatan & Jadwal Tanam Petani (Pembenihan, Tanam, Pemupukan, Semprot Hama/Wereng & Riwayat Panen)
/// 100% Real-Time Sinkron dengan Neon PostgreSQL (/api/jadwal-tanam) + Cache Offline SQLite
class JadwalTanamScreen extends StatefulWidget {
  final String? initialPetaniId;
  final String? initialPetaniNik;
  final String? initialPetaniName;
  final String? initialDesa;
  final String? initialPoktan;
  final double? initialLuasHa;

  const JadwalTanamScreen({
    super.key,
    this.initialPetaniId,
    this.initialPetaniNik,
    this.initialPetaniName,
    this.initialDesa,
    this.initialPoktan,
    this.initialLuasHa,
  });

  @override
  State<JadwalTanamScreen> createState() => _JadwalTanamScreenState();
}

class _JadwalTanamScreenState extends State<JadwalTanamScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;

  bool _isLoading = true;
  bool _isOfflineData = false;
  String? _errorMessage;

  // Petani yang sedang dipilih / login
  String _petaniId = '';
  String _petaniNik = '';
  String _petaniNama = '';
  String _petaniDesa = '';
  String _petaniPoktan = '';
  double _petaniLuasHa = 0.0;

  List<Map<String, dynamic>> _availableFarmers = [];
  List<Map<String, dynamic>> _allJadwal = [];

  static const List<String> _komoditasOptions = [
    'Padi',
    'Jagung',
    'Tebu',
    'Kedelai',
    'Bawang Merah',
    'Tembakau',
    'Hortikultura',
  ];

  static const List<Map<String, dynamic>> _kategoriKegiatan = [
    {'code': 'PEMBENIHAN', 'label': 'Pembenihan / Sebar Benih', 'icon': Icons.spa_outlined, 'color': Color(0xFF16A34A)},
    {'code': 'OLAH_LAHAN', 'label': 'Olah Lahan / Traktor', 'icon': Icons.agriculture_outlined, 'color': Color(0xFF475569)},
    {'code': 'TANAM', 'label': 'Tanam / Tandur', 'icon': Icons.grass, 'color': Color(0xFF047857)},
    {'code': 'PEMUPUKAN', 'label': 'Pemupukan', 'icon': Icons.science_outlined, 'color': Color(0xFF0284C7)},
    {'code': 'PENYEMPROTAN', 'label': 'Semprot Hama / Wereng / OPT', 'icon': Icons.bug_report_outlined, 'color': Color(0xFFE11D48)},
    {'code': 'PENGAIRAN', 'label': 'Pengairan / Irigasi', 'icon': Icons.water_drop_outlined, 'color': Color(0xFF0EA5E9)},
    {'code': 'PANEN', 'label': 'Panen', 'icon': Icons.emoji_events_outlined, 'color': Color(0xFFD97706)},
    {'code': 'LAINNYA', 'label': 'Catatan Lainnya', 'icon': Icons.note_alt_outlined, 'color': Color(0xFF64748B)},
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _bootstrap();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final user = AuthSessionService.instance.currentUser;
    final isPetaniUser = user?.role == UserRole.petani;

    if (!isPetaniUser) {
      await _loadAvailableFarmers();
    }

    if (widget.initialPetaniName != null && widget.initialPetaniName!.isNotEmpty) {
      _petaniId = widget.initialPetaniId ?? widget.initialPetaniNik ?? '';
      _petaniNik = widget.initialPetaniNik ?? '';
      _petaniNama = widget.initialPetaniName!;
      _petaniDesa = widget.initialDesa ?? '';
      _petaniPoktan = widget.initialPoktan ?? '';
      _petaniLuasHa = widget.initialLuasHa ?? 0.0;
    } else if (isPetaniUser && user != null) {
      _petaniId = user.id;
      _petaniNik = user.nik ?? '';
      _petaniNama = user.name;
      _petaniDesa = user.desa ?? '';
      _petaniPoktan = user.poktanName ?? '';
      _petaniLuasHa = user.totalLuasLahan ?? 0.0;
    } else if (_availableFarmers.isNotEmpty) {
      final f = _availableFarmers.first;
      _petaniId = f['id']?.toString() ?? '';
      _petaniNik = f['nik']?.toString() ?? '';
      _petaniNama = f['nama']?.toString() ?? '';
      _petaniDesa = f['desa']?.toString() ?? '';
      _petaniPoktan = f['poktan_nama']?.toString() ?? '';
      _petaniLuasHa = (f['luas_lahan'] as num?)?.toDouble() ?? 0.0;
    }

    if (_petaniId.isNotEmpty || _petaniNik.isNotEmpty) {
      await _fetchJadwal();
    } else {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Belum ada data petani tersinkronisasi. Pastikan koneksi internet aktif.';
        });
      }
    }
  }

  Future<void> _loadAvailableFarmers() async {
    try {
      final res = await ApiClient.instance.get('/petani');
      if (res.statusCode == 200) {
        final raw = res.data;
        final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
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

  Future<void> _fetchJadwal() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    final cacheKey = _petaniNik.isNotEmpty ? _petaniNik : _petaniId;
    final db = await AppDatabase.instance.database;

    try {
      final params = <String, dynamic>{};
      if (_petaniId.isNotEmpty) {
        params['petaniId'] = _petaniId;
      } else if (_petaniNik.isNotEmpty) {
        params['nik'] = _petaniNik;
      }

      final res = await ApiClient.instance.get('/jadwal-tanam', queryParameters: params);
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final rawList = (res.data['data'] as List?) ?? [];
        final parsed = rawList.map((e) => Map<String, dynamic>.from(e as Map)).toList();

        // Simpan cache offline ke SQLite
        await db.insert(
          'cached_jadwal_tanam',
          {
            'petani_key': cacheKey,
            'payload_json': jsonEncode(parsed),
            'updated_at': DateTime.now().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );

        if (mounted) {
          setState(() {
            _allJadwal = parsed;
            _isOfflineData = false;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (e) {
      debugPrint('Fetch jadwal-tanam Neon error: $e');
    }

    // Fallback ke cache offline SQLite
    try {
      final rows = await db.query('cached_jadwal_tanam', where: 'petani_key = ?', whereArgs: [cacheKey], limit: 1);
      if (rows.isNotEmpty) {
        final decoded = jsonDecode(rows.first['payload_json'] as String) as List;
        if (mounted) {
          setState(() {
            _allJadwal = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
            _isOfflineData = true;
            _isLoading = false;
          });
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _allJadwal = [];
        _isOfflineData = true;
        _isLoading = false;
        _errorMessage = 'Tidak dapat terhubung ke server Neon PostgreSQL. Periksa internet lalu segarkan.';
      });
    }
  }

  String _toIsoDate(DateTime dt) {
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  String _formatIndoDate(String? iso) {
    if (iso == null || iso.trim().isEmpty) return '-';
    try {
      final dt = DateTime.parse(iso);
      const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
      return '${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) {
      return iso;
    }
  }

  String _computeHstLabel(String? tanggalTanamIso) {
    if (tanggalTanamIso == null || tanggalTanamIso.isEmpty) return 'Tahap Pembenihan';
    try {
      final tanam = DateTime.parse(tanggalTanamIso);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final tDay = DateTime(tanam.year, tanam.month, tanam.day);
      final diff = today.difference(tDay).inDays;
      if (diff < 0) return 'Tanam ${diff.abs()} hari lagi';
      if (diff == 0) return 'Hari Tanam (0 HST)';
      return 'Umur $diff HST';
    } catch (_) {
      return '';
    }
  }

  Map<String, dynamic> _kategoriMeta(String code) {
    return _kategoriKegiatan.firstWhere(
      (k) => k['code'] == code.toUpperCase(),
      orElse: () => _kategoriKegiatan.last,
    );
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
                    Text('Pilih Petani (${_availableFarmers.length})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Cari nama petani, NIK, atau desa...',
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
                  child: ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, idx) {
                      final p = filtered[idx];
                      final isSelected = p['id'] == _petaniId;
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
                            _petaniId = p['id']?.toString() ?? '';
                            _petaniNik = p['nik']?.toString() ?? '';
                            _petaniNama = p['nama']?.toString() ?? '';
                            _petaniDesa = p['desa']?.toString() ?? '';
                            _petaniPoktan = p['poktan_nama']?.toString() ?? '';
                            _petaniLuasHa = (p['luas_lahan'] as num?)?.toDouble() ?? 0.0;
                          });
                          _fetchJadwal();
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

  /// Modal Form: Mulai Catatan Musim Tanam Baru untuk Petani (+ Auto-Hitung Jadwal Pembenihan, Tanam, Pupuk I, Pupuk II, Semprot Wereng, Panen)
  void _showCreateJadwalModal() {
    if (_petaniNama.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih petani terlebih dahulu.'), backgroundColor: AppColors.danger),
      );
      return;
    }

    String komoditas = 'Padi';
    String musimTanam = 'MT 1';
    final varietasCtrl = TextEditingController();
    final namaLahanCtrl = TextEditingController();
    final luasCtrl = TextEditingController(text: _petaniLuasHa > 0 ? _petaniLuasHa.toStringAsFixed(2) : '');
    final catatanCtrl = TextEditingController();

    DateTime tglSebar = DateTime.now();
    DateTime tglTanam = tglSebar.add(const Duration(days: 21));
    DateTime tglPupuk1 = tglTanam.add(const Duration(days: 10));
    DateTime tglPupuk2 = tglTanam.add(const Duration(days: 25));
    DateTime tglSemprot = tglTanam.add(const Duration(days: 18));
    DateTime tglPanen = tglTanam.add(const Duration(days: 105));
    bool autoSertakanSemprotWereng = true;
    bool isSaving = false;

    void recalcDatesFromSebar(DateTime base, String kom) {
      tglSebar = base;
      if (kom == 'Padi') {
        tglTanam = base.add(const Duration(days: 21));
        tglPupuk1 = tglTanam.add(const Duration(days: 10));
        tglPupuk2 = tglTanam.add(const Duration(days: 25));
        tglSemprot = tglTanam.add(const Duration(days: 18));
        tglPanen = tglTanam.add(const Duration(days: 105));
      } else if (kom == 'Jagung') {
        tglTanam = base;
        tglPupuk1 = tglTanam.add(const Duration(days: 14));
        tglPupuk2 = tglTanam.add(const Duration(days: 35));
        tglSemprot = tglTanam.add(const Duration(days: 21));
        tglPanen = tglTanam.add(const Duration(days: 95));
      } else if (kom == 'Tebu') {
        tglTanam = base;
        tglPupuk1 = tglTanam.add(const Duration(days: 21));
        tglPupuk2 = tglTanam.add(const Duration(days: 60));
        tglSemprot = tglTanam.add(const Duration(days: 30));
        tglPanen = tglTanam.add(const Duration(days: 330));
      } else {
        tglTanam = base.add(const Duration(days: 7));
        tglPupuk1 = tglTanam.add(const Duration(days: 12));
        tglPupuk2 = tglTanam.add(const Duration(days: 28));
        tglSemprot = tglTanam.add(const Duration(days: 16));
        tglPanen = tglTanam.add(const Duration(days: 80));
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> pickDate(DateTime current, ValueChanged<DateTime> onPicked) async {
            final picked = await showDatePicker(
              context: ctx,
              initialDate: current,
              firstDate: DateTime(2024),
              lastDate: DateTime(2030),
            );
            if (picked != null) {
              setSheetState(() => onPicked(picked));
            }
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              top: 20,
              left: 20,
              right: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Catat Jadwal Tanam Baru', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold)),
                            Text('Petani: $_petaniNama ($_petaniDesa)', style: const TextStyle(fontSize: 12, color: AppColors.primaryDark, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                      IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const Divider(height: 20),

                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: komoditas,
                          decoration: const InputDecoration(labelText: 'Komoditas', border: OutlineInputBorder(), isDense: true),
                          items: _komoditasOptions.map((k) => DropdownMenuItem(value: k, child: Text(k, style: const TextStyle(fontSize: 13)))).toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setSheetState(() {
                                komoditas = v;
                                recalcDatesFromSebar(tglSebar, komoditas);
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: musimTanam,
                          decoration: const InputDecoration(labelText: 'Musim Tanam', border: OutlineInputBorder(), isDense: true),
                          items: const ['MT 1', 'MT 2', 'MT 3'].map((m) => DropdownMenuItem(value: m, child: Text(m, style: const TextStyle(fontSize: 13)))).toList(),
                          onChanged: (v) => setSheetState(() => musimTanam = v ?? 'MT 1'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: varietasCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Varietas / Benih (Opsional)',
                            hintText: 'Misal: Inpari 32 / Bisi 18',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: luasCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Luas (Ha)',
                            hintText: '0.25',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  TextField(
                    controller: namaLahanCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Petak / Lokasi Sawah (Opsional)',
                      hintText: 'Misal: Sawah Klampisireng',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),

                  const SizedBox(height: 14),
                  const Text(
                    'Rencana Jadwal (Otomatis Terhitung — Ketuk Tanggal untuk Ubah):',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.textMain),
                  ),
                  const SizedBox(height: 8),

                  _buildDatePickRow(
                    '1. Pembenihan / Sebar Benih',
                    tglSebar,
                    Icons.spa_outlined,
                    const Color(0xFF16A34A),
                    () => pickDate(tglSebar, (d) => recalcDatesFromSebar(d, komoditas)),
                  ),
                  _buildDatePickRow(
                    '2. Jadwal Tanam / Tandur',
                    tglTanam,
                    Icons.grass,
                    AppColors.primaryDark,
                    () => pickDate(tglTanam, (d) {
                      tglTanam = d;
                      tglPupuk1 = d.add(const Duration(days: 10));
                      tglPupuk2 = d.add(const Duration(days: 25));
                      tglSemprot = d.add(const Duration(days: 18));
                      tglPanen = d.add(Duration(days: komoditas == 'Jagung' ? 95 : 105));
                    }),
                  ),
                  _buildDatePickRow(
                    '3. Pemupukan Pertama (I)',
                    tglPupuk1,
                    Icons.science_outlined,
                    AppColors.accentBlue,
                    () => pickDate(tglPupuk1, (d) => tglPupuk1 = d),
                  ),
                  _buildDatePickRow(
                    '4. Pemupukan Kedua (II)',
                    tglPupuk2,
                    Icons.science_outlined,
                    AppColors.accentBlue,
                    () => pickDate(tglPupuk2, (d) => tglPupuk2 = d),
                  ),

                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeColor: AppColors.primary,
                    value: autoSertakanSemprotWereng,
                    onChanged: (v) => setSheetState(() => autoSertakanSemprotWereng = v ?? true),
                    title: Text(
                      'Sertakan Jadwal Semprot Antisipasi Wereng (${_formatIndoDate(_toIsoDate(tglSemprot))})',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),

                  _buildDatePickRow(
                    '5. Perkiraan Panen',
                    tglPanen,
                    Icons.emoji_events_outlined,
                    AppColors.accentAmber,
                    () => pickDate(tglPanen, (d) => tglPanen = d),
                  ),

                  const SizedBox(height: 8),
                  TextField(
                    controller: catatanCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Catatan Tambahan Petani (Opsional)',
                      hintText: 'Misal: Sumber air irigasi teknis, benih 15 kg',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 16),

                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: isSaving
                          ? null
                          : () async {
                              setSheetState(() => isSaving = true);
                              final kegiatanAwal = [
                                {
                                  'kategori': 'PEMBENIHAN',
                                  'judul': 'Pembenihan / Sebar Benih $komoditas',
                                  'tanggal': _toIsoDate(tglSebar),
                                  'bahanDosis': varietasCtrl.text.trim().isNotEmpty ? 'Varietas ${varietasCtrl.text.trim()}' : 'Benih $komoditas',
                                  'catatan': 'Persiapan persemaian benih',
                                  'status': 'TERJADWAL',
                                },
                                {
                                  'kategori': 'TANAM',
                                  'judul': 'Jadwal Tanam / Tandur $komoditas',
                                  'tanggal': _toIsoDate(tglTanam),
                                  'bahanDosis': luasCtrl.text.trim().isNotEmpty ? 'Luas ${luasCtrl.text.trim()} Ha' : '',
                                  'catatan': 'Pindah tanam / tanam utama',
                                  'status': 'TERJADWAL',
                                },
                                {
                                  'kategori': 'PEMUPUKAN',
                                  'judul': 'Pemupukan Pertama (I)',
                                  'tanggal': _toIsoDate(tglPupuk1),
                                  'bahanDosis': 'Urea + NPK Phonska (fase awal)',
                                  'catatan': 'Pastikan kondisi cuaca mendukung (tidak hujan deras)',
                                  'status': 'TERJADWAL',
                                },
                                if (autoSertakanSemprotWereng)
                                  {
                                    'kategori': 'PENYEMPROTAN',
                                    'judul': 'Semprot Antisipasi Hama & Wereng',
                                    'tanggal': _toIsoDate(tglSemprot),
                                    'bahanDosis': 'Insektisida / Fungisida pencegahan',
                                    'catatan': 'Cek batang bawah & daun secara berkala',
                                    'status': 'TERJADWAL',
                                  },
                                {
                                  'kategori': 'PEMUPUKAN',
                                  'judul': 'Pemupukan Kedua (II)',
                                  'tanggal': _toIsoDate(tglPupuk2),
                                  'bahanDosis': 'Urea + NPK susulan',
                                  'catatan': 'Pemupukan fase pertumbuhan lanjutan',
                                  'status': 'TERJADWAL',
                                },
                                {
                                  'kategori': 'PANEN',
                                  'judul': 'Perkiraan Panen $komoditas',
                                  'tanggal': _toIsoDate(tglPanen),
                                  'bahanDosis': '',
                                  'catatan': 'Estimasi waktu panen optimal',
                                  'status': 'TERJADWAL',
                                },
                              ];

                              try {
                                final res = await ApiClient.instance.post(
                                  '/jadwal-tanam',
                                  data: {
                                    'petaniId': _petaniId,
                                    'petaniNik': _petaniNik,
                                    'petaniNama': _petaniNama,
                                    'desa': _petaniDesa,
                                    'poktanNama': _petaniPoktan,
                                    'namaLahan': namaLahanCtrl.text.trim(),
                                    'musimTanam': musimTanam,
                                    'tahun': tglSebar.year,
                                    'komoditas': komoditas,
                                    'varietas': varietasCtrl.text.trim(),
                                    'luasHa': double.tryParse(luasCtrl.text.replaceAll(',', '.')) ?? _petaniLuasHa,
                                    'tanggalSebarBenih': _toIsoDate(tglSebar),
                                    'tanggalTanam': _toIsoDate(tglTanam),
                                    'perkiraanPanen': _toIsoDate(tglPanen),
                                    'catatan': catatanCtrl.text.trim(),
                                    'kegiatanAwal': kegiatanAwal,
                                  },
                                );
                                if (res.statusCode == 200 && res.data?['success'] == true) {
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  await _fetchJadwal();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Jadwal tanam & catatan kegiatan berhasil disimpan ke Neon PostgreSQL!'),
                                        backgroundColor: AppColors.primary,
                                      ),
                                    );
                                  }
                                  return;
                                }
                              } catch (e) {
                                debugPrint('Create jadwal error: $e');
                              }

                              setSheetState(() => isSaving = false);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Gagal menyimpan jadwal tanam. Periksa koneksi internet Anda.'),
                                    backgroundColor: AppColors.danger,
                                  ),
                                );
                              }
                            },
                      icon: isSaving
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.save_outlined),
                      label: Text(isSaving ? 'Menyimpan...' : 'Simpan Jadwal Tanam ke Neon', style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDatePickRow(String label, DateTime date, IconData icon, Color color, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 10),
              Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))),
              Text(
                _formatIndoDate(_toIsoDate(date)),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.calendar_today, size: 14, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  /// Modal Form: Tambah Kegiatan Tambahan (Semprot Wereng, Pemupukan Susulan, Obat Hama, Pengairan, dll.)
  void _showAddKegiatanModal(String jadwalId, String komoditas) {
    String selectedKategori = 'PENYEMPROTAN';
    final judulCtrl = TextEditingController();
    final bahanCtrl = TextEditingController();
    final catatanCtrl = TextEditingController();
    DateTime tanggal = DateTime.now();
    bool sudahSelesai = false;
    bool isSaving = false;

    final quickTemplates = [
      {'kat': 'PENYEMPROTAN', 'judul': 'Semprot Antisipasi Wereng', 'bahan': 'Insektisida anti wereng'},
      {'kat': 'PENYEMPROTAN', 'judul': 'Semprot Sundep / Penggerek', 'bahan': 'Insektisida penggerek batang'},
      {'kat': 'PENYEMPROTAN', 'judul': 'Semprot Fungisida (Blas/Jamur)', 'bahan': 'Fungisida pelindung daun'},
      {'kat': 'PEMUPUKAN', 'judul': 'Pemupukan Susulan III', 'bahan': 'Urea / NPK / Pupuk Cair'},
      {'kat': 'PENGAIRAN', 'judul': 'Pengairan / Pengeringan Sawah', 'bahan': 'Atur air irigasi'},
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            top: 20,
            left: 20,
            right: 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Tambah Catatan / Kegiatan ($komoditas)', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 4),
                const Text('Pilihan Cepat:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: quickTemplates.map((t) {
                    return ActionChip(
                      backgroundColor: AppColors.primarySurface,
                      label: Text(t['judul']!, style: const TextStyle(fontSize: 11, color: AppColors.primaryDark, fontWeight: FontWeight.w600)),
                      onPressed: () {
                        setSheetState(() {
                          selectedKategori = t['kat']!;
                          judulCtrl.text = t['judul']!;
                          bahanCtrl.text = t['bahan']!;
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),

                DropdownButtonFormField<String>(
                  initialValue: selectedKategori,
                  decoration: const InputDecoration(labelText: 'Kategori Kegiatan', border: OutlineInputBorder(), isDense: true),
                  items: _kategoriKegiatan
                      .map((k) => DropdownMenuItem(value: k['code'] as String, child: Text(k['label'] as String, style: const TextStyle(fontSize: 13))))
                      .toList(),
                  onChanged: (v) => setSheetState(() => selectedKategori = v ?? 'LAINNYA'),
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: judulCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Kegiatan *',
                    hintText: 'Contoh: Semprot Antisipasi Wereng / Pupuk Susulan',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                _buildDatePickRow(
                  'Tanggal Pelaksanaan / Jadwal',
                  tanggal,
                  Icons.event,
                  AppColors.primaryDark,
                  () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: tanggal,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2030),
                    );
                    if (picked != null) setSheetState(() => tanggal = picked);
                  },
                ),

                TextField(
                  controller: bahanCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Pupuk / Obat & Dosis (Opsional)',
                    hintText: 'Contoh: Urea 50 kg / Virtako 15 ml per tangki',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: catatanCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Lapangan (Opsional)',
                    hintText: 'Kondisi daun, cuaca, atau keterangan lain',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),

                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  activeColor: AppColors.success,
                  value: sudahSelesai,
                  onChanged: (v) => setSheetState(() => sudahSelesai = v ?? false),
                  title: const Text('Tandai sudah dikerjakan (SELESAI)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                ),

                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryDark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: isSaving
                        ? null
                        : () async {
                            if (judulCtrl.text.trim().isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Nama kegiatan wajib diisi!'), backgroundColor: AppColors.danger),
                              );
                              return;
                            }
                            setSheetState(() => isSaving = true);
                            try {
                              final res = await ApiClient.instance.post(
                                '/jadwal-tanam',
                                data: {
                                  'action': 'ADD_KEGIATAN',
                                  'jadwalId': jadwalId,
                                  'kategori': selectedKategori,
                                  'judul': judulCtrl.text.trim(),
                                  'tanggal': _toIsoDate(tanggal),
                                  'bahanDosis': bahanCtrl.text.trim(),
                                  'catatan': catatanCtrl.text.trim(),
                                  'status': sudahSelesai ? 'SELESAI' : 'TERJADWAL',
                                },
                              );
                              if (res.statusCode == 200 && res.data?['success'] == true) {
                                if (ctx.mounted) Navigator.pop(ctx);
                                await _fetchJadwal();
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Kegiatan berhasil dicatat ke Neon!'), backgroundColor: AppColors.primary),
                                  );
                                }
                                return;
                              }
                            } catch (_) {}
                            setSheetState(() => isSaving = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Gagal menambahkan kegiatan. Periksa internet.'), backgroundColor: AppColors.danger),
                              );
                            }
                          },
                    icon: isSaving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.add_task),
                    label: Text(isSaving ? 'Menyimpan...' : 'Simpan Kegiatan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleKegiatanStatus(Map<String, dynamic> keg) async {
    final nextStatus = (keg['status'] == 'SELESAI') ? 'TERJADWAL' : 'SELESAI';
    try {
      await ApiClient.instance.patch(
        '/jadwal-tanam',
        data: {
          'action': 'UPDATE_KEGIATAN',
          'id': keg['id'],
          'status': nextStatus,
        },
      );
      await _fetchJadwal();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal memperbarui status kegiatan (cek koneksi).'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _deleteItem(String id, {required bool isKegiatan}) async {
    try {
      await ApiClient.instance.delete(
        '/jadwal-tanam',
        queryParameters: {'id': id, 'type': isKegiatan ? 'kegiatan' : 'jadwal'},
      );
      await _fetchJadwal();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal menghapus data.'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  void _showCompletePanenDialog(Map<String, dynamic> jadwal) {
    final hasilCtrl = TextEditingController();
    final catatanCtrl = TextEditingController(text: jadwal['catatan']?.toString() ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Selesaikan Musim & Catat Panen', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Musim tanam ini akan dipindahkan ke tab Riwayat Tanam sebagai arsip historis petani.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: hasilCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'Hasil Panen (kg) — Opsional',
                hintText: 'Contoh: 1850',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: catatanCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan Akhir Musim',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await ApiClient.instance.patch(
                  '/jadwal-tanam',
                  data: {
                    'id': jadwal['id'],
                    'status': 'SELESAI',
                    'hasilPanenKg': double.tryParse(hasilCtrl.text.replaceAll(',', '.')) ?? 0,
                    'catatan': catatanCtrl.text.trim(),
                  },
                );
                await _fetchJadwal();
                if (mounted) {
                  _tabController.animateTo(1);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Musim tanam selesai & tersimpan di Riwayat!'), backgroundColor: AppColors.success),
                  );
                }
              } catch (_) {}
            },
            child: const Text('Simpan ke Riwayat'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;
    final isPetaniUser = user?.role == UserRole.petani;

    final aktifList = _allJadwal.where((j) => (j['status']?.toString().toUpperCase() ?? 'AKTIF') != 'SELESAI').toList();
    final riwayatList = _allJadwal.where((j) => (j['status']?.toString().toUpperCase() ?? '') == 'SELESAI').toList();

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Jadwal & Catatan Tanam', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          if (!isPetaniUser && _availableFarmers.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.people_outline),
              tooltip: 'Ganti Petani',
              onPressed: _showFarmerPickerModal,
            ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Segarkan dari Neon',
            onPressed: _fetchJadwal,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.accentYellow,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: [
            Tab(text: 'Tanam Aktif (${aktifList.length})', icon: const Icon(Icons.event_note_outlined)),
            Tab(text: 'Riwayat (${riwayatList.length})', icon: const Icon(Icons.history_edu_outlined)),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateJadwalModal,
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Catat Tanam Baru', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          // Header Identitas Petani yang Sedang Dilihat / Dicatat
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: InkWell(
              onTap: (!isPetaniUser && _availableFarmers.isNotEmpty) ? _showFarmerPickerModal : null,
              borderRadius: BorderRadius.circular(12),
              child: Row(
                children: [
                  const CircleAvatar(
                    radius: 20,
                    backgroundColor: AppColors.primarySurface,
                    child: Icon(Icons.person, color: AppColors.primaryDark, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                _petaniNama.isNotEmpty ? _petaniNama : 'Pilih Petani',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textMain),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (_isOfflineData) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(color: AppColors.accentAmberBg, borderRadius: BorderRadius.circular(6)),
                                child: const Text('OFFLINE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.accentAmber)),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          _petaniNik.isNotEmpty
                              ? 'NIK: $_petaniNik • $_petaniPoktan ($_petaniDesa)'
                              : 'Catatan pembenihan, pemupukan & penyemprotan',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (!isPetaniUser && _availableFarmers.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(8)),
                      child: const Text('Ganti', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
                : _errorMessage != null && _allJadwal.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.cloud_off, size: 48, color: AppColors.textMuted),
                              const SizedBox(height: 10),
                              Text(_errorMessage!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
                              const SizedBox(height: 14),
                              ElevatedButton(
                                onPressed: _fetchJadwal,
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                                child: const Text('Muat Ulang'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildJadwalListTab(aktifList, isHistory: false),
                          _buildJadwalListTab(riwayatList, isHistory: true),
                        ],
                      ),
          ),
        ],
      ),
    );
  }

  Widget _buildJadwalListTab(List<Map<String, dynamic>> list, {required bool isHistory}) {
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: _fetchJadwal,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(28, 70, 28, 100),
          children: [
            Icon(
              isHistory ? Icons.history_edu_outlined : Icons.calendar_month_outlined,
              size: 56,
              color: AppColors.textMuted,
            ),
            const SizedBox(height: 12),
            Text(
              isHistory ? 'Belum Ada Riwayat Panen' : 'Belum Ada Catatan Jadwal Tanam',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5, color: AppColors.textMain),
            ),
            const SizedBox(height: 6),
            Text(
              isHistory
                  ? 'Riwayat musim tanam yang sudah dipanen untuk $_petaniNama akan tersimpan rapi di sini.'
                  : 'Tekan tombol "+ Catat Tanam Baru" di bawah untuk mencatat jadwal pembenihan, tanam, pemupukan I/II, dan semprot hama/wereng untuk $_petaniNama.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted, height: 1.45),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _fetchJadwal,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 90),
        itemCount: list.length,
        itemBuilder: (ctx, idx) => _buildJadwalCard(list[idx], isHistory: isHistory),
      ),
    );
  }

  Widget _buildJadwalCard(Map<String, dynamic> j, {required bool isHistory}) {
    final kegiatan = ((j['kegiatan'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final selesaiCount = kegiatan.where((k) => k['status'] == 'SELESAI').length;
    final kom = j['komoditas']?.toString() ?? 'Padi';
    final varietas = j['varietas']?.toString() ?? '';
    final lahan = j['namaLahan']?.toString() ?? '';
    final luas = (j['luasHa'] as num?)?.toDouble() ?? 0.0;
    final hasilPanen = (j['hasilPanenKg'] as num?)?.toDouble() ?? 0.0;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Kartu Musim Tanam
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isHistory ? const Color(0xFFF8FAFC) : AppColors.primarySurface,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: isHistory ? AppColors.textMuted : AppColors.primaryDark,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${j['musimTanam'] ?? 'MT 1'} ${j['tahun'] ?? 2026}',
                        style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$kom${varietas.isNotEmpty ? ' ($varietas)' : ''}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.textMain),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!isHistory)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          _computeHstLabel(j['tanggalTanam']?.toString()),
                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      )
                    else if (hasilPanen > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: AppColors.accentAmberBg, borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          'Panen ${hasilPanen.toStringAsFixed(0)} kg',
                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.accentAmber),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${lahan.isNotEmpty ? 'Petak: $lahan • ' : ''}Luas: ${luas.toStringAsFixed(2)} Ha • Progres: $selesaiCount/${kegiatan.length} kegiatan',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _buildMiniDateChip('Sebar Benih', _formatIndoDate(j['tanggalSebarBenih']?.toString())),
                    const SizedBox(width: 6),
                    _buildMiniDateChip('Tanam', _formatIndoDate(j['tanggalTanam']?.toString())),
                    const SizedBox(width: 6),
                    _buildMiniDateChip('Est. Panen', _formatIndoDate(j['perkiraanPanen']?.toString())),
                  ],
                ),
              ],
            ),
          ),

          // Daftar Timeline Kegiatan (Pembenihan, Tanam, Pupuk I/II, Semprot Wereng, dll.)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              children: [
                if (kegiatan.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('Belum ada catatan kegiatan di musim ini.', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                  )
                else
                  ...kegiatan.map((k) {
                    final meta = _kategoriMeta(k['kategori']?.toString() ?? 'LAINNYA');
                    final isDone = k['status'] == 'SELESAI';
                    final Color col = meta['color'] as Color;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: isDone ? const Color(0xFFF0FDF4) : AppColors.background,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: isDone ? AppColors.primaryBorder : AppColors.border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: () => _toggleKegiatanStatus(k),
                            borderRadius: BorderRadius.circular(8),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 2, right: 8),
                              child: Icon(
                                isDone ? Icons.check_circle : Icons.radio_button_unchecked,
                                color: isDone ? AppColors.success : AppColors.textMuted,
                                size: 22,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(meta['icon'] as IconData, size: 14, color: col),
                                    const SizedBox(width: 4),
                                    Text(
                                      _formatIndoDate(k['tanggal']?.toString()),
                                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: col),
                                    ),
                                    const Spacer(),
                                    if (!isHistory)
                                      InkWell(
                                        onTap: () => _deleteItem(k['id'].toString(), isKegiatan: true),
                                        child: const Icon(Icons.delete_outline, size: 16, color: AppColors.textMuted),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  k['judul']?.toString() ?? '-',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: AppColors.textMain,
                                    decoration: isDone ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                                if ((k['bahanDosis']?.toString() ?? '').isNotEmpty)
                                  Text(
                                    'Bahan/Dosis: ${k['bahanDosis']}',
                                    style: const TextStyle(fontSize: 11.5, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                                  ),
                                if ((k['catatan']?.toString() ?? '').isNotEmpty)
                                  Text(
                                    k['catatan'].toString(),
                                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),

          // Tombol Aksi Musim Tanam (+ Kegiatan Semprot/Pupuk & Tandai Panen)
          if (!isHistory)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryDark,
                        side: const BorderSide(color: AppColors.primaryDark),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _showAddKegiatanModal(j['id'].toString(), kom),
                      icon: const Icon(Icons.add_circle_outline, size: 17),
                      label: const Text('Semprot / Pupuk', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accentAmber,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _showCompletePanenDialog(j),
                      icon: const Icon(Icons.check_circle_outline, size: 17),
                      label: const Text('Selesai Panen', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 20),
                    tooltip: 'Hapus Jadwal',
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Hapus Catatan Jadwal?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          content: const Text('Seluruh kegiatan pada musim tanam ini akan ikut terhapus.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Hapus'),
                            ),
                          ],
                        ),
                      );
                      if (ok == true) _deleteItem(j['id'].toString(), isKegiatan: false);
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMiniDateChip(String label, String val) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 9.5, color: AppColors.textMuted)),
            Text(
              val,
              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textMain),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
