import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';

/// Modul Laporan Hama/Penyakit (OPT) & Tindak Lanjut PPL — Sinkron Neon PostgreSQL
class LaporanOptScreen extends StatefulWidget {
  final String? initialReportId;

  const LaporanOptScreen({super.key, this.initialReportId});

  @override
  State<LaporanOptScreen> createState() => _LaporanOptScreenState();
}

class _LaporanOptScreenState extends State<LaporanOptScreen> {
  final _picker = ImagePicker();

  bool _loading = true;
  String? _error;
  String _statusFilter = 'SEMUA';
  List<Map<String, dynamic>> _rows = [];
  List<Map<String, dynamic>> _peringatan = [];
  List<Map<String, dynamic>> _katalog = [];

  AuthUser? get _user => AuthSessionService.instance.currentUser;
  bool get _isPplOrAdmin =>
      _user?.role == UserRole.admin ||
      _user?.role == UserRole.ppl ||
      (_user?.hasPermission(AppPermissions.tindakLanjutOpt) ?? false);
  String get _actor => _user?.name ?? 'Petugas';

  @override
  void initState() {
    super.initState();
    _loadData().then((_) {
      if (widget.initialReportId != null && mounted) {
        final match = _rows.where((r) => r['id']?.toString() == widget.initialReportId).toList();
        if (match.isNotEmpty) {
          _openDetailSheet(match.first);
        }
      }
    });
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
      return 'Permintaan ditolak server (HTTP ${e.response?.statusCode ?? '-'}).';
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

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = <String, dynamic>{'status': _statusFilter};
      if (_user?.role == UserRole.petani && (_user?.id.isNotEmpty ?? false)) {
        q['petaniId'] = _user!.id;
      }
      final res = await ApiClient.instance.get('/opt', queryParameters: q);
      final body = res.data as Map<String, dynamic>;
      if (body['success'] != true) {
        throw Exception(body['error'] ?? 'Gagal memuat laporan OPT');
      }
      if (!mounted) return;
      setState(() {
        _rows = ((body['data'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _peringatan = ((body['peringatan'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _katalog = ((body['katalogOpt'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _extractError(e);
        _loading = false;
      });
    }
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
    final raw = await xfile.readAsBytes();
    final decoded = img.decodeImage(raw);
    if (decoded == null) return 'data:image/jpeg;base64,${base64Encode(raw)}';
    final resized = decoded.width > 900 ? img.copyResize(decoded, width: 900) : decoded;
    final jpg = Uint8List.fromList(img.encodeJpg(resized, quality: 65));
    return 'data:image/jpeg;base64,${base64Encode(jpg)}';
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'SELESAI':
        return AppColors.primaryDark;
      case 'DITANGANI':
        return AppColors.accentAmber;
      case 'DICEK_PPL':
        return AppColors.accentBlue;
      default:
        return AppColors.danger;
    }
  }

  Color _tingkatColor(String t) {
    switch (t) {
      case 'PUSO':
      case 'BERAT':
        return AppColors.danger;
      case 'SEDANG':
        return AppColors.accentAmber;
      default:
        return AppColors.primaryDark;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.danger,
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Laporan Hama & OPT', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text('Tindak Lanjut PPL & Peta Sebaran', style: TextStyle(fontSize: 11, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loadData),
          if (_isPplOrAdmin)
            IconButton(
              icon: const Icon(Icons.campaign_rounded),
              tooltip: 'Kirim Peringatan Dini',
              onPressed: _openWarningDialog,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF0F766E),
        foregroundColor: Colors.white,
        onPressed: _openCreateSheet,
        icon: const Icon(Icons.document_scanner_rounded),
        label: const Text('Scan AI & Lapor OPT', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.danger))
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
              : RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 90),
                    children: [
                      if (_peringatan.isNotEmpty) ...[
                        ..._peringatan.map((w) {
                          final darurat = w['tingkat'] == 'DARURAT';
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: darurat ? const Color(0xFFFFF1F2) : const Color(0xFFFFFBEB),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: darurat ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A)),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(Icons.warning_amber_rounded, color: darurat ? AppColors.danger : AppColors.accentAmber, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'WASPADA ${w['namaOpt'].toString().toUpperCase()} · DESA ${w['desa'].toString().toUpperCase()}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          color: darurat ? const Color(0xFF9F1239) : const Color(0xFF92400E),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(w['pesan']?.toString() ?? '', style: const TextStyle(fontSize: 11, color: AppColors.textMain)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 4),
                      ],
                      SizedBox(
                        height: 36,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: ['SEMUA', 'DILAPORKAN', 'DICEK_PPL', 'DITANGANI', 'SELESAI'].map((st) {
                            final active = _statusFilter == st;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(st.replaceAll('_', ' '), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: active ? Colors.white : AppColors.textMain)),
                                selected: active,
                                selectedColor: AppColors.primaryDark,
                                backgroundColor: Colors.white,
                                onSelected: (_) {
                                  setState(() => _statusFilter = st);
                                  _loadData();
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_rows.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 48),
                          child: Center(child: Text('Belum ada laporan serangan OPT.', style: TextStyle(color: AppColors.textMuted))),
                        )
                      else
                        ..._rows.map((r) {
                          final st = r['status']?.toString() ?? 'DILAPORKAN';
                          final tk = r['tingkatSerangan']?.toString() ?? 'RINGAN';
                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => _openDetailSheet(r),
                              child: Padding(
                                padding: const EdgeInsets.all(13),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            r['namaOpt']?.toString() ?? '-',
                                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.textMain),
                                          ),
                                        ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: _statusColor(st).withOpacity(0.12),
                                            borderRadius: BorderRadius.circular(20),
                                          ),
                                          child: Text(
                                            st.replaceAll('_', ' '),
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _statusColor(st)),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${r['petaniNama']} · Desa ${r['desa'] ?? '-'} · ${((r['luasTerdampakHa'] as num?) ?? 0).toStringAsFixed(2)} Ha',
                                      style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                                    ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: _tingkatColor(tk).withOpacity(0.1),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            'Serangan $tk',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: _tingkatColor(tk)),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(r['noLaporan']?.toString() ?? '', style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                      ],
                                    ),
                                    if ((r['rekomendasiPpl']?.toString().isNotEmpty ?? false)) ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        'Solusi PPL: ${r['rekomendasiPpl']}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 11, color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ],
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

  Future<void> _openCreateSheet() async {
    List<Map<String, dynamic>> petaniList = [];
    String? petaniId = _user?.role == UserRole.petani ? _user?.id : null;
    final namaCtrl = TextEditingController(text: _user?.role == UserRole.petani ? _user?.name : '');
    final desaCtrl = TextEditingController(text: _user?.desa ?? '');
    String namaOpt = _katalog.isNotEmpty ? _katalog.first['nama'].toString() : 'Wereng Batang Coklat (WBC)';
    String kategoriOpt = 'HAMA';
    String komoditas = 'Padi';
    String tingkat = 'SEDANG';
    final luasCtrl = TextEditingController(text: '0.25');
    final gejalaCtrl = TextEditingController();
    double? lat;
    double? lng;
    String foto = '';
    bool saving = false;
    bool scanningAi = false;
    Map<String, dynamic>? aiResult;

    try {
      final r = await ApiClient.instance.get('/petani');
      if (r.data is Map && r.data['data'] is List) {
        petaniList = (r.data['data'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
    } catch (_) {}
    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final katalogItems = <Map<String, dynamic>>[..._katalog];
          if (katalogItems.every((k) => k['nama'].toString() != namaOpt)) {
            katalogItems.insert(0, {'kategori': kategoriOpt, 'nama': namaOpt, 'komoditas': komoditas});
          }

          Future<void> runAiScan() async {
            if (foto.isEmpty && gejalaCtrl.text.trim().isEmpty) {
              _snack('Ambil foto gejala atau tulis gejala terlebih dahulu.', error: true);
              return;
            }
            setSt(() => scanningAi = true);
            try {
              final r = await ApiClient.instance.post('/opt/diagnosa', data: {
                'imageBase64': foto,
                'komoditas': komoditas,
                'gejala': gejalaCtrl.text.trim(),
                'desa': desaCtrl.text.trim(),
                'luasHa': double.tryParse(luasCtrl.text) ?? 0,
                'pelapor': _actor,
              });
              final body = r.data as Map<String, dynamic>;
              if (body['success'] != true || body['data'] is! Map) {
                throw Exception(body['error'] ?? 'Analisa AI gagal');
              }
              final res = Map<String, dynamic>.from(body['data'] as Map);
              setSt(() {
                aiResult = res;
                final aiOpt = res['namaOpt']?.toString().trim() ?? '';
                if (aiOpt.isNotEmpty) {
                  final match = _katalog.firstWhere(
                    (k) => k['nama'].toString().toLowerCase() == aiOpt.toLowerCase(),
                    orElse: () => {},
                  );
                  if (match.isNotEmpty) {
                    namaOpt = match['nama'].toString();
                    kategoriOpt = match['kategori']?.toString() ?? 'HAMA';
                  } else {
                    namaOpt = aiOpt;
                    kategoriOpt = res['kategoriOpt']?.toString() ?? 'HAMA';
                  }
                }
                final aiTingkat = res['tingkatSerangan']?.toString() ?? '';
                if (['RINGAN', 'SEDANG', 'BERAT', 'PUSO'].contains(aiTingkat)) {
                  tingkat = aiTingkat;
                }
                if (gejalaCtrl.text.trim().isEmpty && (res['ringkasanGejala']?.toString().isNotEmpty ?? false)) {
                  gejalaCtrl.text = res['ringkasanGejala'].toString();
                }
              });
            } catch (e) {
              _snack(_extractError(e), error: true);
            } finally {
              setSt(() => scanningAi = false);
            }
          }

          Uint8List? previewBytes;
          if (foto.contains(',')) {
            try {
              previewBytes = base64Decode(foto.split(',').last);
            } catch (_) {}
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Scan AI & Lapor Serangan OPT', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  // Smart OPT AI Scanner Panel
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.primaryBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.auto_awesome, size: 18, color: Color(0xFF0F766E)),
                            SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Smart OPT AI Scanner (Gemini Vision)',
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        const Text(
                          'Foto daun/batang terserang lalu ketuk Analisa AI untuk deteksi jenis hama, tingkat serangan & solusi cepat.',
                          style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(backgroundColor: Colors.white),
                              onPressed: () async {
                                final f = await _pickCompressedPhoto();
                                if (f != null) setSt(() => foto = f);
                              },
                              icon: const Icon(Icons.camera_alt_outlined, size: 16),
                              label: Text(foto.isEmpty ? 'Ambil Foto Gejala' : 'Ganti Foto', style: const TextStyle(fontSize: 12)),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0F766E),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: scanningAi ? null : runAiScan,
                              icon: scanningAi
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Icon(Icons.document_scanner_rounded, size: 16),
                              label: Text(scanningAi ? 'Menganalisa...' : 'Analisa AI OPT', style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                        if (previewBytes != null) ...[
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(previewBytes, height: 130, width: double.infinity, fit: BoxFit.cover),
                          ),
                        ],
                        if (aiResult != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.primaryBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Indikasi: ${aiResult!['namaOpt']}',
                                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.primarySurface,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        '${aiResult!['confidence'] ?? 75}% · ${aiResult!['source'] == 'GEMINI_AI' ? 'Gemini AI' : 'Pakar BPP'}',
                                        style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Solusi: ${aiResult!['rekomendasiCepat'] ?? '-'}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textMain, height: 1.35),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Dosis: ${aiResult!['pestisidaDosis'] ?? '-'}',
                                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xFF0F766E)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (petaniList.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: petaniId,
                      isExpanded: true,
                      decoration: _deco('Pilih Petani (opsional)'),
                      items: petaniList.take(250).map((p) {
                        return DropdownMenuItem(
                          value: p['id'].toString(),
                          child: Text('${p['nama']} · Desa ${p['desa'] ?? '-'}', overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (v) {
                        final f = petaniList.firstWhere((e) => e['id'].toString() == v, orElse: () => {});
                        setSt(() {
                          petaniId = v;
                          if (f.isNotEmpty) {
                            namaCtrl.text = f['nama']?.toString() ?? '';
                            desaCtrl.text = f['desa']?.toString() ?? '';
                          }
                        });
                      },
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: namaCtrl, decoration: _deco('Nama Petani *'))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: desaCtrl, decoration: _deco('Desa *'))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: namaOpt,
                    isExpanded: true,
                    decoration: _deco('Jenis OPT'),
                    items: katalogItems.map((k) {
                      return DropdownMenuItem(
                        value: k['nama'].toString(),
                        child: Text('[${k['kategori']}] ${k['nama']}', overflow: TextOverflow.ellipsis),
                      );
                    }).toList(),
                    onChanged: (v) {
                      final hit = katalogItems.firstWhere((k) => k['nama'] == v, orElse: () => {});
                      setSt(() {
                        namaOpt = v ?? namaOpt;
                        if (hit.isNotEmpty) {
                          kategoriOpt = hit['kategori']?.toString() ?? 'HAMA';
                          komoditas = hit['komoditas']?.toString() ?? 'Padi';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: tingkat,
                          decoration: _deco('Tingkat'),
                          items: const [
                            DropdownMenuItem(value: 'RINGAN', child: Text('Ringan')),
                            DropdownMenuItem(value: 'SEDANG', child: Text('Sedang')),
                            DropdownMenuItem(value: 'BERAT', child: Text('Berat')),
                            DropdownMenuItem(value: 'PUSO', child: Text('Puso')),
                          ],
                          onChanged: (v) => setSt(() => tingkat = v ?? tingkat),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 110,
                        child: TextField(controller: luasCtrl, keyboardType: TextInputType.number, decoration: _deco('Luas (Ha)')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: gejalaCtrl, maxLines: 2, decoration: _deco('Gejala di lapangan')),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
                        setSt(() {
                          lat = pos.latitude;
                          lng = pos.longitude;
                        });
                      } catch (e) {
                        _snack('Gagal ambil GPS: $e', error: true);
                      }
                    },
                    icon: const Icon(Icons.my_location_rounded, size: 16),
                    label: Text(lat == null ? 'Ambil Titik GPS Sawah' : 'GPS OK (${lat!.toStringAsFixed(4)})'),
                  ),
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
                                final r = await ApiClient.instance.post('/opt', data: {
                                  'petaniId': petaniId ?? '',
                                  'petaniNama': namaCtrl.text.trim(),
                                  'desa': desaCtrl.text.trim(),
                                  'komoditas': komoditas,
                                  'kategoriOpt': kategoriOpt,
                                  'namaOpt': namaOpt,
                                  'tingkatSerangan': tingkat,
                                  'luasTerdampakHa': double.tryParse(luasCtrl.text) ?? 0,
                                  'latitude': lat,
                                  'longitude': lng,
                                  'gejala': gejalaCtrl.text.trim(),
                                  'fotoGejala': foto,
                                  'pelaporNama': _actor,
                                  'pelaporRole': _user?.role.name.toUpperCase() ?? 'PETANI',
                                });
                                if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                                if (ctx.mounted) Navigator.pop(ctx);
                                _snack('Laporan OPT terkirim');
                                await _loadData();
                              } catch (e) {
                                setSt(() => saving = false);
                                _snack(_extractError(e), error: true);
                              }
                            },
                      child: Text(saving ? 'Mengirim...' : 'Kirim Laporan OPT'),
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

  Future<void> _openWarningDialog() async {
    final desaCtrl = TextEditingController(text: 'Kediren');
    String namaOpt = _katalog.isNotEmpty ? _katalog.first['nama'].toString() : 'Wereng Batang Coklat (WBC)';
    String tingkat = 'WASPADA';
    final pesanCtrl = TextEditingController();

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => AlertDialog(
          title: const Text('Kirim Peringatan Dini OPT', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: desaCtrl, decoration: _deco('Desa *')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: namaOpt,
                  isExpanded: true,
                  decoration: _deco('Jenis OPT'),
                  items: _katalog.map((k) => DropdownMenuItem(value: k['nama'].toString(), child: Text(k['nama'].toString(), overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: (v) => setSt(() => namaOpt = v ?? namaOpt),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: tingkat,
                  decoration: _deco('Tingkat'),
                  items: const [
                    DropdownMenuItem(value: 'WASPADA', child: Text('WASPADA')),
                    DropdownMenuItem(value: 'DARURAT', child: Text('DARURAT')),
                  ],
                  onChanged: (v) => setSt(() => tingkat = v ?? tingkat),
                ),
                const SizedBox(height: 8),
                TextField(controller: pesanCtrl, maxLines: 3, decoration: _deco('Pesan / Instruksi Pengendalian *')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.accentAmber, foregroundColor: Colors.white),
              onPressed: () async {
                try {
                  final r = await ApiClient.instance.post('/opt', data: {
                    'type': 'PERINGATAN',
                    'desa': desaCtrl.text.trim(),
                    'namaOpt': namaOpt,
                    'tingkat': tingkat,
                    'pesan': pesanCtrl.text.trim(),
                    'pengirim': _actor,
                  });
                  if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
                  if (ctx.mounted) Navigator.pop(ctx);
                  _snack('Peringatan dini diterbitkan');
                  await _loadData();
                } catch (e) {
                  _snack(_extractError(e), error: true);
                }
              },
              child: const Text('Terbitkan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openDetailSheet(Map<String, dynamic> initial) async {
    var d = Map<String, dynamic>.from(initial);
    final rekCtrl = TextEditingController(text: d['rekomendasiPpl']?.toString() ?? '');
    final dosisCtrl = TextEditingController(text: d['pestisidaDosis']?.toString() ?? '');
    bool catatJadwal = true;
    bool busy = false;
    bool aiAssisting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) {
          final st = d['status']?.toString() ?? 'DILAPORKAN';
          final fotoStr = d['fotoGejala']?.toString() ?? '';
          Uint8List? fotoBytes;
          if (fotoStr.contains(',')) {
            try {
              fotoBytes = base64Decode(fotoStr.split(',').last);
            } catch (_) {}
          }

          Future<void> patch(Map<String, dynamic> payload, String ok) async {
            setSt(() => busy = true);
            try {
              final r = await ApiClient.instance.patch('/opt', data: {'id': d['id'], 'oleh': _actor, ...payload});
              if (r.data['success'] != true) throw Exception(r.data['error'] ?? 'Gagal');
              setSt(() => d = Map<String, dynamic>.from(r.data['data'] as Map));
              _snack(ok);
              await _loadData();
            } catch (e) {
              _snack(_extractError(e), error: true);
            } finally {
              setSt(() => busy = false);
            }
          }

          return DraggableScrollableSheet(
            initialChildSize: 0.82,
            minChildSize: 0.45,
            maxChildSize: 0.95,
            expand: false,
            builder: (_, sc) => ListView(
              controller: sc,
              padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 24),
              children: [
                Text(d['namaOpt']?.toString() ?? '-', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                Text('${d['noLaporan']} · ${d['petaniNama']} · Desa ${d['desa'] ?? '-'}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                const SizedBox(height: 10),
                if ((d['gejala']?.toString().isNotEmpty ?? false)) ...[
                  const Text('Gejala Dilaporkan:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  Text(d['gejala'].toString(), style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                ],
                if (fotoBytes != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(fotoBytes, height: 180, fit: BoxFit.cover),
                  ),
                  const SizedBox(height: 10),
                ],
                if ((d['rekomendasiPpl']?.toString().isNotEmpty ?? false))
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(14)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Rekomendasi PPL (${d['petugasPpl'] ?? '-'})', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                        const SizedBox(height: 4),
                        Text(d['rekomendasiPpl'].toString(), style: const TextStyle(fontSize: 12)),
                        if ((d['pestisidaDosis']?.toString().isNotEmpty ?? false))
                          Text('Dosis: ${d['pestisidaDosis']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                        if ((d['jadwalTanamId']?.toString().isNotEmpty ?? false))
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text('✓ Tercatat otomatis ke Jadwal Tanam Petani', style: TextStyle(fontSize: 11, color: AppColors.primaryDark)),
                          ),
                      ],
                    ),
                  ),
                if (_isPplOrAdmin && st != 'SELESAI') ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: const Color(0xFFF0F9FF), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFBAE6FD))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text('Tindak Lanjut Petugas PPL', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0369A1))),
                            ),
                            TextButton.icon(
                              onPressed: aiAssisting
                                  ? null
                                  : () async {
                                      setSt(() => aiAssisting = true);
                                      try {
                                        final r = await ApiClient.instance.post('/opt/diagnosa', data: {
                                          'imageBase64': d['fotoGejala']?.toString() ?? '',
                                          'komoditas': d['komoditas']?.toString() ?? 'Padi',
                                          'gejala': '${d['namaOpt'] ?? ''} ${d['gejala'] ?? ''}'.trim(),
                                          'desa': d['desa']?.toString() ?? '',
                                          'luasHa': (d['luasTerdampakHa'] as num?)?.toDouble() ?? 0,
                                          'pelapor': _actor,
                                        });
                                        final res = r.data['data'] as Map<String, dynamic>?;
                                        if (res != null) {
                                          setSt(() {
                                            final src = res['source'] == 'GEMINI_AI' ? 'Saran AI' : 'Sistem Pakar';
                                            rekCtrl.text = '[$src · ${res['confidence'] ?? 75}%] ${res['rekomendasiCepat'] ?? ''}';
                                            dosisCtrl.text = res['pestisidaDosis']?.toString() ?? dosisCtrl.text;
                                          });
                                          _snack('Rekomendasi AI terisi — silakan periksa sebelum simpan.');
                                        }
                                      } catch (e) {
                                        _snack(_extractError(e), error: true);
                                      } finally {
                                        setSt(() => aiAssisting = false);
                                      }
                                    },
                              icon: aiAssisting
                                  ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.auto_awesome, size: 15, color: Color(0xFF0F766E)),
                              label: Text(
                                aiAssisting ? 'Analisa...' : 'Bantu AI',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF0F766E)),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(controller: rekCtrl, maxLines: 2, decoration: _deco('Rekomendasi Pengendalian *')),
                        const SizedBox(height: 8),
                        TextField(controller: dosisCtrl, decoration: _deco('Pestisida / Agensia & Dosis')),
                        if ((d['petaniId']?.toString().isNotEmpty ?? false))
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Catat otomatis ke Jadwal Tanam petani', style: TextStyle(fontSize: 12)),
                            value: catatJadwal,
                            onChanged: (v) => setSt(() => catatJadwal = v ?? true),
                          ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (st == 'DILAPORKAN')
                              OutlinedButton(
                                onPressed: busy ? null : () => patch({'aksi': 'CEK_PPL'}, 'Ditandai dicek PPL'),
                                child: const Text('Cek PPL', style: TextStyle(fontSize: 12)),
                              ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primaryDark, foregroundColor: Colors.white),
                              onPressed: busy
                                  ? null
                                  : () => patch({
                                        'aksi': 'TINDAK_LANJUT',
                                        'rekomendasiPpl': rekCtrl.text.trim(),
                                        'pestisidaDosis': dosisCtrl.text.trim(),
                                        'catatKeJadwal': catatJadwal,
                                      }, 'Solusi PPL tersimpan'),
                              child: const Text('Simpan Solusi', style: TextStyle(fontSize: 12)),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
                              onPressed: busy ? null : () => patch({'aksi': 'SELESAI'}, 'Dinyatakan selesai/terkendali'),
                              child: const Text('Selesai', style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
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
