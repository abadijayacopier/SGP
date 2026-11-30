import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';

/// Sistem Pengajuan e-RDKK & Verifikasi Berjenjang (Poktan -> PPL -> Admin Dinas)
/// 100% Real-Time Neon PostgreSQL (GET / POST / PATCH / DELETE /api/pengajuan)
class PengajuanErdkkScreen extends StatefulWidget {
  const PengajuanErdkkScreen({super.key});

  @override
  State<PengajuanErdkkScreen> createState() => _PengajuanErdkkScreenState();
}

class _PengajuanErdkkScreenState extends State<PengajuanErdkkScreen> {
  bool _isLoading = true;
  String? _errorMessage;
  String _selectedStatus = 'SEMUA';
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _poktanList = [];
  List<Map<String, dynamic>> _petaniList = [];

  static const List<String> _komoditasList = [
    'Padi',
    'Jagung',
    'Tebu',
    'Kedelai',
    'Bawang Merah',
    'Tembakau',
    'Hortikultura',
  ];

  // Standar rekomendasi kuota pupuk per Hektar (identik dengan src/lib/calculations.ts)
  static const Map<String, Map<String, double>> _standarPupuk = {
    'Padi': {'urea': 250, 'npk': 150, 'organik': 100},
    'Jagung': {'urea': 300, 'npk': 200, 'organik': 100},
    'Kedelai': {'urea': 100, 'npk': 150, 'organik': 100},
    'Tebu': {'urea': 400, 'npk': 300, 'organik': 200},
    'Bawang Merah': {'urea': 250, 'npk': 250, 'organik': 200},
    'Tembakau': {'urea': 150, 'npk': 200, 'organik': 100},
    'Hortikultura': {'urea': 200, 'npk': 200, 'organik': 150},
  };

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
    _prefetchReferenceData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _prefetchReferenceData() async {
    try {
      final res = await Future.wait([
        ApiClient.instance.get('/poktan'),
        ApiClient.instance.get('/petani'),
      ]);
      final rawPoktan = res[0].data;
      final List pList = rawPoktan is List
          ? rawPoktan
          : (rawPoktan is Map && rawPoktan['data'] is List ? rawPoktan['data'] : []);

      final rawPetani = res[1].data;
      final List ptList = rawPetani is List
          ? rawPetani
          : (rawPetani is Map && rawPetani['data'] is List ? rawPetani['data'] : []);

      if (mounted) {
        setState(() {
          _poktanList = pList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          _petaniList = ptList.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        });
      }
    } catch (_) {}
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
        final user = AuthSessionService.instance.currentUser;
        final isPetani = user?.role == UserRole.petani && user?.nik != null;

        final parsed = list.map((e) => Map<String, dynamic>.from(e as Map)).where((item) {
          if (isPetani) {
            return item['nikPemilik']?.toString() == user!.nik;
          }
          return true;
        }).toList();

        if (mounted) {
          setState(() {
            _items = parsed;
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

  List<Map<String, dynamic>> get _filteredItems {
    if (_searchQuery.trim().isEmpty) return _items;
    final q = _searchQuery.trim().toLowerCase();
    return _items.where((it) {
      final nama = (it['namaPemilik']?.toString() ?? '').toLowerCase();
      final nik = (it['nikPemilik']?.toString() ?? '').toLowerCase();
      final nomor = (it['nomorPengajuan']?.toString() ?? '').toLowerCase();
      final desa = (it['desa']?.toString() ?? '').toLowerCase();
      return nama.contains(q) || nik.contains(q) || nomor.contains(q) || desa.contains(q);
    }).toList();
  }

  Map<String, double> _hitungEstimasi(
    String mt1Kom,
    double mt1Ha,
    String mt2Kom,
    double mt2Ha,
    String mt3Kom,
    double mt3Ha,
  ) {
    double urea = 0;
    double npk = 0;
    double org = 0;

    void addSeason(String kom, double ha) {
      if (ha <= 0) return;
      final std = _standarPupuk[kom] ?? _standarPupuk['Padi']!;
      urea += std['urea']! * ha;
      npk += std['npk']! * ha;
      org += std['organik']! * ha;
    }

    addSeason(mt1Kom, mt1Ha);
    addSeason(mt2Kom, mt2Ha);
    addSeason(mt3Kom, mt3Ha);

    return {
      'urea': urea.roundToDouble(),
      'npk': npk.roundToDouble(),
      'organik': org.roundToDouble(),
    };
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

  String _statusLabel(String status) {
    switch (status) {
      case 'DISETUJUI_DINAS':
        return 'Disetujui Dinas';
      case 'DIVERIFIKASI_PPL':
        return 'Terverifikasi PPL';
      case 'DITOLAK':
        return 'Ditolak';
      default:
        return 'Menunggu Verifikasi PPL';
    }
  }

  Future<void> _updateStatus(Map<String, dynamic> item, String nextStatus) async {
    final user = AuthSessionService.instance.currentUser;
    final notesCtrl = TextEditingController();

    String title = 'Perbarui Status';
    String desc = 'Lanjutkan perubahan status pengajuan ini?';
    Color btnColor = AppColors.primaryDark;
    String btnText = 'Konfirmasi';

    if (nextStatus == 'DIVERIFIKASI_PPL') {
      title = 'Verifikasi Berkas (PPL)';
      desc =
          'Verifikasi pengajuan ${item['nomorPengajuan']} atas nama ${item['namaPemilik']} (${item['luasHa']} Ha) agar masuk tahap pengesahan Admin Dinas?';
      btnColor = AppColors.accentBlue;
      btnText = 'Ya, Verifikasi PPL';
    } else if (nextStatus == 'DISETUJUI_DINAS') {
      title = 'Sahkan SK Kuota e-RDKK';
      desc =
          'Pengesahan ini akan OTOMATIS membuat jatah kuota pupuk bersubsidi (AlokasiPupuk) dan petak GIS untuk ${item['namaPemilik']} di database Neon PostgreSQL.';
      btnColor = AppColors.success;
      btnText = 'Sahkan SK Kuota';
    } else if (nextStatus == 'DITOLAK') {
      title = 'Tolak Pengajuan e-RDKK';
      desc = 'Berikan alasan penolakan berkas untuk ${item['namaPemilik']}:';
      btnColor = AppColors.danger;
      btnText = 'Tolak Pengajuan';
    } else if (nextStatus == 'DIAJUKAN_POKTAN') {
      title = 'Ajukan Ulang Berkas';
      desc = 'Kembalikan berkas ${item['nomorPengajuan']} ke antrean Menunggu Verifikasi PPL?';
      btnColor = AppColors.accentAmber;
      btnText = 'Ajukan Ulang';
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(desc, style: const TextStyle(fontSize: 13, color: AppColors.textMain, height: 1.4)),
            const SizedBox(height: 12),
            TextField(
              controller: notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: nextStatus == 'DITOLAK' ? 'Alasan Penolakan (Wajib/Disarankan)' : 'Catatan Verifikasi (Opsional)',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: btnColor, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(btnText),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final payload = <String, dynamic>{
        'id': item['id'],
        'status': nextStatus,
        if (nextStatus == 'DIVERIFIKASI_PPL')
          'verifierName': '${user?.name ?? 'PPL'} (PPL Kec. Lembeyan)',
        if (nextStatus == 'DISETUJUI_DINAS')
          'approverName': '${user?.name ?? 'Admin Dinas'} (Admin Kec. Lembeyan)',
        if (notesCtrl.text.trim().isNotEmpty) 'notes': notesCtrl.text.trim(),
      };

      final res = await ApiClient.instance.patch('/pengajuan', data: payload);
      if (res.data?['success'] == true) {
        await _fetchPengajuan();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                nextStatus == 'DISETUJUI_DINAS'
                    ? 'SK Kuota disahkan! Alokasi pupuk & petak GIS telah otomatis aktif di Neon.'
                    : (res.data?['message']?.toString() ?? 'Status pengajuan berhasil diperbarui!'),
              ),
              backgroundColor: AppColors.primary,
            ),
          );
        }
      }
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['error'] ?? e.message) : e.message;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memperbarui: $msg'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _confirmDelete(Map<String, dynamic> item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Hapus Pengajuan?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        content: Text(
          'Hapus berkas ${item['nomorPengajuan']} atas nama ${item['namaPemilik']} dari database Neon?',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      final res = await ApiClient.instance.delete('/pengajuan', queryParameters: {'id': item['id']});
      if (res.data?['success'] == true) {
        await _fetchPengajuan();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(res.data?['message']?.toString() ?? 'Pengajuan dihapus.'), backgroundColor: AppColors.primary),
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

  Future<String?> _pickCompressedPhoto(ImageSource source) async {
    final picker = ImagePicker();
    final file = await picker.pickImage(
      source: source,
      maxWidth: 640,
      maxHeight: 640,
      imageQuality: 65,
    );
    if (file == null) return null;
    final Uint8List bytes = await file.readAsBytes();
    return 'data:image/jpeg;base64,${base64Encode(bytes)}';
  }

  void _openCreatePengajuanSheet() {
    final user = AuthSessionService.instance.currentUser;
    final isPetani = user?.role == UserRole.petani;

    final nikCtrl = TextEditingController(text: isPetani ? (user?.nik ?? '') : '');
    final noKkCtrl = TextEditingController();
    final namaCtrl = TextEditingController(text: isPetani ? (user?.name ?? '') : '');
    final ibuCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: isPetani ? (user?.phone ?? '') : '');
    final desaCtrl = TextEditingController(text: isPetani ? (user?.desa ?? 'Kediren') : 'Kediren');
    final pipilCtrl = TextEditingController();
    final mt1LuasCtrl = TextEditingController(text: isPetani && (user?.totalLuasLahan ?? 0) > 0 ? user!.totalLuasLahan!.toStringAsFixed(2) : '0.50');
    final mt2LuasCtrl = TextEditingController(text: '0');
    final mt3LuasCtrl = TextEditingController(text: '0');
    final catatanCtrl = TextEditingController();

    String? selectedPetaniId = isPetani ? user?.id : null;
    String? selectedPoktanId = isPetani ? user?.poktanId : (_poktanList.isNotEmpty ? _poktanList.first['id']?.toString() : null);
    if (selectedPoktanId != null && !_poktanList.any((p) => p['id']?.toString() == selectedPoktanId)) {
      selectedPoktanId = _poktanList.isNotEmpty ? _poktanList.first['id']?.toString() : null;
    }
    int tahunPengajuan = 2027;
    String mt1Kom = 'Padi';
    String mt2Kom = 'Jagung';
    String mt3Kom = 'Padi';
    bool showMt23 = false;
    String? fotoKtpBase64;
    String? fotoPipilBase64;
    bool submitting = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final mt1Ha = double.tryParse(mt1LuasCtrl.text.replaceAll(',', '.')) ?? 0;
          final mt2Ha = double.tryParse(mt2LuasCtrl.text.replaceAll(',', '.')) ?? 0;
          final mt3Ha = double.tryParse(mt3LuasCtrl.text.replaceAll(',', '.')) ?? 0;
          final est = _hitungEstimasi(mt1Kom, mt1Ha, mt2Kom, mt2Ha, mt3Kom, mt3Ha);

          Future<void> pickExistingPetani() async {
            final searchPetaniCtrl = TextEditingController();
            final chosen = await showModalBottomSheet<Map<String, dynamic>>(
              context: ctx,
              isScrollControlled: true,
              backgroundColor: Colors.white,
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
              builder: (pCtx) {
                String q = '';
                return StatefulBuilder(
                  builder: (pCtx, setPState) {
                    final filtered = _petaniList.where((pt) {
                      if (q.isEmpty) return true;
                      final n = (pt['nama']?.toString() ?? '').toLowerCase();
                      final k = (pt['nik']?.toString() ?? '').toLowerCase();
                      final d = (pt['desa']?.toString() ?? '').toLowerCase();
                      return n.contains(q) || k.contains(q) || d.contains(q);
                    }).toList();

                    return SizedBox(
                      height: MediaQuery.of(pCtx).size.height * 0.72,
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Pilih Petani Terdaftar (Autofill)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: searchPetaniCtrl,
                                  onChanged: (v) => setPState(() => q = v.trim().toLowerCase()),
                                  decoration: InputDecoration(
                                    hintText: 'Cari nama, NIK, atau desa...',
                                    prefixIcon: const Icon(Icons.search, size: 20),
                                    isDense: true,
                                    filled: true,
                                    fillColor: AppColors.background,
                                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              itemCount: filtered.length,
                              itemBuilder: (_, idx) {
                                final pt = filtered[idx];
                                return ListTile(
                                  leading: const CircleAvatar(
                                    backgroundColor: AppColors.primarySurface,
                                    child: Icon(Icons.person, color: AppColors.primaryDark, size: 18),
                                  ),
                                  title: Text(pt['nama']?.toString() ?? '-', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                                  subtitle: Text(
                                    'NIK: ${pt['nik'] ?? '-'} • Desa ${pt['desa'] ?? '-'}',
                                    style: const TextStyle(fontSize: 11.5),
                                  ),
                                  onTap: () => Navigator.pop(pCtx, pt),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            );

            if (chosen != null) {
              setModalState(() {
                selectedPetaniId = chosen['id']?.toString();
                nikCtrl.text = chosen['nik']?.toString() ?? '';
                noKkCtrl.text = chosen['noKk']?.toString() ?? '';
                namaCtrl.text = chosen['nama']?.toString() ?? '';
                ibuCtrl.text = chosen['namaIbuKandung']?.toString() ?? '';
                phoneCtrl.text = chosen['telepon']?.toString() ?? '';
                desaCtrl.text = chosen['desa']?.toString() ?? desaCtrl.text;
                final pId = chosen['poktanId']?.toString() ?? chosen['poktan']?['id']?.toString();
                if (pId != null && _poktanList.any((p) => p['id']?.toString() == pId)) {
                  selectedPoktanId = pId;
                }
                final luas = (chosen['totalLuasLahan'] as num?)?.toDouble();
                if (luas != null && luas > 0) {
                  mt1LuasCtrl.text = luas.toStringAsFixed(2);
                }
              });
            }
          }

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.90,
            child: Column(
              children: [
                // Header
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                  child: Column(
                    children: [
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(4)),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Formulir Pengajuan e-RDKK Baru',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: AppColors.textMain),
                                ),
                                Text(
                                  'Langsung masuk antrean verifikasi PPL & Dinas di Neon',
                                  style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),

                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20, 14, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isPetani && _petaniList.isNotEmpty) ...[
                          OutlinedButton.icon(
                            onPressed: pickExistingPetani,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(44),
                              foregroundColor: AppColors.primaryDark,
                              side: const BorderSide(color: AppColors.primary),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.person_search_rounded, size: 19),
                            label: Text(
                              selectedPetaniId != null
                                  ? 'Petani Terpilih: ${namaCtrl.text} (Ketuk untuk ganti)'
                                  : 'Isi Otomatis dari Daftar Petani Terdaftar',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<int>(
                                value: tahunPengajuan,
                                decoration: _inputDeco('Tahun Anggaran'),
                                items: const [
                                  DropdownMenuItem(value: 2026, child: Text('TA 2026')),
                                  DropdownMenuItem(value: 2027, child: Text('TA 2027')),
                                ],
                                onChanged: (v) {
                                  if (v != null) setModalState(() => tahunPengajuan = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String?>(
                                value: selectedPoktanId,
                                isExpanded: true,
                                decoration: _inputDeco('Kelompok Tani (Poktan)'),
                                items: _poktanList
                                    .map((p) => DropdownMenuItem<String?>(
                                          value: p['id']?.toString(),
                                          child: Text('${p['nama']}', overflow: TextOverflow.ellipsis),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  setModalState(() {
                                    selectedPoktanId = v;
                                    final found = _poktanList.where((p) => p['id']?.toString() == v).firstOrNull;
                                    if (found != null && (found['desa']?.toString().isNotEmpty == true)) {
                                      desaCtrl.text = found['desa'].toString();
                                    }
                                  });
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: nikCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 16,
                          decoration: _inputDeco('NIK Petani (16 Digit KTP) *').copyWith(counterText: ''),
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: namaCtrl,
                          decoration: _inputDeco('Nama Lengkap Pemilik Lahan *'),
                        ),
                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: noKkCtrl,
                                keyboardType: TextInputType.number,
                                decoration: _inputDeco('No. KK (Opsional)'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: ibuCtrl,
                                decoration: _inputDeco('Nama Ibu Kandung'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: desaCtrl,
                                decoration: _inputDeco('Desa / Kelurahan *'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: phoneCtrl,
                                keyboardType: TextInputType.phone,
                                decoration: _inputDeco('No. HP / WA'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: pipilCtrl,
                          decoration: _inputDeco('Nomor SPPT / Pipil / Sertifikat', hint: 'contoh: NOP 35.20.040.001'),
                        ),
                        const SizedBox(height: 16),

                        // Rencana Tanam MT 1
                        const Text(
                          'RENCANA TANAM & KEBUTUHAN PUPUK',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.6),
                        ),
                        const SizedBox(height: 8),

                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                value: mt1Kom,
                                decoration: _inputDeco('Komoditas MT 1 *'),
                                items: _komoditasList
                                    .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) setModalState(() => mt1Kom = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: mt1LuasCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                onChanged: (_) => setModalState(() {}),
                                decoration: _inputDeco('Luas MT 1 (Ha) *'),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 8),
                        TextButton.icon(
                          onPressed: () => setModalState(() => showMt23 = !showMt23),
                          icon: Icon(showMt23 ? Icons.expand_less : Icons.add_circle_outline, size: 18),
                          label: Text(
                            showMt23 ? 'Sembunyikan Rencana MT 2 & MT 3' : 'Tambah Rencana MT 2 & MT 3 (Opsional)',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),

                        if (showMt23) ...[
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  value: mt2Kom,
                                  decoration: _inputDeco('Komoditas MT 2'),
                                  items: _komoditasList
                                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setModalState(() => mt2Kom = v);
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: mt2LuasCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: _inputDeco('Luas MT 2 (Ha)'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  value: mt3Kom,
                                  decoration: _inputDeco('Komoditas MT 3'),
                                  items: _komoditasList
                                      .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                                      .toList(),
                                  onChanged: (v) {
                                    if (v != null) setModalState(() => mt3Kom = v);
                                  },
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: mt3LuasCtrl,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: _inputDeco('Luas MT 3 (Ha)'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                        ],

                        // Live Estimasi Kuota RDKK Card
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: AppColors.primarySurface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.primaryBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.calculate_outlined, size: 17, color: AppColors.primaryDark),
                                  SizedBox(width: 6),
                                  Text(
                                    'Estimasi Usulan Kuota Pupuk e-RDKK',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.primaryDark),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  _estBadge('Urea', '${est['urea']!.toStringAsFixed(0)} kg', AppColors.primary),
                                  const SizedBox(width: 8),
                                  _estBadge('NPK', '${est['npk']!.toStringAsFixed(0)} kg', AppColors.accentAmber),
                                  const SizedBox(width: 8),
                                  _estBadge('Organik', '${est['organik']!.toStringAsFixed(0)} kg', AppColors.accentBlue),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Lampiran Foto Berkas (Opsional)
                        const Text(
                          'LAMPIRAN BERKAS FISIK (OPSIONAL)',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.6),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final dataUrl = await _pickCompressedPhoto(ImageSource.camera);
                                  if (dataUrl != null) setModalState(() => fotoKtpBase64 = dataUrl);
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: fotoKtpBase64 != null ? AppColors.success : AppColors.textMain,
                                  side: BorderSide(color: fotoKtpBase64 != null ? AppColors.success : AppColors.border),
                                  minimumSize: const Size.fromHeight(44),
                                ),
                                icon: Icon(fotoKtpBase64 != null ? Icons.check_circle : Icons.credit_card_outlined, size: 18),
                                label: Text(fotoKtpBase64 != null ? 'KTP Terlampir' : 'Foto KTP', style: const TextStyle(fontSize: 12)),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () async {
                                  final dataUrl = await _pickCompressedPhoto(ImageSource.camera);
                                  if (dataUrl != null) setModalState(() => fotoPipilBase64 = dataUrl);
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: fotoPipilBase64 != null ? AppColors.success : AppColors.textMain,
                                  side: BorderSide(color: fotoPipilBase64 != null ? AppColors.success : AppColors.border),
                                  minimumSize: const Size.fromHeight(44),
                                ),
                                icon: Icon(fotoPipilBase64 != null ? Icons.check_circle : Icons.description_outlined, size: 18),
                                label: Text(fotoPipilBase64 != null ? 'SPPT Terlampir' : 'Foto SPPT', style: const TextStyle(fontSize: 12)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        TextField(
                          controller: catatanCtrl,
                          maxLines: 2,
                          decoration: _inputDeco('Catatan Pengajuan (Opsional)', hint: 'Misal: Usulan perubahan luas garapan sawah'),
                        ),
                        const SizedBox(height: 18),

                        SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: ElevatedButton.icon(
                            onPressed: submitting
                                ? null
                                : () async {
                                    final cleanNik = nikCtrl.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
                                    final nama = namaCtrl.text.trim();
                                    if (cleanNik.length < 10) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('NIK Pemilik wajib diisi minimal 10 hingga 16 digit angka.'),
                                          backgroundColor: AppColors.danger,
                                        ),
                                      );
                                      return;
                                    }
                                    if (nama.isEmpty) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Nama Lengkap Pemilik wajib diisi.'),
                                          backgroundColor: AppColors.danger,
                                        ),
                                      );
                                      return;
                                    }
                                    if (mt1Ha <= 0) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Luas lahan MT 1 harus lebih dari 0 Ha.'),
                                          backgroundColor: AppColors.danger,
                                        ),
                                      );
                                      return;
                                    }

                                    setModalState(() => submitting = true);
                                    try {
                                      final payload = <String, dynamic>{
                                        if (selectedPetaniId != null) 'petaniId': selectedPetaniId,
                                        if (selectedPoktanId != null) 'poktanId': selectedPoktanId,
                                        'namaPemilik': nama,
                                        'nikPemilik': cleanNik,
                                        'noKk': noKkCtrl.text.trim().isEmpty ? cleanNik : noKkCtrl.text.trim(),
                                        'namaIbuKandung': ibuCtrl.text.trim(),
                                        'telepon': phoneCtrl.text.trim(),
                                        'desa': desaCtrl.text.trim().isEmpty ? 'Kediren' : desaCtrl.text.trim(),
                                        'kecamatan': 'Lembeyan',
                                        'kabupaten': 'Magetan',
                                        'nomorPipil': pipilCtrl.text.trim().isEmpty ? '-' : pipilCtrl.text.trim(),
                                        'tahunPengajuan': tahunPengajuan,
                                        'komoditasRencana': mt1Kom,
                                        'luasHa': mt1Ha,
                                        'rencanaMt1Komoditas': mt1Kom,
                                        'rencanaMt1LuasHa': mt1Ha,
                                        'rencanaMt2Komoditas': mt2Kom,
                                        'rencanaMt2LuasHa': mt2Ha,
                                        'rencanaMt3Komoditas': mt3Kom,
                                        'rencanaMt3LuasHa': mt3Ha,
                                        'estimasiUreaKg': est['urea'],
                                        'estimasiNpkKg': est['npk'],
                                        'estimasiOrganikKg': est['organik'],
                                        if (fotoKtpBase64 != null) 'fileKtp': fotoKtpBase64,
                                        if (fotoPipilBase64 != null) 'filePipil': fotoPipilBase64,
                                        'catatan': catatanCtrl.text.trim().isEmpty
                                            ? 'Pengajuan e-RDKK TA $tahunPengajuan via Aplikasi Android BPP Lembeyan.'
                                            : catatanCtrl.text.trim(),
                                      };

                                      final res = await ApiClient.instance.post('/pengajuan', data: payload);
                                      if (res.data?['success'] == true) {
                                        if (ctx.mounted) Navigator.pop(ctx);
                                        setState(() => _selectedStatus = 'SEMUA');
                                        await _fetchPengajuan();
                                        if (mounted) {
                                          final noReg = res.data?['data']?['nomorPengajuan'] ?? '';
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text('Pengajuan e-RDKK $noReg berhasil dikirim ke Neon!'),
                                              backgroundColor: AppColors.primary,
                                            ),
                                          );
                                        }
                                      } else {
                                        throw Exception(res.data?['error'] ?? 'Gagal mengirim pengajuan.');
                                      }
                                    } on DioException catch (e) {
                                      final msg = e.response?.data is Map
                                          ? (e.response?.data['error'] ?? e.message)
                                          : e.message;
                                      setModalState(() => submitting = false);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('$msg'),
                                            backgroundColor: AppColors.danger,
                                            duration: const Duration(seconds: 4),
                                          ),
                                        );
                                      }
                                    } catch (e) {
                                      setModalState(() => submitting = false);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('$e'), backgroundColor: AppColors.danger),
                                        );
                                      }
                                    }
                                  },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryDark,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: submitting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.send_rounded),
                            label: Text(
                              submitting ? 'Mengirim ke Neon...' : 'Kirim Pengajuan e-RDKK',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showDetailSheet(Map<String, dynamic> item) {
    final status = item['status']?.toString() ?? 'DIAJUKAN_POKTAN';
    final poktan = item['poktan'] as Map<String, dynamic>?;
    final estUrea = (item['estimasiUreaKg'] as num?)?.toDouble() ?? 0;
    final estNpk = (item['estimasiNpkKg'] as num?)?.toDouble() ?? 0;
    final estOrg = (item['estimasiOrganikKg'] as num?)?.toDouble() ?? 0;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(4)),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    item['nomorPengajuan']?.toString() ?? '-',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryDark),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: _statusColor(status).withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      _statusLabel(status),
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _statusColor(status)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                item['namaPemilik']?.toString() ?? '-',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppColors.textMain),
              ),
              const SizedBox(height: 12),
              _detailRow('NIK Pemilik', item['nikPemilik']?.toString() ?? '-'),
              _detailRow('Kelompok Tani', poktan?['nama']?.toString() ?? '-'),
              _detailRow('Desa / Kecamatan', '${item['desa'] ?? '-'}, ${item['kecamatan'] ?? 'Lembeyan'}'),
              _detailRow('Nomor Pipil / SPPT', item['nomorPipil']?.toString() ?? '-'),
              _detailRow('Tahun Anggaran', 'TA ${item['tahunPengajuan'] ?? 2027}'),
              _detailRow(
                'Rencana MT 1',
                '${item['rencanaMt1Komoditas'] ?? item['komoditasRencana'] ?? 'Padi'} (${(item['rencanaMt1LuasHa'] as num? ?? item['luasHa'] as num? ?? 0).toStringAsFixed(2)} Ha)',
              ),
              if (((item['rencanaMt2LuasHa'] as num?)?.toDouble() ?? 0) > 0)
                _detailRow(
                  'Rencana MT 2',
                  '${item['rencanaMt2Komoditas'] ?? '-'} (${(item['rencanaMt2LuasHa'] as num).toStringAsFixed(2)} Ha)',
                ),
              if (((item['rencanaMt3LuasHa'] as num?)?.toDouble() ?? 0) > 0)
                _detailRow(
                  'Rencana MT 3',
                  '${item['rencanaMt3Komoditas'] ?? '-'} (${(item['rencanaMt3LuasHa'] as num).toStringAsFixed(2)} Ha)',
                ),
              if (estUrea > 0 || estNpk > 0 || estOrg > 0)
                _detailRow(
                  'Estimasi Pupuk',
                  'Urea ${estUrea.toStringAsFixed(0)} kg • NPK ${estNpk.toStringAsFixed(0)} kg • Org ${estOrg.toStringAsFixed(0)} kg',
                ),
              if (item['diverifikasiOleh'] != null)
                _detailRow('Verifikasi PPL', item['diverifikasiOleh'].toString()),
              if (item['disetujuiOleh'] != null)
                _detailRow('Disahkan Dinas', item['disetujuiOleh'].toString()),
              if (item['catatan'] != null && item['catatan'].toString().isNotEmpty)
                _detailRow('Catatan', item['catatan'].toString()),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
                  child: const Text('Tutup'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 126,
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMain)),
          ),
        ],
      ),
    );
  }

  Widget _estBadge(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withAlpha(80)),
        ),
        child: Column(
          children: [
            Text(label, style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String label, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
      filled: true,
      fillColor: AppColors.background,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.primary, width: 1.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;
    final role = user?.role ?? UserRole.guest;
    final canCreatePengajuan = user?.hasPermission(AppPermissions.pengajuanErdkk) ?? true;
    final canVerifyPpl = user?.hasPermission(AppPermissions.verifikasiPpl) ??
        (role == UserRole.ppl || role == UserRole.admin);
    final canApproveDinas =
        user?.hasPermission(AppPermissions.pengesahanDinas) ?? (role == UserRole.admin);
    final canDelete = canApproveDinas || role == UserRole.poktan;
    final visibleItems = _filteredItems;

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
      floatingActionButton: canCreatePengajuan
          ? FloatingActionButton.extended(
              onPressed: _openCreatePengajuanSheet,
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_circle_outline_rounded),
              label: const Text('Ajukan e-RDKK', style: TextStyle(fontWeight: FontWeight.bold)),
            )
          : null,
      body: Column(
        children: [
          // Search & Filter Status
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(
              children: [
                TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    hintText: 'Cari nama pemilik, NIK, nomor berkas, atau desa...',
                    hintStyle: const TextStyle(fontSize: 13),
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: AppColors.background,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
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
              ],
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
                    : visibleItems.isEmpty
                        ? RefreshIndicator(
                            onRefresh: _fetchPengajuan,
                            child: ListView(
                              padding: const EdgeInsets.symmetric(horizontal: 28),
                              children: [
                                const SizedBox(height: 80),
                                const Icon(Icons.assignment_turned_in_outlined, size: 56, color: AppColors.textMuted),
                                const SizedBox(height: 12),
                                const Center(
                                  child: Text(
                                    'Belum Ada Berkas Pengajuan',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textMain),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Tekan tombol "+ Ajukan e-RDKK" di pojok kanan bawah untuk mendaftarkan usulan kuota pupuk bersubsidi baru ke Neon PostgreSQL.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.45),
                                ),
                                const SizedBox(height: 18),
                                Center(
                                  child: ElevatedButton.icon(
                                    onPressed: _openCreatePengajuanSheet,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primaryDark,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    ),
                                    icon: const Icon(Icons.add),
                                    label: const Text('Buat Pengajuan e-RDKK', style: TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _fetchPengajuan,
                            child: ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
                              itemCount: visibleItems.length,
                              itemBuilder: (ctx, idx) {
                                final item = visibleItems[idx];
                                final status = item['status']?.toString() ?? 'DIAJUKAN_POKTAN';
                                final poktan = item['poktan'] as Map<String, dynamic>?;
                                final statusColor = _statusColor(status);

                                return Card(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  elevation: 0,
                                  color: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: const BorderSide(color: AppColors.border),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => _showDetailSheet(item),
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
                                                  color: statusColor.withAlpha(25),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  _statusLabel(status),
                                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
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
                                          if (item['diverifikasiOleh'] != null || item['disetujuiOleh'] != null) ...[
                                            const SizedBox(height: 6),
                                            Text(
                                              item['disetujuiOleh'] != null
                                                  ? 'Disahkan: ${item['disetujuiOleh']}'
                                                  : 'Verifikasi: ${item['diverifikasiOleh']}',
                                              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                            ),
                                          ],

                                          // Tombol Aksi Verifikasi & Pengesahan Berbasis Peran
                                          if ((status == 'DIAJUKAN_POKTAN' && canVerifyPpl) ||
                                              (status == 'DIVERIFIKASI_PPL' && canApproveDinas) ||
                                              (status == 'DITOLAK' && canVerifyPpl) ||
                                              (canDelete && status != 'DISETUJUI_DINAS')) ...[
                                            const SizedBox(height: 12),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: [
                                                if (status == 'DIAJUKAN_POKTAN' && canVerifyPpl)
                                                  ElevatedButton.icon(
                                                    onPressed: () => _updateStatus(item, 'DIVERIFIKASI_PPL'),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: AppColors.accentBlue,
                                                      foregroundColor: Colors.white,
                                                      visualDensity: VisualDensity.compact,
                                                    ),
                                                    icon: const Icon(Icons.verified_outlined, size: 16),
                                                    label: const Text('Verifikasi PPL', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                                  ),
                                                if (status == 'DIVERIFIKASI_PPL' && canApproveDinas)
                                                  ElevatedButton.icon(
                                                    onPressed: () => _updateStatus(item, 'DISETUJUI_DINAS'),
                                                    style: ElevatedButton.styleFrom(
                                                      backgroundColor: AppColors.success,
                                                      foregroundColor: Colors.white,
                                                      visualDensity: VisualDensity.compact,
                                                    ),
                                                    icon: const Icon(Icons.task_alt_rounded, size: 16),
                                                    label: const Text('Sahkan SK Kuota', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                                  ),
                                                if ((status == 'DIAJUKAN_POKTAN' && canVerifyPpl) ||
                                                    (status == 'DIVERIFIKASI_PPL' && canApproveDinas))
                                                  OutlinedButton.icon(
                                                    onPressed: () => _updateStatus(item, 'DITOLAK'),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor: AppColors.danger,
                                                      side: BorderSide(color: AppColors.danger.withAlpha(130)),
                                                      visualDensity: VisualDensity.compact,
                                                    ),
                                                    icon: const Icon(Icons.cancel_outlined, size: 16),
                                                    label: const Text('Tolak', style: TextStyle(fontSize: 12)),
                                                  ),
                                                if (status == 'DITOLAK' && canVerifyPpl)
                                                  OutlinedButton.icon(
                                                    onPressed: () => _updateStatus(item, 'DIAJUKAN_POKTAN'),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor: AppColors.accentAmber,
                                                      side: const BorderSide(color: AppColors.accentAmber),
                                                      visualDensity: VisualDensity.compact,
                                                    ),
                                                    icon: const Icon(Icons.replay, size: 16),
                                                    label: const Text('Ajukan Ulang', style: TextStyle(fontSize: 12)),
                                                  ),
                                                if (canDelete && status != 'DISETUJUI_DINAS')
                                                  IconButton(
                                                    onPressed: () => _confirmDelete(item),
                                                    icon: const Icon(Icons.delete_outline, color: AppColors.danger, size: 20),
                                                    tooltip: 'Hapus Berkas',
                                                    visualDensity: VisualDensity.compact,
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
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
