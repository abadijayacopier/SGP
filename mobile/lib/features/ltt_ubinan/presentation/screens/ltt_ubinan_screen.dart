import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';

/// Modul LTT (Luas Tambah Tanam), Ubinan BPS (2,5x2,5 m), Estimasi Panen & Harga Gabah
class LttUbinanScreen extends StatefulWidget {
  const LttUbinanScreen({super.key});

  @override
  State<LttUbinanScreen> createState() => _LttUbinanScreenState();
}

class _LttUbinanScreenState extends State<LttUbinanScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  static const List<String> _desaList = [
    'Kediren',
    'Lembeyan Kulon',
    'Lembeyan Wetan',
    'Dukuh',
    'Krowe',
    'Nguri',
    'Pupus',
    'Tapen',
    'Tunggur',
    'Tugu',
  ];

  bool _loading = true;
  String? _error;
  int _tahun = DateTime.now().year;
  List<Map<String, dynamic>> _rekapDesa = [];
  List<Map<String, dynamic>> _ltt = [];
  List<Map<String, dynamic>> _ubinan = [];
  List<Map<String, dynamic>> _harga = [];
  Map<String, dynamic> _summary = {};

  AuthUser? get _user => AuthSessionService.instance.currentUser;
  bool get _canInput =>
      _user?.role == UserRole.admin ||
      _user?.role == UserRole.ppl ||
      _user?.role == UserRole.poktan ||
      _user?.role == UserRole.gapoktan;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  String _errText(Object e) {
    if (e is DioException) {
      final d = e.response?.data;
      if (d is Map && d['error'] != null) return d['error'].toString();
      return 'Gagal koneksi ke server (HTTP ${e.response?.statusCode ?? '-'})';
    }
    return e.toString().replaceFirst('Exception: ', '');
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.danger : AppColors.primaryDark,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String _fmtRp(num? v) {
    final n = (v ?? 0).round();
    final s = n.abs().toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return 'Rp $s';
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await ApiClient.instance.get('/ltt-ubinan', queryParameters: {'tahun': _tahun});
      final body = res.data as Map<String, dynamic>;
      if (body['success'] != true || body['data'] is! Map) {
        throw Exception(body['error'] ?? 'Gagal memuat data LTT & Ubinan');
      }
      final d = body['data'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _rekapDesa = ((d['rekapDesa'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _ltt = ((d['ltt'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _ubinan = ((d['ubinan'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _harga = ((d['harga'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _summary = Map<String, dynamic>.from((d['summary'] as Map?) ?? {});
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _errText(e);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('LTT, Ubinan & Harga Gabah', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            Text('Standar BPS/Kementan • Tahun $_tahun', style: const TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          PopupMenuButton<int>(
            icon: const Icon(Icons.calendar_today_outlined, size: 20),
            onSelected: (y) {
              setState(() => _tahun = y);
              _loadData();
            },
            itemBuilder: (_) => [2025, 2026, 2027]
                .map((y) => PopupMenuItem(value: y, child: Text('Tahun $y')))
                .toList(),
          ),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadData),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          tabs: const [
            Tab(text: 'Rekap Desa'),
            Tab(text: 'LTT Tanam'),
            Tab(text: 'Ubinan BPS'),
            Tab(text: 'Harga Gabah'),
          ],
        ),
      ),
      floatingActionButton: _canInput
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primaryDark,
              foregroundColor: Colors.white,
              onPressed: _showQuickInputPicker,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Input Data', style: TextStyle(fontWeight: FontWeight.w700)),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 48, color: AppColors.danger),
                        const SizedBox(height: 10),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        ElevatedButton(onPressed: _loadData, child: const Text('Coba Lagi')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildRekapTab(),
                    _buildLttTab(),
                    _buildUbinanTab(),
                    _buildHargaTab(),
                  ],
                ),
    );
  }

  Widget _buildRekapTab() {
    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        children: [
          Row(
            children: [
              _kpiBox('Total LTT', '${_summary['totalLttHa'] ?? 0} Ha', AppColors.primaryDark),
              const SizedBox(width: 8),
              _kpiBox('Provitas GKP', '${_summary['rataProvitasGkpTonHa'] ?? 0} T/Ha', AppColors.accentAmber),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _kpiBox('Est. Panen GKP', '${_summary['estimasiTotalProduksiGkpTon'] ?? 0} Ton', const Color(0xFF0F766E)),
              const SizedBox(width: 8),
              _kpiBox('Est. Panen GKG', '${_summary['estimasiTotalProduksiGkgTon'] ?? 0} Ton', AppColors.accentBlue),
            ],
          ),
          const SizedBox(height: 16),
          const Text('Rekapitulasi Estimasi Panen Per Desa', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          if (_rekapDesa.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 36),
              child: Center(child: Text('Belum ada rekap LTT/Ubinan tahun ini.', style: TextStyle(color: AppColors.textMuted))),
            )
          else
            ..._rekapDesa.map((d) => Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('Desa ${d['desa']}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(12)),
                              child: Text(
                                'Capaian ${d['capaianLttPersen'] ?? 0}%',
                                style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'LTT: ${d['totalLttHa']} Ha • Panen: ${d['totalPanenHa']} Ha • Sampel Ubinan: ${d['jumlahSampelUbinan']} titik',
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Provitas: ${d['rataProvitasGkpTonHa']} T/Ha GKP (${d['rataProvitasGkgTonHa']} T/Ha GKG)',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.accentAmber),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Estimasi Produksi: ${d['estimasiProduksiGkpTon']} Ton GKP (≈ ${d['estimasiProduksiGkgTon']} Ton GKG)',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildLttTab() {
    return RefreshIndicator(
      onRefresh: _loadData,
      child: _ltt.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 90),
                Center(child: Text('Belum ada laporan LTT tercatat.', style: TextStyle(color: AppColors.textMuted))),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
              itemCount: _ltt.length,
              itemBuilder: (_, i) {
                final r = _ltt[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 9),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: ListTile(
                    title: Text(
                      'Desa ${r['desa']} • ${r['komoditas']} (${r['musimTanam']})',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      'LTT: ${r['luasTanamHa']} Ha | Panen: ${r['luasPanenHa']} Ha\nPoktan: ${r['poktanNama'] == '' ? '-' : r['poktanNama']} • Varietas: ${r['varietas'] == '' ? '-' : r['varietas']}',
                      style: const TextStyle(fontSize: 11.5, height: 1.4),
                    ),
                    isThreeLine: true,
                  ),
                );
              },
            ),
    );
  }

  Widget _buildUbinanTab() {
    return RefreshIndicator(
      onRefresh: _loadData,
      child: _ubinan.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 90),
                Center(child: Text('Belum ada sampel ubinan BPS (2,5×2,5 m).', style: TextStyle(color: AppColors.textMuted))),
              ],
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
              itemCount: _ubinan.length,
              itemBuilder: (_, i) {
                final u = _ubinan[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 9),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${u['petaniNama']} · Desa ${u['desa']}',
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                            Text(u['tanggalUbinan']?.toString() ?? '', style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${u['komoditas']} (${u['varietas']}) • Sampel ${u['panjangM']}×${u['lebarM']} m = ${u['beratUbinanKg']} kg',
                          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _pill('GKP: ${u['provitasGkpTonHa']} T/Ha (${u['provitasKuHa']} Ku/Ha)', AppColors.primaryDark),
                            _pill('GKG 84%: ${u['provitasGkgTonHa']} T/Ha', AppColors.accentBlue),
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

  Widget _buildHargaTab() {
    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
        itemCount: _harga.length,
        itemBuilder: (_, i) {
          final h = _harga[i];
          final above = h['statusHpp'] != 'DI_BAWAH_HPP';
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: above ? AppColors.primaryBorder : const Color(0xFFFECDD3)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(h['komoditas']?.toString() ?? '-', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: above ? AppColors.primarySurface : AppColors.dangerSurface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          above ? 'Di Atas / Sesuai HPP' : 'Di Bawah HPP',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: above ? AppColors.primaryDark : AppColors.danger,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${h['desa']} • ${h['tanggal']}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${_fmtRp(h['hargaPetaniRp'] as num?)} / kg',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: AppColors.primaryDark),
                      ),
                      Text(
                        'HPP Bulog: ${_fmtRp(h['hppBulogRp'] as num?)}/kg',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.textMuted),
                      ),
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

  void _showQuickInputPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.agriculture_rounded, color: AppColors.primaryDark),
              title: const Text('Input Laporan LTT & Luas Panen', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Catat luas tambah tanam & panen per desa'),
              onTap: () {
                Navigator.pop(ctx);
                _openInputModal('LTT');
              },
            ),
            ListTile(
              leading: const Icon(Icons.scale_rounded, color: AppColors.accentAmber),
              title: const Text('Input Sampel Ubinan BPS (2,5 × 2,5 m)', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Hitung otomatis Ku/Ha, Ton/Ha GKP & GKG 84%'),
              onTap: () {
                Navigator.pop(ctx);
                _openInputModal('UBINAN');
              },
            ),
            ListTile(
              leading: const Icon(Icons.trending_up_rounded, color: Color(0xFF0F766E)),
              title: const Text('Update Info Harga Gabah / HPP', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Pantauan harga GKP/GKG lokal vs HPP Bulog'),
              onTap: () {
                Navigator.pop(ctx);
                _openInputModal('HARGA');
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openInputModal(String type) async {
    String desa = _desaList.first;
    String komoditas = type == 'HARGA' ? 'Gabah Kering Panen (GKP)' : 'Padi';
    String musim = 'MT 1';
    final poktanCtrl = TextEditingController();
    final petaniCtrl = TextEditingController();
    final lttCtrl = TextEditingController(text: '10');
    final panenCtrl = TextEditingController(text: '0');
    final targetCtrl = TextEditingController(text: '20');
    final beratCtrl = TextEditingController(text: '4.2');
    final hamparanCtrl = TextEditingController(text: '1.0');
    final hargaCtrl = TextEditingController(text: '6700');
    final hppCtrl = TextEditingController(text: '6500');
    final catatanCtrl = TextEditingController();
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final berat = double.tryParse(beratCtrl.text) ?? 0;
          final gkpTon = (berat * 1.6);
          final gkgTon = gkpTon * 0.84;

          return Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 18),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    type == 'LTT'
                        ? 'Input Laporan LTT & Panen'
                        : type == 'UBINAN'
                            ? 'Input Sampel Ubinan BPS (2,5 × 2,5 m)'
                            : 'Update Info Harga Gabah',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: desa,
                    decoration: _deco('Desa'),
                    items: _desaList.map((d) => DropdownMenuItem(value: d, child: Text('Desa $d'))).toList(),
                    onChanged: (v) => setSt(() => desa = v ?? desa),
                  ),
                  const SizedBox(height: 8),
                  if (type == 'LTT') ...[
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: komoditas,
                            decoration: _deco('Komoditas'),
                            items: const ['Padi', 'Jagung', 'Kedelai', 'Tebu']
                                .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                                .toList(),
                            onChanged: (v) => setSt(() => komoditas = v ?? komoditas),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            value: musim,
                            decoration: _deco('Musim Tanam'),
                            items: const ['MT 1', 'MT 2', 'MT 3']
                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) => setSt(() => musim = v ?? musim),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(controller: poktanCtrl, decoration: _deco('Nama Poktan (opsional)')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: lttCtrl, keyboardType: TextInputType.number, decoration: _deco('LTT (Ha)'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: panenCtrl, keyboardType: TextInputType.number, decoration: _deco('Panen (Ha)'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: targetCtrl, keyboardType: TextInputType.number, decoration: _deco('Target (Ha)'))),
                      ],
                    ),
                  ],
                  if (type == 'UBINAN') ...[
                    TextField(controller: petaniCtrl, decoration: _deco('Nama Petani Sampel *')),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: beratCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _deco('Berat Ubinan (kg) *'),
                            onChanged: (_) => setSt(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: hamparanCtrl,
                            keyboardType: TextInputType.number,
                            decoration: _deco('Luas Hamparan (Ha)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.primaryBorder),
                      ),
                      child: Text(
                        'Hasil Otomatis BPS (6,25 m²):\nProvitas GKP: ${gkpTon.toStringAsFixed(2)} Ton/Ha (${(berat * 16).toStringAsFixed(1)} Ku/Ha)\nProvitas GKG (84%): ${gkgTon.toStringAsFixed(2)} Ton/Ha',
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primaryDark, height: 1.4),
                      ),
                    ),
                  ],
                  if (type == 'HARGA') ...[
                    DropdownButtonFormField<String>(
                      value: komoditas,
                      decoration: _deco('Komoditas'),
                      items: const [
                        'Gabah Kering Panen (GKP)',
                        'Gabah Kering Giling (GKG)',
                        'Beras Medium',
                        'Jagung Pipilan Kering',
                        'Kedelai Lokal',
                      ].map((k) => DropdownMenuItem(value: k, child: Text(k))).toList(),
                      onChanged: (v) => setSt(() => komoditas = v ?? komoditas),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: hargaCtrl, keyboardType: TextInputType.number, decoration: _deco('Harga Petani Rp/kg'))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: hppCtrl, keyboardType: TextInputType.number, decoration: _deco('HPP Bulog Rp/kg'))),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(controller: catatanCtrl, decoration: _deco('Catatan (opsional)')),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: saving
                          ? null
                          : () async {
                              setSt(() => saving = true);
                              try {
                                final payload = type == 'LTT'
                                    ? {
                                        'type': 'LTT',
                                        'tahun': _tahun,
                                        'bulan': DateTime.now().month,
                                        'musimTanam': musim,
                                        'desa': desa,
                                        'poktanNama': poktanCtrl.text.trim(),
                                        'komoditas': komoditas,
                                        'luasTanamHa': double.tryParse(lttCtrl.text) ?? 0,
                                        'luasPanenHa': double.tryParse(panenCtrl.text) ?? 0,
                                        'targetLttHa': double.tryParse(targetCtrl.text) ?? 0,
                                        'petugas': _user?.name ?? 'PPL BPP',
                                        'catatan': catatanCtrl.text.trim(),
                                      }
                                    : type == 'UBINAN'
                                        ? {
                                            'type': 'UBINAN',
                                            'tahun': _tahun,
                                            'desa': desa,
                                            'petaniNama': petaniCtrl.text.trim(),
                                            'komoditas': komoditas,
                                            'beratUbinanKg': double.tryParse(beratCtrl.text) ?? 0,
                                            'luasHamparanHa': double.tryParse(hamparanCtrl.text) ?? 0,
                                            'petugas': _user?.name ?? 'PPL BPP',
                                            'catatan': catatanCtrl.text.trim(),
                                          }
                                        : {
                                            'type': 'HARGA',
                                            'desa': desa,
                                            'komoditas': komoditas,
                                            'hargaPetaniRp': double.tryParse(hargaCtrl.text) ?? 0,
                                            'hppBulogRp': double.tryParse(hppCtrl.text) ?? 0,
                                            'petugas': _user?.name ?? 'PPL BPP',
                                            'catatan': catatanCtrl.text.trim(),
                                          };

                                final r = await ApiClient.instance.post('/ltt-ubinan', data: payload);
                                if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                                if (ctx.mounted) Navigator.pop(ctx);
                                _snack('Data $type berhasil disimpan ke Neon');
                                await _loadData();
                              } catch (e) {
                                setSt(() => saving = false);
                                _snack(_errText(e), error: true);
                              }
                            },
                      child: Text(saving ? 'Menyimpan...' : 'Simpan Data'),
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

  Widget _kpiBox(String label, String value, Color color) {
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
            const SizedBox(height: 3),
            Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _pill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withAlpha(24), borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: color)),
    );
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );
}
