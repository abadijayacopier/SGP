import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';

/// Buku Kas Keuangan Poktan Mobile (Sinkron langsung dengan /api/buku-kas-poktan)
class BukuKasPoktanScreen extends StatefulWidget {
  const BukuKasPoktanScreen({super.key});

  @override
  State<BukuKasPoktanScreen> createState() => _BukuKasPoktanScreenState();
}

class _BukuKasPoktanScreenState extends State<BukuKasPoktanScreen> {
  bool _loading = true;
  String? _error;
  String _selectedPoktanId = 'SEMUA';
  String _selectedPoktanNama = 'Semua Poktan';
  List<Map<String, dynamic>> _poktanList = [];
  List<Map<String, dynamic>> _ledger = [];
  Map<String, dynamic> _summary = {};

  AuthUser? get _user => AuthSessionService.instance.currentUser;

  @override
  void initState() {
    super.initState();
    if (_user?.role == UserRole.poktan && (_user?.poktanId?.isNotEmpty ?? false)) {
      _selectedPoktanId = _user!.poktanId!;
    }
    _initLoad();
  }

  String _fmtRp(num? v) {
    final n = (v ?? 0).round();
    final s = n.abs().toString().replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
    return '${n < 0 ? "-" : ""}Rp $s';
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

  Future<void> _initLoad() async {
    try {
      final pRes = await ApiClient.instance.get('/poktan');
      if (pRes.data is Map && pRes.data['data'] is List) {
        _poktanList = (pRes.data['data'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        if (_selectedPoktanId != 'SEMUA') {
          final hit = _poktanList.firstWhere(
            (p) => p['id'].toString() == _selectedPoktanId,
            orElse: () => {},
          );
          if (hit.isNotEmpty) {
            _selectedPoktanNama = hit['nama']?.toString() ?? _selectedPoktanNama;
          }
        }
      }
    } catch (_) {}
    await _loadKas();
  }

  Future<void> _loadKas() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = <String, dynamic>{'poktanId': _selectedPoktanId};
      if (_selectedPoktanId != 'SEMUA' && _selectedPoktanNama.isNotEmpty) {
        q['namaPoktan'] = _selectedPoktanNama;
      }
      final res = await ApiClient.instance.get('/buku-kas-poktan', queryParameters: q);
      final body = res.data as Map<String, dynamic>;
      if (body['success'] != true || body['data'] is! Map) {
        throw Exception(body['error'] ?? 'Gagal memuat buku kas');
      }
      final d = body['data'] as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _ledger = ((d['ledger'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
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

  Future<void> _openCreateModal() async {
    String jenis = 'PEMASUKAN';
    String kategori = 'IURAN_ANGGOTA';
    final nominalCtrl = TextEditingController();
    final ketCtrl = TextEditingController();
    final pihakCtrl = TextEditingController(text: _user?.name ?? 'Bendahara Poktan');
    bool saving = false;

    final targetPoktanId = _selectedPoktanId != 'SEMUA'
        ? _selectedPoktanId
        : (_poktanList.isNotEmpty ? _poktanList.first['id'].toString() : 'poktan-default');
    final targetPoktanNama = _selectedPoktanId != 'SEMUA'
        ? _selectedPoktanNama
        : (_poktanList.isNotEmpty ? _poktanList.first['nama'].toString() : 'Poktan Desa');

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
                Text('Catat Transaksi Kas ($targetPoktanNama)', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('PEMASUKAN', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                        selected: jenis == 'PEMASUKAN',
                        selectedColor: AppColors.primarySurface,
                        onSelected: (_) => setSt(() {
                          jenis = 'PEMASUKAN';
                          kategori = 'IURAN_ANGGOTA';
                        }),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('PENGELUARAN', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                        selected: jenis == 'PENGELUARAN',
                        selectedColor: AppColors.dangerSurface,
                        onSelected: (_) => setSt(() {
                          jenis = 'PENGELUARAN';
                          kategori = 'OPERASIONAL_POKTAN';
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nominalCtrl,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Nominal (Rp) *'),
                ),
                const SizedBox(height: 8),
                TextField(controller: pihakCtrl, decoration: _deco(jenis == 'PEMASUKAN' ? 'Penyetor' : 'Penerima')),
                const SizedBox(height: 8),
                TextField(controller: ketCtrl, maxLines: 2, decoration: _deco('Keterangan / Keperluan *')),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: jenis == 'PEMASUKAN' ? AppColors.primaryDark : AppColors.danger,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: saving
                        ? null
                        : () async {
                            setSt(() => saving = true);
                            try {
                              final r = await ApiClient.instance.post('/buku-kas-poktan', data: {
                                'poktanId': targetPoktanId,
                                'namaPoktan': targetPoktanNama,
                                'jenis': jenis,
                                'kategori': kategori,
                                'kategoriLabel': jenis == 'PEMASUKAN' ? 'Pemasukan Kas Poktan' : 'Pengeluaran Kas Poktan',
                                'nominal': double.tryParse(nominalCtrl.text) ?? 0,
                                'penerimaAtauPenyetor': pihakCtrl.text.trim(),
                                'keterangan': ketCtrl.text.trim(),
                              });
                              if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                              if (ctx.mounted) Navigator.pop(ctx);
                              _snack('Transaksi kas tercatat & masuk Audit Trail');
                              await _loadKas();
                            } catch (e) {
                              setSt(() => saving = false);
                              _snack(_errText(e), error: true);
                            }
                          },
                    child: Text(saving ? 'Menyimpan...' : 'Simpan Catatan Kas'),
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
    final saldo = (_summary['saldoKasSaatIni'] as num?) ?? 0;
    final masuk = (_summary['totalPemasukan'] as num?) ?? 0;
    final keluar = (_summary['totalPengeluaran'] as num?) ?? 0;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F766E),
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Buku Kas Keuangan Poktan', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            Text('Margin Kasir Pupuk & Kas Manual', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadKas),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0F766E),
        foregroundColor: Colors.white,
        onPressed: _openCreateModal,
        icon: const Icon(Icons.add_card_rounded),
        label: const Text('Catat Kas', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 10),
                      ElevatedButton(onPressed: _loadKas, child: const Text('Muat Ulang')),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _loadKas,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                    children: [
                      if (_user?.role != UserRole.poktan && _poktanList.isNotEmpty) ...[
                        DropdownButtonFormField<String>(
                          value: _selectedPoktanId,
                          isExpanded: true,
                          decoration: _deco('Filter Kelompok Tani'),
                          items: [
                            const DropdownMenuItem(value: 'SEMUA', child: Text('Semua Kelompok Tani')),
                            ..._poktanList.map((p) => DropdownMenuItem(
                                  value: p['id'].toString(),
                                  child: Text('${p['nama']} (Desa ${p['desa'] ?? '-'})', overflow: TextOverflow.ellipsis),
                                )),
                          ],
                          onChanged: (v) {
                            final hit = _poktanList.firstWhere((p) => p['id'].toString() == v, orElse: () => {});
                            setState(() {
                              _selectedPoktanId = v ?? 'SEMUA';
                              _selectedPoktanNama = hit.isNotEmpty ? hit['nama'].toString() : 'Semua Poktan';
                            });
                            _loadKas();
                          },
                        ),
                        const SizedBox(height: 12),
                      ],
                      // Kartu Saldo Utama
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF0F766E), Color(0xFF047857)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Saldo Kas Poktan Saat Ini', style: TextStyle(color: Colors.white70, fontSize: 11.5)),
                            const SizedBox(height: 4),
                            Text(_fmtRp(saldo), style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Total Pemasukan', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                      Text(_fmtRp(masuk), style: const TextStyle(color: Color(0xFFA7F3D0), fontWeight: FontWeight.w800, fontSize: 13)),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Total Pengeluaran', style: TextStyle(color: Colors.white70, fontSize: 10.5)),
                                      Text(_fmtRp(keluar), style: const TextStyle(color: Color(0xFFFECDD3), fontWeight: FontWeight.w800, fontSize: 13)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('Riwayat Jurnal Kas (${_ledger.length})', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      if (_ledger.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 36),
                          child: Center(child: Text('Belum ada transaksi buku kas.', style: TextStyle(color: AppColors.textMuted))),
                        )
                      else
                        ..._ledger.map((item) {
                          final isMasuk = item['jenis'] == 'PEMASUKAN';
                          final isAuto = item['isOtomatisKasir'] == true;
                          return Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor: isMasuk ? AppColors.primarySurface : AppColors.dangerSurface,
                                child: Icon(
                                  isMasuk ? Icons.south_west_rounded : Icons.north_east_rounded,
                                  color: isMasuk ? AppColors.primaryDark : AppColors.danger,
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                item['kategoriLabel']?.toString() ?? (isMasuk ? 'Pemasukan' : 'Pengeluaran'),
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                              ),
                              subtitle: Text(
                                '${item['keterangan'] ?? '-'}\n${item['penerimaAtauPenyetor'] ?? '-'}${isAuto ? ' • Otomatis Kasir' : ''}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                              ),
                              trailing: Text(
                                '${isMasuk ? '+' : '-'}${_fmtRp(item['nominal'] as num?)}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w900,
                                  color: isMasuk ? AppColors.primaryDark : AppColors.danger,
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
    );
  }

  InputDecoration _deco(String label) => InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );
}
