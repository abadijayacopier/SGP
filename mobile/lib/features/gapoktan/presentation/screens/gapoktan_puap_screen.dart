import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/bluetooth_printer_service.dart';

/// Modul Gapoktan & Dana PUAP (LKM-A) — Sinkron Real-Time Neon PostgreSQL (Web & Android)
class GapoktanPuapScreen extends StatefulWidget {
  const GapoktanPuapScreen({super.key});

  @override
  State<GapoktanPuapScreen> createState() => _GapoktanPuapScreenState();
}

class _GapoktanPuapScreenState extends State<GapoktanPuapScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _picker = ImagePicker();

  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _gapoktanList = [];
  List<Map<String, dynamic>> _poktanOptions = [];
  String? _selectedId;

  List<Map<String, dynamic>> _pinjamanList = [];
  List<Map<String, dynamic>> _kasList = [];
  double _saldoKas = 0;
  String _statusFilter = 'SEMUA';
  bool _loadingSub = false;

  AuthUser? get _user => AuthSessionService.instance.currentUser;
  bool get _isAdmin => _user?.role == UserRole.admin;
  bool get _isGapoktan => _user?.role == UserRole.gapoktan;
  bool get _isPoktan => _user?.role == UserRole.poktan;
  bool get _canKelola =>
      _isAdmin ||
      _isGapoktan ||
      (_user?.hasPermission(AppPermissions.gapoktanKelola) ?? false);
  bool get _canTransaksi =>
      _isAdmin ||
      _isGapoktan ||
      (_user?.hasPermission(AppPermissions.puapTransaksi) ?? false);
  bool get _canAjukan => _canTransaksi || _isPoktan;
  String get _actor => _user?.name ?? 'Petugas';

  String get _scopeDesa {
    if (!_isGapoktan) return '';
    final raw = _user?.desa ?? '';
    return raw.replaceFirst(RegExp(r'^desa\s+', caseSensitive: false), '').trim();
  }

  Map<String, dynamic>? get _selected {
    if (_selectedId == null) return null;
    for (final g in _gapoktanList) {
      if (g['id']?.toString() == _selectedId) return g;
    }
    return _gapoktanList.isNotEmpty ? _gapoktanList.first : null;
  }

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _loadGapoktan();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  String _fmtRp(num? v) {
    final val = (v ?? 0).round();
    final neg = val < 0;
    final s = val.abs().toString();
    final formatted = s.replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
    return '${neg ? "-" : ""}Rp $formatted';
  }

  double _toDouble(dynamic v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '0') ?? 0;
  }

  int _toInt(dynamic v, [int def = 0]) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v?.toString() ?? '') ?? def;
  }

  String _extractError(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map) {
        final msg = data['error'] ?? data['message'];
        if (msg != null && msg.toString().trim().isNotEmpty) {
          return msg.toString().trim();
        }
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError) {
        return 'Koneksi ke server lambat atau terputus. Coba lagi.';
      }
      return 'Permintaan ditolak server (HTTP ${e.response?.statusCode ?? '-'}). Periksa isian Anda.';
    }
    return e.toString().replaceFirst('Exception: ', '');
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? const Color(0xFFE11D48) : AppColors.primaryDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<String?> _pickCompressedPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined, color: AppColors.primaryDark),
              title: const Text('Ambil Foto Kamera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: AppColors.accentBlue),
              title: const Text('Pilih dari Galeri'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return null;
    final xfile = await _picker.pickImage(source: source, imageQuality: 75);
    if (xfile == null) return null;
    final rawBytes = await xfile.readAsBytes();
    final decoded = img.decodeImage(rawBytes);
    if (decoded == null) {
      return 'data:image/jpeg;base64,${base64Encode(rawBytes)}';
    }
    final resized = decoded.width > 900
        ? img.copyResize(decoded, width: 900)
        : decoded;
    final jpg = Uint8List.fromList(img.encodeJpg(resized, quality: 65));
    return 'data:image/jpeg;base64,${base64Encode(jpg)}';
  }

  Future<void> _loadGapoktan() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final params = <String, dynamic>{'withOptions': '1'};
      if (_isGapoktan) {
        params['desa'] = _scopeDesa.isNotEmpty ? _scopeDesa : '__none__';
      }
      final res = await ApiClient.instance.get('/gapoktan', queryParameters: params);
      final body = res.data as Map<String, dynamic>;
      if (body['success'] != true) {
        throw Exception(body['error'] ?? 'Gagal memuat data Gapoktan');
      }
      var list = ((body['data'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (_isPoktan && (_user?.poktanId?.isNotEmpty ?? false)) {
        list = list.where((g) {
          final pks = (g['poktan'] as List?) ?? [];
          return pks.any((p) => p['id']?.toString() == _user!.poktanId);
        }).toList();
      }
      final opts = ((body['poktanOptions'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      String? nextId = _selectedId;
      if (nextId == null || !list.any((g) => g['id']?.toString() == nextId)) {
        nextId = list.isNotEmpty ? list.first['id']?.toString() : null;
      }

      if (!mounted) return;
      setState(() {
        _gapoktanList = list;
        _poktanOptions = opts;
        _selectedId = nextId;
        _loading = false;
      });
      if (nextId != null) {
        await _loadSubData(nextId);
      } else {
        setState(() {
          _pinjamanList = [];
          _kasList = [];
          _saldoKas = 0;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _extractError(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadSubData(String gapoktanId) async {
    setState(() => _loadingSub = true);
    try {
      final q = <String, dynamic>{'gapoktanId': gapoktanId, 'status': _statusFilter};
      if (_isPoktan && (_user?.poktanId?.isNotEmpty ?? false)) {
        q['poktanId'] = _user!.poktanId;
      }
      final results = await Future.wait([
        ApiClient.instance.get('/gapoktan/puap', queryParameters: q),
        ApiClient.instance.get('/gapoktan/kas', queryParameters: {'gapoktanId': gapoktanId}),
      ]);
      final pBody = results[0].data as Map<String, dynamic>;
      final kBody = results[1].data as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _pinjamanList = ((pBody['data'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _kasList = ((kBody['data'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _saldoKas = _toDouble(kBody['saldo']);
        _loadingSub = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingSub = false);
      _snack('Gagal memuat rincian: ${_extractError(e)}', error: true);
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'LUNAS':
      case 'DICAIRKAN':
        return AppColors.primaryDark;
      case 'DISETUJUI':
        return const Color(0xFF0F766E);
      case 'DIREKOMENDASI':
        return AppColors.accentBlue;
      case 'DICAIRKAN_SEBAGIAN':
      case 'MENUNGGAK':
        return AppColors.accentAmber;
      case 'MACET':
      case 'DITOLAK':
        return const Color(0xFFE11D48);
      default:
        return AppColors.textMuted;
    }
  }

  String _skemaLabel(String? s) {
    switch (s) {
      case 'BUNGA':
        return 'Pinjaman Berjasa';
      case 'BAGI_HASIL':
        return 'Bagi Hasil (Syariah)';
      default:
        return 'Yarnen (Bayar Panen)';
    }
  }

  String _basisLabel(String? s) {
    switch (s) {
      case 'PER_BULAN':
        return '% / bulan';
      case 'PER_MUSIM':
        return '% / musim';
      default:
        return '% flat total';
    }
  }

  String _polaLabel(String? s) {
    switch (s) {
      case 'BULANAN':
        return 'Angsuran Bulanan';
      case 'FLEKSIBEL':
        return 'Cicilan Fleksibel';
      default:
        return 'Sekali Lunas Saat Panen';
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _selected;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F766E),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gapoktan & Dana PUAP', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text('Aturan & Pencairan per Desa (Neon Live)', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Muat Ulang',
            onPressed: _loadGapoktan,
          ),
          if (_isAdmin)
            IconButton(
              icon: const Icon(Icons.add_business_rounded),
              tooltip: 'Tambah Gapoktan Desa',
              onPressed: () => _openGapoktanForm(null),
            ),
        ],
        bottom: g == null
            ? null
            : TabBar(
                controller: _tabCtrl,
                indicatorColor: Colors.white,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                tabs: const [
                  Tab(text: 'Pinjaman'),
                  Tab(text: 'Aturan'),
                  Tab(text: 'Kas'),
                  Tab(text: 'Profil'),
                ],
              ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF0F766E)))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFE11D48)),
                        const SizedBox(height: 12),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(onPressed: _loadGapoktan, child: const Text('Coba Lagi')),
                      ],
                    ),
                  ),
                )
              : _gapoktanList.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.account_balance_rounded, size: 54, color: Color(0xFF0F766E)),
                            const SizedBox(height: 12),
                            const Text(
                              'Belum ada Gapoktan terdaftar',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _isGapoktan && _scopeDesa.isEmpty
                                  ? 'Wilayah desa akun Anda belum diisi. Minta Admin mengisi wilayah desa pada akun Anda.'
                                  : 'Tambahkan Gapoktan per desa untuk mulai mengelola dana PUAP.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                            ),
                            if (_isAdmin) ...[
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryDark,
                                  foregroundColor: Colors.white,
                                ),
                                onPressed: () => _openGapoktanForm(null),
                                icon: const Icon(Icons.add),
                                label: const Text('Tambah Gapoktan Desa'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        _buildGapoktanStrip(),
                        if (g != null && g['aturanBelumDiatur'] == true)
                          Container(
                            width: double.infinity,
                            color: const Color(0xFFFEF3C7),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            child: const Row(
                              children: [
                                Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB45309)),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Aturan PUAP desa belum disimpan. Simpan di tab Aturan sebelum mengajukan pinjaman.',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF92400E), fontWeight: FontWeight.w600),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: TabBarView(
                            controller: _tabCtrl,
                            children: [
                              _buildPinjamanTab(g!),
                              _buildAturanTab(g),
                              _buildKasTab(g),
                              _buildProfilTab(g),
                            ],
                          ),
                        ),
                      ],
                    ),
    );
  }

  Widget _buildGapoktanStrip() {
    return Container(
      color: const Color(0xFF0F766E),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: SizedBox(
        height: 76,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _gapoktanList.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (ctx, i) {
            final g = _gapoktanList[i];
            final active = g['id']?.toString() == _selectedId;
            final ring = (g['ringkasan'] as Map?) ?? {};
            return GestureDetector(
              onTap: () {
                final id = g['id']?.toString();
                if (id != null && id != _selectedId) {
                  setState(() => _selectedId = id);
                  _loadSubData(id);
                }
              },
              child: Container(
                width: 210,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: active ? Colors.white : Colors.white.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Desa ${g['desa'] ?? '-'}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: active ? const Color(0xFF0F766E) : Colors.white70,
                      ),
                    ),
                    Text(
                      g['nama']?.toString() ?? '-',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: active ? const Color(0xFF0F172A) : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Kas ${_fmtRp(_toDouble(ring['saldoKas']))} · ${ring['pinjamanAktif'] ?? 0} aktif',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        color: active ? AppColors.textMuted : Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== TAB 1: PINJAMAN ====================
  Widget _buildPinjamanTab(Map<String, dynamic> g) {
    final ring = (g['ringkasan'] as Map?) ?? {};
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              _statCard('Saldo Kas', _fmtRp(_toDouble(ring['saldoKas'])), AppColors.primaryDark),
              const SizedBox(width: 8),
              _statCard('Dana Beredar', _fmtRp(_toDouble(ring['danaBeredar'])), AppColors.accentBlue),
              const SizedBox(width: 8),
              _statCard('Jasa PUAP', _fmtRp(_toDouble(ring['pendapatanJasa'])), const Color(0xFF0F766E)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _statusFilter,
                  isDense: true,
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                  items: const [
                    'SEMUA',
                    'DIAJUKAN',
                    'DIREKOMENDASI',
                    'DISETUJUI',
                    'DICAIRKAN_SEBAGIAN',
                    'DICAIRKAN',
                    'MENUNGGAK',
                    'MACET',
                    'LUNAS',
                    'DITOLAK',
                  ]
                      .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' '), style: const TextStyle(fontSize: 12))))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _statusFilter = v);
                      _loadSubData(g['id'].toString());
                    }
                  },
                ),
              ),
              if (_canAjukan && g['aturanBelumDiatur'] != true) ...[
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryDark,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _openPengajuanSheet(g),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Ajukan', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _loadingSub
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF0F766E)))
              : RefreshIndicator(
                  onRefresh: () => _loadSubData(g['id'].toString()),
                  child: _pinjamanList.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 64),
                            Center(child: Text('Belum ada data pinjaman PUAP.', style: TextStyle(color: AppColors.textMuted, fontSize: 13))),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: _pinjamanList.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (ctx, i) {
                            final p = _pinjamanList[i];
                            final st = p['status']?.toString() ?? 'DIAJUKAN';
                            final stColor = _statusColor(st);
                            final nominal = _toDouble(p['nominalDisetujui']) > 0
                                ? _toDouble(p['nominalDisetujui'])
                                : _toDouble(p['nominalDiajukan']);
                            final sisa = _toDouble(p['sisaKewajiban']);
                            return InkWell(
                              onTap: () => _openDetailSheet(g, p['id'].toString()),
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: const Color(0xFFE2E8F0)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            p['petaniNama']?.toString() ?? '-',
                                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: stColor.withOpacity(0.12),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            st.replaceAll('_', ' '),
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: stColor),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${p['noBerkas']} · ${p['poktanNama'] ?? '-'} · ${p['jalur'] == 'KOLEKTIF_POKTAN' ? 'Kolektif Poktan' : 'Langsung Petani'}',
                                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('Pokok: ${_fmtRp(nominal)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                        if (_toDouble(p['totalKewajiban']) > 0)
                                          Text(
                                            'Sisa: ${_fmtRp(sisa)}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color: sisa > 0 ? const Color(0xFFB45309) : AppColors.primaryDark,
                                            ),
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
    );
  }

  // ==================== SHEET: PENGAJUAN BARU ====================
  Future<void> _openPengajuanSheet(Map<String, dynamic> g) async {
    final aturan = Map<String, dynamic>.from((g['aturan'] as Map?) ?? {});
    final jalurList = ((aturan['jalurPencairan'] as List?) ?? ['LANGSUNG']).map((e) => e.toString()).toList();
    final rawPoktan = ((g['poktan'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final poktans = _isPoktan && (_user?.poktanId?.isNotEmpty ?? false)
        ? rawPoktan.where((p) => p['id']?.toString() == _user!.poktanId).toList()
        : rawPoktan;

    String jalur = jalurList.first;
    String? poktanId = poktans.isNotEmpty ? poktans.first['id']?.toString() : null;
    List<Map<String, dynamic>> petaniList = [];
    String? petaniId;
    final nomCtrl = TextEditingController(text: _toInt(aturan['plafonMin'], 500000).toString());
    final tenorCtrl = TextEditingController(text: _toInt(aturan['tenorDefault'], 4).toString());
    final tujuanCtrl = TextEditingController();
    final agunanCtrl = TextEditingController();
    String fotoKtp = '';
    Map<String, dynamic>? simulasi;
    bool saving = false;

    Future<void> fetchPetani(String pid, void Function(void Function()) setSt) async {
      try {
        final r = await ApiClient.instance.get('/petani', queryParameters: {'poktanId': pid});
        final list = ((r.data['data'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        setSt(() {
          petaniList = list;
          petaniId = null;
        });
      } catch (_) {}
    }

    Future<void> fetchSim(void Function(void Function()) setSt) async {
      final nom = double.tryParse(nomCtrl.text) ?? 0;
      final ten = int.tryParse(tenorCtrl.text) ?? _toInt(aturan['tenorDefault'], 4);
      if (nom <= 0) return;
      try {
        final r = await ApiClient.instance.get('/gapoktan/aturan', queryParameters: {
          'gapoktanId': g['id'],
          'nominal': nom.round(),
          'tenor': ten,
        });
        setSt(() => simulasi = r.data['data']?['simulasi'] as Map<String, dynamic>?);
      } catch (_) {}
    }

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          if (poktanId != null && petaniList.isEmpty) {
            fetchPetani(poktanId!, setSt);
            fetchSim(setSt);
          }
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Ajukan Pinjaman PUAP · ${g['nama']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: jalur,
                    decoration: _inputDeco('Jalur Pencairan'),
                    items: jalurList
                        .map((j) => DropdownMenuItem(value: j, child: Text(j == 'KOLEKTIF_POKTAN' ? 'Kolektif via Ketua Poktan' : 'Langsung ke Petani')))
                        .toList(),
                    onChanged: (v) => setSt(() => jalur = v ?? jalur),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: poktanId,
                    decoration: _inputDeco('Poktan'),
                    items: poktans
                        .map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text('${p['nama']} (${p['ketua']})')))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setSt(() => poktanId = v);
                        fetchPetani(v, setSt);
                      }
                    },
                  ),
                  if (jalur == 'LANGSUNG') ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: petaniId,
                      decoration: _inputDeco('Petani Penerima'),
                      items: petaniList
                          .map((p) => DropdownMenuItem(value: p['id'].toString(), child: Text('${p['nama']} (${p['nik']})', overflow: TextOverflow.ellipsis)))
                          .toList(),
                      onChanged: (v) => setSt(() => petaniId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: nomCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _inputDeco('Nominal (Rp)'),
                          onChanged: (_) => fetchSim(setSt),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: tenorCtrl,
                          keyboardType: TextInputType.number,
                          decoration: _inputDeco('Tenor (bln)'),
                          onChanged: (_) => fetchSim(setSt),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(controller: tujuanCtrl, decoration: _inputDeco('Tujuan Usaha Tani')),
                  const SizedBox(height: 10),
                  TextField(controller: agunanCtrl, decoration: _inputDeco('Agunan (${aturan['agunan'] ?? 'TANPA'})')),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          final f = await _pickCompressedPhoto();
                          if (f != null) setSt(() => fotoKtp = f);
                        },
                        icon: const Icon(Icons.badge_outlined, size: 16),
                        label: Text(fotoKtp.isEmpty ? 'Foto KTP (Opsional)' : 'Foto KTP Siap'),
                      ),
                    ],
                  ),
                  if (simulasi != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Simulasi Aturan Desa ${g['desa']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                          Text('Jasa: ${_fmtRp(_toDouble(simulasi!['jasa']))} · Admin: ${_fmtRp(_toDouble(simulasi!['biayaAdmin']))}', style: const TextStyle(fontSize: 11)),
                          Text('Total Kewajiban: ${_fmtRp(_toDouble(simulasi!['totalKewajiban']))}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: saving
                          ? null
                          : () async {
                              setSt(() => saving = true);
                              try {
                                final r = await ApiClient.instance.post('/gapoktan/puap', data: {
                                  'gapoktanId': g['id'],
                                  'jalur': jalur,
                                  'poktanId': poktanId ?? '',
                                  'petaniId': petaniId ?? '',
                                  'nominal': double.tryParse(nomCtrl.text) ?? 0,
                                  'tenorBulan': int.tryParse(tenorCtrl.text) ?? _toInt(aturan['tenorDefault'], 4),
                                  'tujuan': tujuanCtrl.text.trim(),
                                  'agunan': agunanCtrl.text.trim(),
                                  'fotoKtp': fotoKtp,
                                  'oleh': _actor,
                                });
                                if (r.data['success'] != true) {
                                  throw Exception(r.data['error'] ?? 'Gagal mengajukan');
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                _snack('Pengajuan PUAP berhasil dikirim');
                                await _loadGapoktan();
                              } catch (e) {
                                setSt(() => saving = false);
                                _snack(_extractError(e), error: true);
                              }
                            },
                      child: Text(saving ? 'Menyimpan...' : 'Kirim Pengajuan'),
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

  // ==================== SHEET: DETAIL PINJAMAN ====================
  Future<void> _openDetailSheet(Map<String, dynamic> g, String pinjamanId) async {
    Map<String, dynamic>? detail;
    try {
      final r = await ApiClient.instance.get('/gapoktan/puap', queryParameters: {'id': pinjamanId});
      if (r.data['success'] == true) {
        detail = Map<String, dynamic>.from(r.data['data'] as Map);
      }
    } catch (e) {
      _snack('Gagal memuat detail: ${_extractError(e)}', error: true);
      return;
    }
    if (detail == null || !mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        var d = detail!;
        final aturan = Map<String, dynamic>.from((d['aturan'] as Map?) ?? (g['aturan'] as Map?) ?? {});
        final bentukList = ((aturan['bentukPencairan'] as List?) ?? ['TUNAI']).map((e) => e.toString()).toList();
        final sisaCair = _toDouble(d['nominalDisetujui']) - _toDouble(d['totalDicairkan']);

        final cairNomCtrl = TextEditingController(text: sisaCair.round().toString());
        final saprodiCtrl = TextEditingController();
        String cairMetode = bentukList.first;
        String fotoSerah = '';

        final bayarCtrl = TextEditingController();
        final dendaCtrl = TextEditingController(text: '0');
        String bayarMetode = 'TUNAI';
        bool busy = false;

        Future<void> reloadDetail(void Function(void Function()) setSt) async {
          final r = await ApiClient.instance.get('/gapoktan/puap', queryParameters: {'id': pinjamanId});
          if (r.data['success'] == true) {
            setSt(() {
              d = Map<String, dynamic>.from(r.data['data'] as Map);
              final s = _toDouble(d['nominalDisetujui']) - _toDouble(d['totalDicairkan']);
              cairNomCtrl.text = s.round().toString();
            });
          }
          await _loadGapoktan();
        }

        return StatefulBuilder(
          builder: (ctx, setSt) {
            final st = d['status']?.toString() ?? 'DIAJUKAN';
            final pencairan = ((d['pencairan'] as List?) ?? []).cast<Map>();
            final angsuran = ((d['angsuran'] as List?) ?? []).cast<Map>();
            final isActiveLoan = ['DICAIRKAN', 'DICAIRKAN_SEBAGIAN', 'MENUNGGAK', 'MACET'].contains(st);

            Future<void> doPatch(Map<String, dynamic> payload, String okMsg) async {
              setSt(() => busy = true);
              try {
                final r = await ApiClient.instance.patch('/gapoktan/puap', data: {
                  'id': pinjamanId,
                  'oleh': _actor,
                  ...payload,
                });
                if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                _snack(okMsg);
                await reloadDetail(setSt);
              } catch (e) {
                _snack(_extractError(e), error: true);
              } finally {
                setSt(() => busy = false);
              }
            }

            return DraggableScrollableSheet(
              initialChildSize: 0.85,
              minChildSize: 0.5,
              maxChildSize: 0.95,
              expand: false,
              builder: (_, sc) => ListView(
                controller: sc,
                padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d['petaniNama']?.toString() ?? '-', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                            Text('${d['noBerkas']} · ${d['poktanNama'] ?? '-'}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _statusColor(st).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(st.replaceAll('_', ' '), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _statusColor(st))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _miniChip('Diajukan', _fmtRp(_toDouble(d['nominalDiajukan']))),
                      _miniChip('Disetujui', _fmtRp(_toDouble(d['nominalDisetujui']))),
                      _miniChip('Dicairkan', _fmtRp(_toDouble(d['totalDicairkan']))),
                      _miniChip('Kewajiban', _fmtRp(_toDouble(d['totalKewajiban']))),
                      _miniChip('Dibayar', _fmtRp(_toDouble(d['totalDibayar']))),
                      _miniChip('Sisa', _fmtRp(_toDouble(d['sisaKewajiban']))),
                      _miniChip('Jatuh Tempo', (d['jatuhTempo']?.toString().isNotEmpty ?? false) ? d['jatuhTempo'].toString() : '-'),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Aksi Status
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (st == 'DIAJUKAN' && (_canTransaksi || _isPoktan))
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: AppColors.accentBlue, foregroundColor: Colors.white),
                          onPressed: busy ? null : () => doPatch({'aksi': 'REKOMENDASI'}, 'Direkomendasikan Ketua Poktan'),
                          child: const Text('Rekomendasi Poktan', style: TextStyle(fontSize: 12)),
                        ),
                      if (['DIAJUKAN', 'DIREKOMENDASI'].contains(st) && _canTransaksi)
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
                          onPressed: busy
                              ? null
                              : () async {
                                  final c = TextEditingController(text: _toDouble(d['nominalDiajukan']).round().toString());
                                  final ok = await showDialog<bool>(
                                    context: ctx,
                                    builder: (dctx) => AlertDialog(
                                      title: const Text('Setujui Pinjaman PUAP'),
                                      content: TextField(
                                        controller: c,
                                        keyboardType: TextInputType.number,
                                        decoration: const InputDecoration(labelText: 'Nominal Disetujui (Rp)'),
                                      ),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(dctx, false), child: const Text('Batal')),
                                        ElevatedButton(onPressed: () => Navigator.pop(dctx, true), child: const Text('Setujui')),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    await doPatch({
                                      'aksi': 'SETUJUI',
                                      'nominalDisetujui': double.tryParse(c.text) ?? _toDouble(d['nominalDiajukan']),
                                      'tenorBulan': _toInt(d['tenorBulan'], 4),
                                    }, 'Pinjaman disetujui Gapoktan');
                                  }
                                },
                          child: const Text('Setujui Gapoktan', style: TextStyle(fontSize: 12)),
                        ),
                      if (['DIAJUKAN', 'DIREKOMENDASI', 'DISETUJUI'].contains(st) && _canTransaksi)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFE11D48)),
                          onPressed: busy ? null : () => doPatch({'aksi': 'TOLAK', 'catatan': 'Ditolak pengurus'}, 'Pengajuan ditolak'),
                          child: const Text('Tolak', style: TextStyle(fontSize: 12)),
                        ),
                      if (isActiveLoan && _canTransaksi && st != 'MENUNGGAK')
                        OutlinedButton(
                          onPressed: busy ? null : () => doPatch({'aksi': 'TANDAI', 'status': 'MENUNGGAK'}, 'Ditandai menunggak'),
                          child: const Text('Tandai Menunggak', style: TextStyle(fontSize: 11)),
                        ),
                      if (isActiveLoan && _canTransaksi && st != 'MACET')
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFE11D48)),
                          onPressed: busy ? null : () => doPatch({'aksi': 'TANDAI', 'status': 'MACET'}, 'Ditandai macet'),
                          child: const Text('Tandai Macet', style: TextStyle(fontSize: 11)),
                        ),
                      if (['MENUNGGAK', 'MACET'].contains(st) && _canTransaksi)
                        OutlinedButton(
                          onPressed: busy ? null : () => doPatch({'aksi': 'TANDAI', 'status': 'NORMAL'}, 'Dikembalikan normal'),
                          child: const Text('Normalkan', style: TextStyle(fontSize: 11)),
                        ),
                    ],
                  ),

                  // Form Pencairan
                  if (['DISETUJUI', 'DICAIRKAN_SEBAGIAN'].contains(st) && _canTransaksi) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Pencairan Termin ke-${pencairan.length + 1}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppColors.primaryDark)),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: cairNomCtrl,
                                  enabled: aturan['izinkanTermin'] == true,
                                  keyboardType: TextInputType.number,
                                  decoration: _inputDeco('Nominal Cair'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: DropdownButtonFormField<String>(
                                  value: cairMetode,
                                  decoration: _inputDeco('Bentuk'),
                                  items: bentukList.map((b) => DropdownMenuItem(value: b, child: Text(b))).toList(),
                                  onChanged: (v) => setSt(() => cairMetode = v ?? cairMetode),
                                ),
                              ),
                            ],
                          ),
                          if (cairMetode == 'SAPRODI') ...[
                            const SizedBox(height: 8),
                            TextField(controller: saprodiCtrl, decoration: _inputDeco('Rincian Saprodi (benih/pupuk/pestisida)')),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: () async {
                                  final f = await _pickCompressedPhoto();
                                  if (f != null) setSt(() => fotoSerah = f);
                                },
                                icon: const Icon(Icons.camera_alt_outlined, size: 16),
                                label: Text(fotoSerah.isEmpty
                                    ? 'Foto Serah Terima${aturan['wajibFotoSerahTerima'] == true ? ' *' : ''}'
                                    : 'Foto Siap'),
                              ),
                              const Spacer(),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
                                onPressed: busy
                                    ? null
                                    : () => doPatch({
                                          'aksi': 'CAIRKAN',
                                          'nominal': double.tryParse(cairNomCtrl.text) ?? 0,
                                          'metode': cairMetode,
                                          'rincianSaprodi': saprodiCtrl.text.trim(),
                                          'fotoSerah': fotoSerah,
                                        }, 'Dana PUAP berhasil dicairkan'),
                                child: const Text('Cairkan'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Form Angsuran
                  if (isActiveLoan && _canTransaksi && _toDouble(d['sisaKewajiban']) > 0) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFBAE6FD)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Catat Angsuran / Pelunasan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0369A1))),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(child: TextField(controller: bayarCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Setoran (Rp)'))),
                              const SizedBox(width: 8),
                              SizedBox(width: 95, child: TextField(controller: dendaCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Denda'))),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              DropdownButton<String>(
                                value: bayarMetode,
                                items: const [
                                  DropdownMenuItem(value: 'TUNAI', child: Text('Tunai')),
                                  DropdownMenuItem(value: 'TRANSFER', child: Text('Transfer')),
                                  DropdownMenuItem(value: 'GABAH', child: Text('Gabah')),
                                ],
                                onChanged: (v) => setSt(() => bayarMetode = v ?? 'TUNAI'),
                              ),
                              const Spacer(),
                              TextButton(
                                onPressed: () => setSt(() => bayarCtrl.text = _toDouble(d['sisaKewajiban']).round().toString()),
                                child: const Text('Lunasi Semua'),
                              ),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: AppColors.accentBlue, foregroundColor: Colors.white),
                                onPressed: busy
                                    ? null
                                    : () async {
                                        setSt(() => busy = true);
                                        try {
                                          final r = await ApiClient.instance.post('/gapoktan/puap/angsuran', data: {
                                            'pinjamanId': pinjamanId,
                                            'nominal': double.tryParse(bayarCtrl.text) ?? 0,
                                            'denda': double.tryParse(dendaCtrl.text) ?? 0,
                                            'metode': bayarMetode,
                                            'penerima': _actor,
                                          });
                                          if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                                          bayarCtrl.clear();
                                          dendaCtrl.text = '0';
                                          _snack('Angsuran tersimpan');
                                          await reloadDetail(setSt);
                                        } catch (e) {
                                          _snack(_extractError(e), error: true);
                                        } finally {
                                          setSt(() => busy = false);
                                        }
                                      },
                                child: const Text('Simpan'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],

                  // Riwayat Pencairan + Thermal Print
                  if (pencairan.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const Text('Riwayat Pencairan', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                    ...pencairan.map((c) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('Termin ${c['termin_ke']} · ${_fmtRp(_toDouble(c['nominal']))} (${c['metode']})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          subtitle: Text('${c['tanggal']}${c['rincian_saprodi'] != null && c['rincian_saprodi'].toString().isNotEmpty ? ' · ${c['rincian_saprodi']}' : ''}', style: const TextStyle(fontSize: 11)),
                          trailing: IconButton(
                            icon: const Icon(Icons.print_rounded, color: AppColors.primaryDark, size: 20),
                            tooltip: 'Cetak Thermal',
                            onPressed: () => _printThermalPencairan(g, d, Map<String, dynamic>.from(c)),
                          ),
                        )),
                  ],

                  // Riwayat Angsuran + Thermal Print
                  if (angsuran.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    const Text('Riwayat Angsuran', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                    ...angsuran.map((a) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text('${a['no_kuitansi']} · ${_fmtRp(_toDouble(a['total']))}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                          subtitle: Text('${a['tanggal']} · Pokok ${_fmtRp(_toDouble(a['pokok']))} + Jasa ${_fmtRp(_toDouble(a['jasa']))}', style: const TextStyle(fontSize: 11)),
                          trailing: IconButton(
                            icon: const Icon(Icons.print_rounded, color: AppColors.accentBlue, size: 20),
                            tooltip: 'Cetak Kuitansi Thermal',
                            onPressed: () => _printThermalAngsuran(g, d, Map<String, dynamic>.from(a)),
                          ),
                        )),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _printThermalPencairan(Map<String, dynamic> g, Map<String, dynamic> d, Map<String, dynamic> c) async {
    final res = await BluetoothPrinterService.instance.printKuitansiPuap(
      judul: 'Kuitansi Pencairan PUAP',
      namaGapoktan: g['nama']?.toString() ?? 'Gapoktan',
      desa: g['desa']?.toString() ?? '-',
      rincian: [
        MapEntry('No. Berkas', d['noBerkas']?.toString() ?? '-'),
        MapEntry('Tanggal', c['tanggal']?.toString() ?? '-'),
        MapEntry('Penerima', d['petaniNama']?.toString() ?? '-'),
        MapEntry('Poktan', d['poktanNama']?.toString() ?? '-'),
        MapEntry('Termin', 'Termin ke-${c['termin_ke']}'),
        MapEntry('Bentuk', c['metode']?.toString() ?? 'TUNAI'),
        MapEntry('Admin', _fmtRp(_toDouble(c['biaya_admin']))),
        MapEntry('Petugas', c['petugas']?.toString() ?? _actor),
      ],
      totalLabel: 'CAIR',
      totalValue: _fmtRp(_toDouble(c['nominal'])),
      catatan: c['rincian_saprodi']?.toString(),
    );
    _snack(res['message']?.toString() ?? 'Selesai mencetak', error: res['success'] != true);
  }

  Future<void> _printThermalAngsuran(Map<String, dynamic> g, Map<String, dynamic> d, Map<String, dynamic> a) async {
    final res = await BluetoothPrinterService.instance.printKuitansiPuap(
      judul: 'Kuitansi Angsuran PUAP',
      namaGapoktan: g['nama']?.toString() ?? 'Gapoktan',
      desa: g['desa']?.toString() ?? '-',
      rincian: [
        MapEntry('Kuitansi', a['no_kuitansi']?.toString() ?? '-'),
        MapEntry('No. Berkas', d['noBerkas']?.toString() ?? '-'),
        MapEntry('Tanggal', a['tanggal']?.toString() ?? '-'),
        MapEntry('Penyetor', d['petaniNama']?.toString() ?? '-'),
        MapEntry('Pokok', _fmtRp(_toDouble(a['pokok']))),
        MapEntry('Jasa/Bagi', _fmtRp(_toDouble(a['jasa']))),
        if (_toDouble(a['denda']) > 0) MapEntry('Denda', _fmtRp(_toDouble(a['denda']))),
        MapEntry('Sisa', _fmtRp(_toDouble(d['sisaKewajiban']))),
        MapEntry('Penerima', a['penerima']?.toString() ?? _actor),
      ],
      totalLabel: 'TOTAL BAYAR',
      totalValue: _fmtRp(_toDouble(a['total'])),
    );
    _snack(res['message']?.toString() ?? 'Selesai mencetak', error: res['success'] != true);
  }

  // ==================== TAB 2: ATURAN PUAP DESA ====================
  Widget _buildAturanTab(Map<String, dynamic> g) {
    final a = Map<String, dynamic>.from((g['aturan'] as Map?) ?? {});
    final shu = Map<String, dynamic>.from((a['shu'] as Map?) ?? {});
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('Aturan PUAP Desa ${g['desa']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  Text('v${g['aturanVersi'] ?? 0}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                ],
              ),
              const Divider(height: 18),
              _kv('Skema Akad', _skemaLabel(a['skema']?.toString())),
              _kv('Tarif Jasa', '${a['tarifPersen'] ?? 0}${_basisLabel(a['basisTarif']?.toString())}'),
              _kv('Biaya Admin / Denda', '${a['biayaAdminPersen'] ?? 0}% / ${a['dendaPersenPerBulan'] ?? 0}% per bln'),
              _kv('Plafon Pinjaman', '${_fmtRp(_toDouble(a['plafonMin']))} – ${_fmtRp(_toDouble(a['plafonMaks']))}'),
              _kv('Jalur Pencairan', ((a['jalurPencairan'] as List?) ?? []).join(', ')),
              _kv('Bentuk Pencairan', ((a['bentukPencairan'] as List?) ?? []).join(', ')),
              _kv('Pencairan Bertahap', a['izinkanTermin'] == true ? 'Ya (maks ${a['maksTermin']} termin)' : 'Sekali cair penuh'),
              _kv('Pola Angsuran', '${_polaLabel(a['polaAngsuran']?.toString())} (default ${a['tenorDefault']} bln, maks ${a['tenorMaks']} bln)'),
              _kv('Agunan', a['agunan']?.toString() ?? 'TANPA'),
              _kv('Rekomendasi Poktan', a['wajibRekomendasiPoktan'] == true ? 'Wajib' : 'Tidak wajib'),
              _kv('Foto Serah Terima', a['wajibFotoSerahTerima'] == true ? 'Wajib' : 'Opsional'),
              _kv('Alokasi SHU', 'Modal ${shu['modalBergulir'] ?? 50}% · Pengelola ${shu['pengelola'] ?? 20}% · Poktan ${shu['kasPoktan'] ?? 20}% · Sosial ${shu['sosial'] ?? 10}%'),
              if ((a['catatan']?.toString().isNotEmpty ?? false)) ...[
                const SizedBox(height: 8),
                Text('AD/ART: ${a['catatan']}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
              ],
              if (_canKelola) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F766E),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => _openEditAturanSheet(g),
                    icon: const Icon(Icons.tune_rounded, size: 16),
                    label: const Text('Ubah Aturan PUAP Desa'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openEditAturanSheet(Map<String, dynamic> g) async {
    final a = Map<String, dynamic>.from((g['aturan'] as Map?) ?? {});
    String skema = a['skema']?.toString() ?? 'YARNEN';
    String basis = a['basisTarif']?.toString() ?? 'PER_MUSIM';
    String pola = a['polaAngsuran']?.toString() ?? 'SEKALI_PANEN';
    String agunan = a['agunan']?.toString() ?? 'TANPA';
    bool izinkanTermin = a['izinkanTermin'] == true;
    bool wajibRekom = a['wajibRekomendasiPoktan'] != false;
    bool wajibFoto = a['wajibFotoSerahTerima'] != false;
    final jalur = ((a['jalurPencairan'] as List?) ?? ['LANGSUNG']).map((e) => e.toString()).toSet();
    final bentuk = ((a['bentukPencairan'] as List?) ?? ['TUNAI']).map((e) => e.toString()).toSet();

    final tarifCtrl = TextEditingController(text: '${a['tarifPersen'] ?? 5}');
    final adminCtrl = TextEditingController(text: '${a['biayaAdminPersen'] ?? 0}');
    final dendaCtrl = TextEditingController(text: '${a['dendaPersenPerBulan'] ?? 0}');
    final minCtrl = TextEditingController(text: '${_toInt(a['plafonMin'], 500000)}');
    final maxCtrl = TextEditingController(text: '${_toInt(a['plafonMaks'], 5000000)}');
    final tenorDefCtrl = TextEditingController(text: '${_toInt(a['tenorDefault'], 4)}');
    final tenorMaxCtrl = TextEditingController(text: '${_toInt(a['tenorMaks'], 12)}');
    final maksTerminCtrl = TextEditingController(text: '${_toInt(a['maksTermin'], 2)}');
    final catatanCtrl = TextEditingController(text: a['catatan']?.toString() ?? '');
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Atur Aturan PUAP · Desa ${g['desa']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: skema,
                  decoration: _inputDeco('Skema Akad'),
                  items: const [
                    DropdownMenuItem(value: 'YARNEN', child: Text('Yarnen (Bayar Setelah Panen)')),
                    DropdownMenuItem(value: 'BUNGA', child: Text('Pinjaman Berjasa')),
                    DropdownMenuItem(value: 'BAGI_HASIL', child: Text('Bagi Hasil (Syariah)')),
                  ],
                  onChanged: (v) => setSt(() => skema = v ?? skema),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: tarifCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Tarif (%)'))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: basis,
                        decoration: _inputDeco('Basis'),
                        items: const [
                          DropdownMenuItem(value: 'PER_MUSIM', child: Text('Per Musim')),
                          DropdownMenuItem(value: 'PER_BULAN', child: Text('Per Bulan')),
                          DropdownMenuItem(value: 'FLAT_TOTAL', child: Text('Flat Total')),
                        ],
                        onChanged: (v) => setSt(() => basis = v ?? basis),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: adminCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Admin (%)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: dendaCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Denda (%/bln)'))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Plafon Min (Rp)'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: maxCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Plafon Maks (Rp)'))),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: pola,
                  decoration: _inputDeco('Pola Angsuran'),
                  items: const [
                    DropdownMenuItem(value: 'SEKALI_PANEN', child: Text('Sekali Lunas Saat Panen')),
                    DropdownMenuItem(value: 'BULANAN', child: Text('Angsuran Bulanan')),
                    DropdownMenuItem(value: 'FLEKSIBEL', child: Text('Fleksibel')),
                  ],
                  onChanged: (v) => setSt(() => pola = v ?? pola),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: tenorDefCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Tenor Default'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: tenorMaxCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Tenor Maks'))),
                  ],
                ),
                const SizedBox(height: 8),
                const Text('Jalur Pencairan:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                Wrap(
                  spacing: 6,
                  children: ['LANGSUNG', 'KOLEKTIF_POKTAN'].map((k) {
                    final sel = jalur.contains(k);
                    return FilterChip(
                      label: Text(k == 'LANGSUNG' ? 'Langsung Petani' : 'Kolektif Poktan', style: const TextStyle(fontSize: 11)),
                      selected: sel,
                      onSelected: (v) => setSt(() {
                        if (v) {
                          jalur.add(k);
                        } else if (jalur.length > 1) {
                          jalur.remove(k);
                        }
                      }),
                    );
                  }).toList(),
                ),
                const Text('Bentuk Pencairan:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                Wrap(
                  spacing: 6,
                  children: ['TUNAI', 'TRANSFER', 'SAPRODI'].map((k) {
                    final sel = bentuk.contains(k);
                    return FilterChip(
                      label: Text(k, style: const TextStyle(fontSize: 11)),
                      selected: sel,
                      onSelected: (v) => setSt(() {
                        if (v) {
                          bentuk.add(k);
                        } else if (bentuk.length > 1) {
                          bentuk.remove(k);
                        }
                      }),
                    );
                  }).toList(),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Izinkan Pencairan Bertahap (Termin)', style: TextStyle(fontSize: 12)),
                  value: izinkanTermin,
                  onChanged: (v) => setSt(() => izinkanTermin = v),
                ),
                if (izinkanTermin)
                  TextField(controller: maksTerminCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Maks Jumlah Termin')),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Wajib Rekomendasi Ketua Poktan', style: TextStyle(fontSize: 12)),
                  value: wajibRekom,
                  onChanged: (v) => setSt(() => wajibRekom = v),
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Wajib Foto Serah Terima', style: TextStyle(fontSize: 12)),
                  value: wajibFoto,
                  onChanged: (v) => setSt(() => wajibFoto = v),
                ),
                DropdownButtonFormField<String>(
                  value: agunan,
                  decoration: _inputDeco('Agunan'),
                  items: const [
                    DropdownMenuItem(value: 'TANPA', child: Text('Tanpa Agunan')),
                    DropdownMenuItem(value: 'SPPT', child: Text('SPPT')),
                    DropdownMenuItem(value: 'KTP_KK', child: Text('KTP + KK')),
                    DropdownMenuItem(value: 'BPKB', child: Text('BPKB')),
                    DropdownMenuItem(value: 'LAINNYA', child: Text('Lainnya')),
                  ],
                  onChanged: (v) => setSt(() => agunan = v ?? agunan),
                ),
                const SizedBox(height: 8),
                TextField(controller: catatanCtrl, maxLines: 2, decoration: _inputDeco('Catatan AD/ART Desa')),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 12)),
                    onPressed: saving
                        ? null
                        : () async {
                            setSt(() => saving = true);
                            try {
                              final nextAturan = {
                                ...a,
                                'skema': skema,
                                'tarifPersen': double.tryParse(tarifCtrl.text) ?? 5,
                                'basisTarif': basis,
                                'biayaAdminPersen': double.tryParse(adminCtrl.text) ?? 0,
                                'dendaPersenPerBulan': double.tryParse(dendaCtrl.text) ?? 0,
                                'plafonMin': double.tryParse(minCtrl.text) ?? 0,
                                'plafonMaks': double.tryParse(maxCtrl.text) ?? 0,
                                'jalurPencairan': jalur.toList(),
                                'bentukPencairan': bentuk.toList(),
                                'izinkanTermin': izinkanTermin,
                                'maksTermin': int.tryParse(maksTerminCtrl.text) ?? 2,
                                'polaAngsuran': pola,
                                'tenorDefault': int.tryParse(tenorDefCtrl.text) ?? 4,
                                'tenorMaks': int.tryParse(tenorMaxCtrl.text) ?? 12,
                                'wajibRekomendasiPoktan': wajibRekom,
                                'wajibFotoSerahTerima': wajibFoto,
                                'agunan': agunan,
                                'catatan': catatanCtrl.text.trim(),
                              };
                              final r = await ApiClient.instance.put('/gapoktan/aturan', data: {
                                'gapoktanId': g['id'],
                                'aturan': nextAturan,
                                'updatedBy': _actor,
                              });
                              if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                              if (ctx.mounted) Navigator.pop(ctx);
                              _snack('Aturan PUAP desa tersimpan');
                              await _loadGapoktan();
                            } catch (e) {
                              setSt(() => saving = false);
                              _snack(_extractError(e), error: true);
                            }
                          },
                    child: Text(saving ? 'Menyimpan...' : 'Simpan Aturan PUAP'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==================== TAB 3: BUKU KAS ====================
  Widget _buildKasTab(Map<String, dynamic> g) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Saldo Kas Bergulir', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                    Text(_fmtRp(_saldoKas), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                  ],
                ),
              ),
              if (_canTransaksi)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
                  onPressed: () => _openKasForm(g),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Catat Kas', style: TextStyle(fontSize: 12)),
                ),
            ],
          ),
        ),
        Expanded(
          child: _kasList.isEmpty
              ? const Center(child: Text('Belum ada mutasi kas.', style: TextStyle(color: AppColors.textMuted)))
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: _kasList.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    final k = _kasList[i];
                    final masuk = k['jenis'] == 'MASUK';
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                      leading: CircleAvatar(
                        radius: 16,
                        backgroundColor: masuk ? const Color(0xFFECFDF5) : const Color(0xFFFFF1F2),
                        child: Icon(
                          masuk ? Icons.south_west_rounded : Icons.north_east_rounded,
                          size: 16,
                          color: masuk ? AppColors.primaryDark : const Color(0xFFE11D48),
                        ),
                      ),
                      title: Text(k['kategori'].toString().replaceAll('_', ' '), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                      subtitle: Text('${k['tanggal']} · ${k['keterangan'] ?? ''}', style: const TextStyle(fontSize: 11)),
                      trailing: Text(
                        '${masuk ? '+' : '-'}${_fmtRp(_toDouble(k['nominal']))}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: masuk ? AppColors.primaryDark : const Color(0xFFE11D48),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _openKasForm(Map<String, dynamic> g) async {
    String jenis = 'KELUAR';
    String kategori = 'OPERASIONAL';
    final nomCtrl = TextEditingController();
    final ketCtrl = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('Catat Kas Manual', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: jenis,
                decoration: _inputDeco('Jenis'),
                items: const [
                  DropdownMenuItem(value: 'MASUK', child: Text('Masuk')),
                  DropdownMenuItem(value: 'KELUAR', child: Text('Keluar')),
                ],
                onChanged: (v) => setSt(() => jenis = v ?? jenis),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: kategori,
                decoration: _inputDeco('Kategori'),
                items: const [
                  DropdownMenuItem(value: 'OPERASIONAL', child: Text('Operasional LKM-A')),
                  DropdownMenuItem(value: 'SHU', child: Text('Pembagian SHU')),
                  DropdownMenuItem(value: 'MODAL_TAMBAHAN', child: Text('Modal Tambahan')),
                  DropdownMenuItem(value: 'SIMPANAN', child: Text('Simpanan Anggota')),
                  DropdownMenuItem(value: 'LAINNYA', child: Text('Lainnya')),
                ],
                onChanged: (v) => setSt(() => kategori = v ?? kategori),
              ),
              const SizedBox(height: 8),
              TextField(controller: nomCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Nominal (Rp)')),
              const SizedBox(height: 8),
              TextField(controller: ketCtrl, decoration: _inputDeco('Keterangan')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              onPressed: () async {
                try {
                  final r = await ApiClient.instance.post('/gapoktan/kas', data: {
                    'gapoktanId': g['id'],
                    'jenis': jenis,
                    'kategori': kategori,
                    'nominal': double.tryParse(nomCtrl.text) ?? 0,
                    'keterangan': ketCtrl.text.trim(),
                    'petugas': _actor,
                  });
                  if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('Mutasi kas dicatat');
                  await _loadGapoktan();
                } catch (e) {
                  _snack(_extractError(e), error: true);
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== TAB 4: PROFIL ====================
  Widget _buildProfilTab(Map<String, dynamic> g) {
    final poktans = ((g['poktan'] as List?) ?? []).cast<Map>();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(g['nama']?.toString() ?? '-', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              Text('Desa ${g['desa']} · Kec. ${g['kecamatan'] ?? 'Lembeyan'}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const Divider(height: 18),
              _kv('Ketua', g['ketua']?.toString() ?? '-'),
              _kv('Sekretaris', g['sekretaris']?.toString() ?? '-'),
              _kv('Bendahara', g['bendahara']?.toString() ?? '-'),
              _kv('Manajer LKM-A', g['manajerLkma']?.toString() ?? '-'),
              _kv('Kontak / HP', g['kontak']?.toString() ?? '-'),
              _kv('No. SK', g['noSk']?.toString() ?? '-'),
              _kv('Tahun PUAP', g['tahunPuap']?.toString() ?? '-'),
              _kv('Modal Awal PUAP', _fmtRp(_toDouble(g['modalAwal']))),
              const SizedBox(height: 12),
              Text('Poktan Naungan (${poktans.length})', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              ...poktans.map((p) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('${p['nama']} (${p['ketua']})', style: const TextStyle(fontSize: 12)),
                        Text('${p['jumlahAnggota'] ?? 0} anggota', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                  )),
              if (_canKelola) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openGapoktanForm(g),
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Ubah Profil & Poktan Naungan'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openGapoktanForm(Map<String, dynamic>? existing) async {
    final namaCtrl = TextEditingController(text: existing?['nama']?.toString() ?? '');
    final ketuaCtrl = TextEditingController(text: existing?['ketua']?.toString() ?? '');
    final sekretarisCtrl = TextEditingController(text: existing?['sekretaris']?.toString() ?? '');
    final bendaharaCtrl = TextEditingController(text: existing?['bendahara']?.toString() ?? '');
    final manajerCtrl = TextEditingController(text: existing?['manajerLkma']?.toString() ?? '');
    final kontakCtrl = TextEditingController(text: existing?['kontak']?.toString() ?? '');
    final noSkCtrl = TextEditingController(text: existing?['noSk']?.toString() ?? '');
    final tahunCtrl = TextEditingController(text: existing?['tahunPuap']?.toString() ?? '');
    final modalCtrl = TextEditingController(text: existing != null ? _toDouble(existing['modalAwal']).round().toString() : '100000000');
    final desaList = _poktanOptions.map((p) => p['desa']?.toString() ?? '').where((d) => d.isNotEmpty).toSet().toList()..sort();
    String? desa = existing?['desa']?.toString();
    if (desa != null && !desaList.contains(desa)) desaList.add(desa);
    final selectedPoktan = ((existing?['poktan'] as List?) ?? []).map((p) => p['id'].toString()).toSet();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final poktanDesa = _poktanOptions.where((p) => (p['desa']?.toString().toLowerCase() ?? '') == (desa?.toLowerCase() ?? '')).toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(existing == null ? 'Gapoktan Baru' : 'Ubah Profil Gapoktan', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  TextField(controller: namaCtrl, decoration: _inputDeco('Nama Gapoktan *')),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: desa,
                    decoration: _inputDeco('Desa *'),
                    items: desaList.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
                    onChanged: _isGapoktan ? null : (v) => setSt(() {
                      desa = v;
                      selectedPoktan.clear();
                    }),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: ketuaCtrl, decoration: _inputDeco('Ketua'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: sekretarisCtrl, decoration: _inputDeco('Sekretaris'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: bendaharaCtrl, decoration: _inputDeco('Bendahara'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: manajerCtrl, decoration: _inputDeco('Manajer LKM-A'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: noSkCtrl, decoration: _inputDeco('No. SK Pendirian'))),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 115,
                        child: TextField(controller: tahunCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Tahun PUAP')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: kontakCtrl, keyboardType: TextInputType.phone, decoration: _inputDeco('Kontak / No. HP'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: modalCtrl, keyboardType: TextInputType.number, decoration: _inputDeco('Modal Awal PUAP (Rp)'))),
                    ],
                  ),
                  if (poktanDesa.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text('Poktan Naungan Desa $desa:', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                    ...poktanDesa.map((p) {
                      final pid = p['id'].toString();
                      final taken = p['gapoktanId'] != null && p['gapoktanId'].toString() != existing?['id']?.toString();
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('${p['nama']} (${p['ketua']})', style: const TextStyle(fontSize: 12)),
                        value: selectedPoktan.contains(pid),
                        onChanged: taken
                            ? null
                            : (v) => setSt(() => v == true ? selectedPoktan.add(pid) : selectedPoktan.remove(pid)),
                      );
                    }),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
                      onPressed: () async {
                        try {
                          final payload = {
                            if (existing != null) 'id': existing['id'],
                            'nama': namaCtrl.text.trim(),
                            'desa': desa ?? '',
                            'ketua': ketuaCtrl.text.trim(),
                            'sekretaris': sekretarisCtrl.text.trim(),
                            'bendahara': bendaharaCtrl.text.trim(),
                            'manajerLkma': manajerCtrl.text.trim(),
                            'kontak': kontakCtrl.text.trim(),
                            'noSk': noSkCtrl.text.trim(),
                            'tahunPuap': int.tryParse(tahunCtrl.text.trim()),
                            'modalAwal': double.tryParse(modalCtrl.text) ?? 0,
                            'poktanIds': selectedPoktan.toList(),
                            'petugas': _actor,
                          };
                          final r = existing == null
                              ? await ApiClient.instance.post('/gapoktan', data: payload)
                              : await ApiClient.instance.patch('/gapoktan', data: payload);
                          if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                          if (ctx.mounted) Navigator.pop(ctx);
                          _snack('Gapoktan tersimpan');
                          await _loadGapoktan();
                        } catch (e) {
                          _snack(_extractError(e), error: true);
                        }
                      },
                      child: const Text('Simpan Gapoktan'),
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

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 125, child: Text(k, style: const TextStyle(fontSize: 12, color: AppColors.textMuted))),
          Expanded(child: Text(v.isEmpty ? '-' : v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  Widget _miniChip(String k, String v) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          Text(v, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(String label) {
    return InputDecoration(
      labelText: label,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    );
  }
}
