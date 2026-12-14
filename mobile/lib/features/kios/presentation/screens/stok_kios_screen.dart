import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';

/// Modul Manajemen Gudang Stok Kios (KPL): Cek Stok, Input DO Masuk Distributor & Stok Opname Fisik
class StokKiosScreen extends StatefulWidget {
  const StokKiosScreen({super.key});

  @override
  State<StokKiosScreen> createState() => _StokKiosScreenState();
}

class _StokKiosScreenState extends State<StokKiosScreen> with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _loading = true;
  String? _error;
  String _namaKios = 'CV. BUMI SUBUR';
  List<Map<String, dynamic>> _stokList = [];
  List<Map<String, dynamic>> _mutasiList = [];
  Map<String, dynamic> _summary = {};

  AuthUser? get _user => AuthSessionService.instance.currentUser;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    if ((_user?.kiosName?.trim().isNotEmpty ?? false)) {
      _namaKios = _user!.kiosName!.trim();
    }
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

  String _fmtKg(num? v) {
    final n = (v ?? 0).round();
    final s = n.abs().toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return '$s Kg';
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.instance.get('/kios/stok', queryParameters: {'namaKios': _namaKios}),
        ApiClient.instance.get('/kios/mutasi', queryParameters: {'namaKios': _namaKios, 'limit': '50'}),
      ]);
      final stokBody = results[0].data as Map<String, dynamic>;
      final mutasiBody = results[1].data as Map<String, dynamic>;
      if (stokBody['success'] != true) throw Exception(stokBody['error'] ?? 'Gagal memuat stok kios');

      if (!mounted) return;
      setState(() {
        _stokList = ((stokBody['data'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _summary = Map<String, dynamic>.from((stokBody['summary'] as Map?) ?? {});
        _mutasiList = ((mutasiBody['data'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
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

  Future<void> _openInputDoSheet() async {
    if (_stokList.isEmpty) {
      _snack('Data item stok kios belum tersedia.', error: true);
      return;
    }
    String selectedStokId = _stokList.first['id'].toString();
    final qtyCtrl = TextEditingController(text: '2000');
    final doCtrl = TextEditingController();
    final distCtrl = TextEditingController(text: 'Distributor Resmi Pupuk Indonesia');
    final nopolCtrl = TextEditingController();
    final supirCtrl = TextEditingController();
    bool saving = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 18),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Terima DO Masuk — $_namaKios', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: selectedStokId,
                  isExpanded: true,
                  decoration: _deco('Jenis Pupuk'),
                  items: _stokList
                      .map((s) => DropdownMenuItem(
                            value: s['id'].toString(),
                            child: Text('${s['jenisPupuk']} (Sisa ${_fmtKg(s['stokSisaKg'] as num?)})', overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: (v) => setSt(() => selectedStokId = v ?? selectedStokId),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: _deco('Jumlah Masuk (Kg) *'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: doCtrl, decoration: _deco('Nomor DO / SJ *'))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(controller: distCtrl, decoration: _deco('Nama Distributor')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: nopolCtrl, decoration: _deco('No. Polisi Truk'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: supirCtrl, decoration: _deco('Nama Supir'))),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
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
                              final r = await ApiClient.instance.post('/kios/masuk', data: {
                                'stokId': selectedStokId,
                                'jumlahKg': double.tryParse(qtyCtrl.text) ?? 0,
                                'nomorDo': doCtrl.text.trim(),
                                'namaDistributor': distCtrl.text.trim(),
                                'nomorPolisi': nopolCtrl.text.trim(),
                                'namaSupir': supirCtrl.text.trim(),
                                'petugas': _user?.name ?? 'Petugas KPL',
                              });
                              if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                              if (ctx.mounted) Navigator.pop(ctx);
                              _snack('Penerimaan DO masuk berhasil dicatat!');
                              await _loadData();
                            } catch (e) {
                              setSt(() => saving = false);
                              _snack(_errText(e), error: true);
                            }
                          },
                    icon: const Icon(Icons.local_shipping_outlined, size: 18),
                    label: Text(saving ? 'Menyimpan DO...' : 'Simpan DO Masuk'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openOpnameDialog(Map<String, dynamic> item) async {
    final fisikCtrl = TextEditingController(text: '${(item['stokSisaKg'] as num?)?.round() ?? 0}');
    final alasanCtrl = TextEditingController(text: 'Pemeriksaan fisik rutin gudang');
    bool saving = false;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: Text('Stok Opname: ${item['jenisPupuk']}', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Stok tercatat di sistem: ${_fmtKg(item['stokSisaKg'] as num?)}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
              const SizedBox(height: 10),
              TextField(controller: fisikCtrl, keyboardType: TextInputType.number, decoration: _deco('Stok Fisik Aktual (Kg) *')),
              const SizedBox(height: 8),
              TextField(controller: alasanCtrl, maxLines: 2, decoration: _deco('Alasan Penyesuaian')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.accentAmber, foregroundColor: Colors.white),
              onPressed: saving
                  ? null
                  : () async {
                      setSt(() => saving = true);
                      try {
                        final r = await ApiClient.instance.post('/kios/stok', data: {
                          'stokId': item['id'],
                          'stokFisikBaruKg': double.tryParse(fisikCtrl.text) ?? 0,
                          'alasan': alasanCtrl.text.trim(),
                          'petugas': _user?.name ?? 'Petugas Kios',
                        });
                        if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                        if (ctx.mounted) Navigator.pop(ctx);
                        _snack('Stok opname tersimpan & tercatat di Audit Trail');
                        await _loadData();
                      } catch (e) {
                        setSt(() => saving = false);
                        _snack(_errText(e), error: true);
                      }
                    },
              child: Text(saving ? 'Menyimpan...' : 'Simpan Opname'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: const Color(0xFFB45309),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Gudang Stok Kios (DO)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            Text(_namaKios, style: const TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadData),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          labelStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          tabs: const [
            Tab(text: 'Stok Gudang'),
            Tab(text: 'Riwayat Mutasi'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        onPressed: _openInputDoSheet,
        icon: const Icon(Icons.local_shipping_outlined),
        label: const Text('Terima DO Masuk', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.accentAmber))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      ElevatedButton(onPressed: _loadData, child: const Text('Coba Lagi')),
                    ],
                  ),
                )
              : TabBarView(
                  controller: _tabController,
                  children: [
                    RefreshIndicator(
                      onRefresh: _loadData,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                        children: [
                          Row(
                            children: [
                              _miniKpi('Total Sisa Gudang', _fmtKg(_summary['totalSisaKg'] as num?), AppColors.primaryDark),
                              const SizedBox(width: 8),
                              _miniKpi('Total DO Masuk', _fmtKg(_summary['totalMasukKg'] as num?), AppColors.accentBlue),
                            ],
                          ),
                          const SizedBox(height: 14),
                          ..._stokList.map((s) {
                            final sisa = (s['stokSisaKg'] as num?)?.toDouble() ?? 0;
                            final total = ((s['stokAwalKg'] as num?)?.toDouble() ?? 0) +
                                ((s['stokMasukKg'] as num?)?.toDouble() ?? 0);
                            final ratio = total > 0 ? (sisa / total).clamp(0.0, 1.0) : 0.0;
                            final low = sisa < 500;
                            return Card(
                              margin: const EdgeInsets.only(bottom: 10),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(color: low ? const Color(0xFFFECDD3) : AppColors.border),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(s['jenisPupuk']?.toString() ?? '-', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _openOpnameDialog(s),
                                          icon: const Icon(Icons.fact_check_outlined, size: 15),
                                          label: const Text('Opname', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                                        ),
                                      ],
                                    ),
                                    Text(
                                      'Sisa: ${_fmtKg(sisa)} • Masuk: ${_fmtKg(s['stokMasukKg'] as num?)} • Tersalur: ${_fmtKg(s['stokTersalurKg'] as num?)}',
                                      style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                                    ),
                                    const SizedBox(height: 8),
                                    LinearProgressIndicator(
                                      value: ratio,
                                      minHeight: 6,
                                      borderRadius: BorderRadius.circular(6),
                                      backgroundColor: const Color(0xFFF1F5F9),
                                      valueColor: AlwaysStoppedAnimation(low ? AppColors.danger : AppColors.primary),
                                    ),
                                    if (low)
                                      const Padding(
                                        padding: EdgeInsets.only(top: 6),
                                        child: Text(
                                          '⚠ Stok menipis (< 500 Kg) — segera ajukan DO ke distributor',
                                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.danger),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    RefreshIndicator(
                      onRefresh: _loadData,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
                        itemCount: _mutasiList.length,
                        itemBuilder: (_, i) {
                          final m = _mutasiList[i];
                          final isMasuk = m['tipeMutasi'] == 'MASUK_DISTRIBUTOR';
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: isMasuk ? AppColors.primarySurface : const Color(0xFFFEF3C7),
                                child: Icon(
                                  isMasuk ? Icons.local_shipping_outlined : Icons.sync_alt_rounded,
                                  color: isMasuk ? AppColors.primaryDark : AppColors.accentAmber,
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                '${m['jenisPupuk']} (${m['tipeMutasi']})',
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                '${m['keterangan'] ?? '-'}\nRef: ${m['nomorReferensi'] ?? '-'} • Sisa: ${_fmtKg(m['stokSesudahKg'] as num?)}',
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                              ),
                              trailing: Text(
                                '${isMasuk ? '+' : ''}${_fmtKg(m['jumlahKg'] as num?)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                  color: isMasuk ? AppColors.primaryDark : AppColors.accentAmber,
                                ),
                              ),
                              isThreeLine: true,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _miniKpi(String label, String val, Color color) {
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
            Text(val, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: color)),
          ],
        ),
      ),
    );
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );
}
