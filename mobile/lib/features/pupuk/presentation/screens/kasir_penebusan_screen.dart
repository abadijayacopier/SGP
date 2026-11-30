import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/bluetooth_printer_service.dart';
import '../../../settings/presentation/screens/printer_settings_screen.dart';

/// Kasir Penebusan Pupuk Bersubsidi Kios (KPL)
/// Fitur: Pilih Petani / Scan QR Kartu Tani, Validasi Sisa Kuota Real Neon,
/// Hitung Otomatis HET (Urea Rp 2.250, NPK Rp 2.300, Organik Rp 800),
/// Foto Wajib KTP & Diri Penerima, Transaksi Real-Time Neon, & Cetak Nota Bluetooth Thermal.
class KasirPenebusanScreen extends StatefulWidget {
  final List<Map<String, dynamic>> alokasiList;
  final Map<String, dynamic>? initialAlokasi;

  const KasirPenebusanScreen({
    super.key,
    required this.alokasiList,
    this.initialAlokasi,
  });

  @override
  State<KasirPenebusanScreen> createState() => _KasirPenebusanScreenState();
}

class _KasirPenebusanScreenState extends State<KasirPenebusanScreen> {
  static const double _hetUrea = 2250;
  static const double _hetNpk = 2300;
  static const double _hetOrganik = 800;

  Map<String, dynamic>? _selectedAlokasi;

  final TextEditingController _ureaCtrl = TextEditingController(text: '0');
  final TextEditingController _npkCtrl = TextEditingController(text: '0');
  final TextEditingController _orgCtrl = TextEditingController(text: '0');
  final TextEditingController _kiosCtrl = TextEditingController();
  final TextEditingController _petugasCtrl = TextEditingController();
  final TextEditingController _poktanCtrl = TextEditingController();
  final TextEditingController _catatanCtrl = TextEditingController();

  Uint8List? _fotoKtpBytes;
  String? _fotoKtpDataUrl;
  Uint8List? _fotoDiriBytes;
  String? _fotoDiriDataUrl;

  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final user = AuthSessionService.instance.currentUser;
    _kiosCtrl.text = (user?.kiosName?.isNotEmpty == true) ? user!.kiosName! : 'CV. BUMI SUBUR';
    _petugasCtrl.text = (user?.name.isNotEmpty == true) ? user!.name : 'Petugas Kios';
    _poktanCtrl.text = 'Pengurus Poktan Terverifikasi';

    if (widget.initialAlokasi != null) {
      _applySelectedAlokasi(widget.initialAlokasi!);
    }
  }

  @override
  void dispose() {
    _ureaCtrl.dispose();
    _npkCtrl.dispose();
    _orgCtrl.dispose();
    _kiosCtrl.dispose();
    _petugasCtrl.dispose();
    _poktanCtrl.dispose();
    _catatanCtrl.dispose();
    super.dispose();
  }

  void _applySelectedAlokasi(Map<String, dynamic> alokasi) {
    final petani = (alokasi['petani'] as Map<String, dynamic>?) ?? {};
    final poktan = petani['poktan'] as Map<String, dynamic>?;
    final ketuaPoktan = poktan?['ketua']?.toString();

    setState(() {
      _selectedAlokasi = alokasi;
      _ureaCtrl.text = '0';
      _npkCtrl.text = '0';
      _orgCtrl.text = '0';
      if (ketuaPoktan != null && ketuaPoktan.trim().isNotEmpty) {
        _poktanCtrl.text = ketuaPoktan.trim();
      }
    });
  }

  double get _sisaUrea => (_selectedAlokasi?['sisaUreaKg'] as num?)?.toDouble() ?? 0;
  double get _sisaNpk => (_selectedAlokasi?['sisaNpkKg'] as num?)?.toDouble() ?? 0;
  double get _sisaOrg => (_selectedAlokasi?['sisaOrganikKg'] as num?)?.toDouble() ?? 0;

  double get _ambilUrea => double.tryParse(_ureaCtrl.text.replaceAll(',', '.')) ?? 0;
  double get _ambilNpk => double.tryParse(_npkCtrl.text.replaceAll(',', '.')) ?? 0;
  double get _ambilOrg => double.tryParse(_orgCtrl.text.replaceAll(',', '.')) ?? 0;

  double get _totalBiaya => (_ambilUrea * _hetUrea) + (_ambilNpk * _hetNpk) + (_ambilOrg * _hetOrganik);

  String _formatRp(double val) {
    final rounded = val.round().toString();
    final reg = RegExp(r'\B(?=(\d{3})+(?!\d))');
    return 'Rp ${rounded.replaceAll(reg, '.')}';
  }

  void _fillRatio(double ratio) {
    if (_selectedAlokasi == null) return;
    setState(() {
      _ureaCtrl.text = (_sisaUrea * ratio).floor().toString();
      _npkCtrl.text = (_sisaNpk * ratio).floor().toString();
      _orgCtrl.text = (_sisaOrg * ratio).floor().toString();
    });
  }

  Future<void> _openFarmerPicker() async {
    final searchCtrl = TextEditingController();
    final chosen = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        String q = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final filtered = widget.alokasiList.where((a) {
              if (q.isEmpty) return true;
              final p = (a['petani'] as Map<String, dynamic>?) ?? {};
              final nama = (p['nama']?.toString() ?? '').toLowerCase();
              final nik = (p['nik']?.toString() ?? '').toLowerCase();
              final desa = (p['desa']?.toString() ?? '').toLowerCase();
              return nama.contains(q) || nik.contains(q) || desa.contains(q);
            }).toList();

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Pilih Petani Penerima (${filtered.length})',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: searchCtrl,
                          autofocus: true,
                          onChanged: (v) => setModalState(() => q = v.trim().toLowerCase()),
                          decoration: InputDecoration(
                            hintText: 'Ketik nama petani, NIK, atau desa...',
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
                    child: filtered.isEmpty
                        ? const Center(child: Text('Petani tidak ditemukan.', style: TextStyle(color: AppColors.textMuted)))
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
                            itemBuilder: (_, idx) {
                              final a = filtered[idx];
                              final p = (a['petani'] as Map<String, dynamic>?) ?? {};
                              final sU = (a['sisaUreaKg'] as num?)?.toDouble() ?? 0;
                              final sN = (a['sisaNpkKg'] as num?)?.toDouble() ?? 0;
                              final sO = (a['sisaOrganikKg'] as num?)?.toDouble() ?? 0;
                              final habis = sU <= 0 && sN <= 0 && sO <= 0;

                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: habis ? AppColors.background : AppColors.primarySurface,
                                  child: Icon(
                                    Icons.person,
                                    color: habis ? AppColors.textMuted : AppColors.primaryDark,
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  p['nama']?.toString() ?? 'Petani',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                                ),
                                subtitle: Text(
                                  'NIK: ${p['nik'] ?? '-'} • Desa ${p['desa'] ?? '-'}\n'
                                  'Sisa: Urea ${sU.toStringAsFixed(0)}kg | NPK ${sN.toStringAsFixed(0)}kg | Org ${sO.toStringAsFixed(0)}kg',
                                  style: const TextStyle(fontSize: 11, height: 1.35),
                                ),
                                isThreeLine: true,
                                trailing: habis
                                    ? const Text('Habis', style: TextStyle(fontSize: 11, color: AppColors.danger, fontWeight: FontWeight.bold))
                                    : const Icon(Icons.chevron_right, color: AppColors.primary),
                                onTap: () => Navigator.pop(ctx, a),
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
      _applySelectedAlokasi(chosen);
    }
  }

  Future<void> _openQrScanner() async {
    final scannedRaw = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const _KartuTaniQrScannerPage()),
    );
    if (scannedRaw == null || scannedRaw.trim().isEmpty) return;

    // Ekstrak NIK dari URL Kartu Tani (?q=NIK) atau angka 10-16 digit langsung
    String? extractedNik;
    final uri = Uri.tryParse(scannedRaw.trim());
    if (uri != null && uri.queryParameters['q'] != null) {
      extractedNik = uri.queryParameters['q']!.replaceAll(RegExp(r'[^0-9]'), '');
    } else {
      final m = RegExp(r'\d{10,16}').firstMatch(scannedRaw);
      extractedNik = m?.group(0);
    }

    if (extractedNik == null || extractedNik.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('QR tidak memuat NIK petani valid: $scannedRaw'), backgroundColor: AppColors.danger),
        );
      }
      return;
    }

    final found = widget.alokasiList.where((a) {
      final pNik = (a['petani']?['nik']?.toString() ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      return pNik == extractedNik || pNik.contains(extractedNik!);
    }).firstOrNull;

    if (found != null) {
      _applySelectedAlokasi(found);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('QR Kartu Tani terbaca: ${found['petani']?['nama']} ($extractedNik)'),
            backgroundColor: AppColors.primary,
          ),
        );
      }
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Petani dengan NIK $extractedNik tidak ditemukan pada alokasi aktif e-RDKK.'),
          backgroundColor: AppColors.danger,
        ),
      );
    }
  }

  Future<void> _capturePhoto({required bool isKtp, required ImageSource source}) async {
    try {
      final picker = ImagePicker();
      final xFile = await picker.pickImage(
        source: source,
        maxWidth: 640,
        maxHeight: 640,
        imageQuality: 65,
      );
      if (xFile == null) return;
      final bytes = await xFile.readAsBytes();
      final dataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';

      if (mounted) {
        setState(() {
          if (isKtp) {
            _fotoKtpBytes = bytes;
            _fotoKtpDataUrl = dataUrl;
          } else {
            _fotoDiriBytes = bytes;
            _fotoDiriDataUrl = dataUrl;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengambil foto: $e'), backgroundColor: AppColors.danger),
        );
      }
    }
  }

  Future<void> _submitPenebusan() async {
    if (_selectedAlokasi == null) {
      _showErr('Pilih petani penerima atau scan QR Kartu Tani terlebih dahulu.');
      return;
    }
    if (_ambilUrea <= 0 && _ambilNpk <= 0 && _ambilOrg <= 0) {
      _showErr('Masukkan minimal satu jumlah pupuk yang ditebus (> 0 kg).');
      return;
    }
    if (_ambilUrea > _sisaUrea) {
      _showErr('Jumlah Urea (${_ambilUrea.toStringAsFixed(0)} kg) melebihi sisa kuota (${_sisaUrea.toStringAsFixed(0)} kg).');
      return;
    }
    if (_ambilNpk > _sisaNpk) {
      _showErr('Jumlah NPK (${_ambilNpk.toStringAsFixed(0)} kg) melebihi sisa kuota (${_sisaNpk.toStringAsFixed(0)} kg).');
      return;
    }
    if (_ambilOrg > _sisaOrg) {
      _showErr('Jumlah Organik (${_ambilOrg.toStringAsFixed(0)} kg) melebihi sisa kuota (${_sisaOrg.toStringAsFixed(0)} kg).');
      return;
    }
    if (_fotoKtpDataUrl == null || _fotoDiriDataUrl == null) {
      _showErr('Foto KTP asli dan Foto Diri penerima WAJIB dilampirkan untuk verifikasi serah terima.');
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final petani = (_selectedAlokasi!['petani'] as Map<String, dynamic>?) ?? {};
      final petaniId = _selectedAlokasi!['petaniId']?.toString() ?? petani['id']?.toString() ?? '';

      final res = await ApiClient.instance.post(
        '/pupuk/penyaluran',
        data: {
          'petaniId': petaniId,
          'namaKios': _kiosCtrl.text.trim().isEmpty ? 'CV. BUMI SUBUR' : _kiosCtrl.text.trim(),
          'petugasKios': _petugasCtrl.text.trim().isEmpty ? 'Petugas Kios' : _petugasCtrl.text.trim(),
          'namaPengurusPoktan':
              _poktanCtrl.text.trim().isEmpty ? 'Pengurus Poktan Terverifikasi' : _poktanCtrl.text.trim(),
          'jumlahUreaKg': _ambilUrea,
          'jumlahNpkKg': _ambilNpk,
          'jumlahOrganikKg': _ambilOrg,
          'totalBiayaRp': _totalBiaya,
          'fotoKtp': _fotoKtpDataUrl,
          'fotoDiri': _fotoDiriDataUrl,
          'catatan': _catatanCtrl.text.trim().isEmpty
              ? 'Penebusan resmi via Aplikasi Mobile Kasir Kios BPP Lembeyan.'
              : _catatanCtrl.text.trim(),
        },
      );

      if (res.data?['success'] == true) {
        final created = Map<String, dynamic>.from((res.data['data'] ?? {}) as Map);
        if (!mounted) return;
        setState(() => _isSubmitting = false);
        await _showSuccessReceiptDialog(created);
        if (mounted) Navigator.pop(context, true);
        return;
      }
      throw Exception(res.data?['error'] ?? 'Gagal memproses transaksi penebusan.');
    } on DioException catch (e) {
      final msg = e.response?.data is Map ? (e.response?.data['error'] ?? e.message) : e.message;
      if (mounted) {
        setState(() => _isSubmitting = false);
        _showErr('Gagal memproses penebusan: $msg');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        _showErr('$e');
      }
    }
  }

  void _showErr(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: AppColors.danger, duration: const Duration(seconds: 4)),
    );
  }

  Future<void> _showSuccessReceiptDialog(Map<String, dynamic> trx) async {
    final petani = (trx['petani'] as Map<String, dynamic>?) ?? (_selectedAlokasi?['petani'] as Map<String, dynamic>? ?? {});
    final poktan = petani['poktan'] as Map<String, dynamic>?;
    final nomorNota = trx['nomorNota']?.toString() ?? '-';
    final namaPetani = petani['nama']?.toString() ?? 'Petani';
    final nikPetani = petani['nik']?.toString() ?? '-';
    final desa = petani['desa']?.toString() ?? '-';
    final namaPoktan = poktan?['nama']?.toString();
    final namaKios = trx['namaKios']?.toString() ?? _kiosCtrl.text.trim();
    final petugasKios = trx['petugasKios']?.toString() ?? _petugasCtrl.text.trim();
    final pengurus = trx['namaPengurusPoktan']?.toString() ?? _poktanCtrl.text.trim();
    final urea = (trx['jumlahUreaKg'] as num?)?.toDouble() ?? _ambilUrea;
    final npk = (trx['jumlahNpkKg'] as num?)?.toDouble() ?? _ambilNpk;
    final org = (trx['jumlahOrganikKg'] as num?)?.toDouble() ?? _ambilOrg;
    final total = (trx['totalBiayaRp'] as num?)?.toDouble() ?? _totalBiaya;

    final now = DateTime.now();
    final tgl =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    bool printing = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  color: AppColors.primarySurface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 46),
              ),
              const SizedBox(height: 12),
              const Text(
                'Penebusan Pupuk Berhasil!',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: AppColors.textMain),
              ),
              const SizedBox(height: 4),
              Text(
                nomorNota,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(namaPetani, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                    Text('NIK: $nikPetani • Desa $desa', style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                    const Divider(height: 14),
                    if (urea > 0) _receiptRow('Urea (${urea.toStringAsFixed(0)} kg)', _formatRp(urea * _hetUrea)),
                    if (npk > 0) _receiptRow('NPK (${npk.toStringAsFixed(0)} kg)', _formatRp(npk * _hetNpk)),
                    if (org > 0) _receiptRow('Organik (${org.toStringAsFixed(0)} kg)', _formatRp(org * _hetOrganik)),
                    const Divider(height: 12),
                    _receiptRow('TOTAL BAYAR (HET)', _formatRp(total), bold: true),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: printing
                      ? null
                      : () async {
                          setDlgState(() => printing = true);
                          final res = await BluetoothPrinterService.instance.printNotaPenebusan(
                            nomorNota: nomorNota,
                            tanggal: tgl,
                            namaKios: namaKios,
                            petugasKios: petugasKios,
                            namaPetani: namaPetani,
                            nikPetani: nikPetani,
                            desaPoktan: namaPoktan != null ? '$desa / $namaPoktan' : desa,
                            pengurusPoktan: pengurus,
                            ureaKg: urea,
                            npkKg: npk,
                            organikKg: org,
                            totalBiayaRp: total,
                            catatan: _catatanCtrl.text.trim(),
                          );
                          setDlgState(() => printing = false);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(res['message']?.toString() ?? ''),
                              backgroundColor: res['success'] == true ? AppColors.primary : AppColors.danger,
                            ),
                          );
                          if (res['needsSetup'] == true && ctx.mounted) {
                            await Navigator.push(
                              ctx,
                              MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()),
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F766E),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: printing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.print_rounded, size: 19),
                  label: Text(
                    printing ? 'Mencetak Struk...' : 'Cetak Struk Thermal Bluetooth',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Selesai & Kembali ke Riwayat'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _receiptRow(String left, String right, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            left,
            style: TextStyle(
              fontSize: 12,
              fontWeight: bold ? FontWeight.bold : FontWeight.normal,
              color: bold ? AppColors.textMain : AppColors.textMuted,
            ),
          ),
          Text(
            right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
              color: bold ? AppColors.primaryDark : AppColors.textMain,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final petani = (_selectedAlokasi?['petani'] as Map<String, dynamic>?) ?? {};
    final poktan = petani['poktan'] as Map<String, dynamic>?;
    final ureaOver = _ambilUrea > _sisaUrea;
    final npkOver = _ambilNpk > _sisaNpk;
    final orgOver = _ambilOrg > _sisaOrg;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Kasir Penebusan Pupuk', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner_rounded),
            tooltip: 'Scan QR Kartu Tani',
            onPressed: _openQrScanner,
          ),
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Pengaturan Printer Bluetooth',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // 1. Pilih Petani / Scan QR
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '1. PETANI PENERIMA SUBSIDI',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.6),
                      ),
                      const SizedBox(height: 10),
                      if (_selectedAlokasi != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.primarySurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.primaryBorder),
                          ),
                          child: Row(
                            children: [
                              const CircleAvatar(
                                backgroundColor: AppColors.primaryDark,
                                child: Icon(Icons.person, color: Colors.white, size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      petani['nama']?.toString() ?? 'Petani',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.textMain),
                                    ),
                                    Text(
                                      'NIK: ${petani['nik'] ?? '-'}',
                                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                                    ),
                                    Text(
                                      'Desa ${petani['desa'] ?? '-'} • ${poktan?['nama'] ?? '-'}',
                                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _openFarmerPicker,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                foregroundColor: AppColors.primaryDark,
                                side: const BorderSide(color: AppColors.primary),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.search, size: 18),
                              label: Text(
                                _selectedAlokasi == null ? 'Pilih Petani' : 'Ganti Petani',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: _openQrScanner,
                              style: ElevatedButton.styleFrom(
                                minimumSize: const Size.fromHeight(44),
                                backgroundColor: const Color(0xFF0F766E),
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              icon: const Icon(Icons.qr_code_scanner, size: 18),
                              label: const Text('Scan QR Tani', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 2. Input Jumlah Pupuk & Validasi Kuota Real
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '2. JUMLAH PUPUK DITEBUS (KG)',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.6),
                          ),
                          if (_selectedAlokasi != null)
                            Wrap(
                              spacing: 6,
                              children: [
                                _quickChip('50%', () => _fillRatio(0.5)),
                                _quickChip('Maks', () => _fillRatio(1.0)),
                              ],
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      _buildPupukField(
                        label: 'Urea Bersubsidi',
                        hetText: 'HET Rp 2.250/kg',
                        sisaKg: _sisaUrea,
                        controller: _ureaCtrl,
                        accent: AppColors.primary,
                        isOver: ureaOver,
                      ),
                      const SizedBox(height: 10),
                      _buildPupukField(
                        label: 'NPK Phonska Bersubsidi',
                        hetText: 'HET Rp 2.300/kg',
                        sisaKg: _sisaNpk,
                        controller: _npkCtrl,
                        accent: AppColors.accentAmber,
                        isOver: npkOver,
                      ),
                      const SizedBox(height: 10),
                      _buildPupukField(
                        label: 'Pupuk Organik / Petroganik',
                        hetText: 'HET Rp 800/kg',
                        sisaKg: _sisaOrg,
                        controller: _orgCtrl,
                        accent: AppColors.accentBlue,
                        isOver: orgOver,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 3. Foto Verifikasi Identitas Fisik (Wajib Kementan)
                Container(
                  padding: const EdgeInsets.all(14),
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
                          Icon(Icons.verified_user_outlined, size: 16, color: AppColors.primaryDark),
                          SizedBox(width: 6),
                          Text(
                            '3. VERIFIKASI IDENTITAS FISIK (WAJIB)',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.6),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _buildPhotoCard(
                              title: 'Foto KTP Asli *',
                              bytes: _fotoKtpBytes,
                              icon: Icons.credit_card_rounded,
                              onCamera: () => _capturePhoto(isKtp: true, source: ImageSource.camera),
                              onGallery: () => _capturePhoto(isKtp: true, source: ImageSource.gallery),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildPhotoCard(
                              title: 'Foto Penerima *',
                              bytes: _fotoDiriBytes,
                              icon: Icons.face_retouching_natural,
                              onCamera: () => _capturePhoto(isKtp: false, source: ImageSource.camera),
                              onGallery: () => _capturePhoto(isKtp: false, source: ImageSource.gallery),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 4. Info Kios & Pengurus
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '4. DATA KIOS KPL & PENGURUS',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.6),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _kiosCtrl,
                        decoration: _deco('Nama Kios Resmi (KPL)'),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _petugasCtrl,
                              decoration: _deco('Petugas Kasir'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _poktanCtrl,
                              decoration: _deco('Pengurus Poktan'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _catatanCtrl,
                        maxLines: 2,
                        decoration: _deco('Catatan Transaksi (Opsional)'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),

          // Sticky Bottom Bar (Thumb Zone)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.border)),
              boxShadow: [BoxShadow(color: Color(0x12000000), blurRadius: 10, offset: Offset(0, -3))],
            ),
            child: SafeArea(
              top: false,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('TOTAL BAYAR (HET)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                        Text(
                          _formatRp(_totalBiaya),
                          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _isSubmitting ? null : _submitPenebusan,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryDark,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.point_of_sale_rounded),
                      label: Text(
                        _isSubmitting ? 'Memproses...' : 'Proses Tebus',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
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
  }

  Widget _quickChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.primarySurface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.primaryBorder),
        ),
        child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
      ),
    );
  }

  Widget _buildPupukField({
    required String label,
    required String hetText,
    required double sisaKg,
    required TextEditingController controller,
    required Color accent,
    required bool isOver,
  }) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isOver ? AppColors.dangerSurface : AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: isOver ? AppColors.danger : AppColors.border),
      ),
      child: Row(
        children: [
          Container(width: 4, height: 42, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                Text(
                  'Sisa Kuota: ${sisaKg.toStringAsFixed(0)} kg • $hetText',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isOver ? FontWeight.bold : FontWeight.normal,
                    color: isOver ? AppColors.danger : AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 86,
            child: TextField(
              controller: controller,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              decoration: InputDecoration(
                suffixText: 'kg',
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: AppColors.border)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoCard({
    required String title,
    required Uint8List? bytes,
    required IconData icon,
    required VoidCallback onCamera,
    required VoidCallback onGallery,
  }) {
    final hasPhoto = bytes != null;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: hasPhoto ? AppColors.primarySurface : AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: hasPhoto ? AppColors.primary : AppColors.border),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 12,
              color: hasPhoto ? AppColors.primaryDark : AppColors.textMain,
            ),
          ),
          const SizedBox(height: 8),
          if (hasPhoto)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(bytes, height: 84, width: double.infinity, fit: BoxFit.cover),
            )
          else
            Container(
              height: 84,
              width: double.infinity,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Icon(icon, size: 32, color: AppColors.textMuted),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: onCamera,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryDark,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Icon(Icons.camera_alt_outlined, size: 17),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  onPressed: onGallery,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Icon(Icons.photo_library_outlined, size: 17),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _deco(String label) {
    return InputDecoration(
      labelText: label,
      isDense: true,
      filled: true,
      fillColor: AppColors.background,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.border)),
    );
  }
}

/// Layar Pemindai QR Code Kartu Tani Digital
class _KartuTaniQrScannerPage extends StatefulWidget {
  const _KartuTaniQrScannerPage();

  @override
  State<_KartuTaniQrScannerPage> createState() => _KartuTaniQrScannerPageState();
}

class _KartuTaniQrScannerPageState extends State<_KartuTaniQrScannerPage> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('Scan QR Kartu Tani', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
            onPressed: () {
              _controller.toggleTorch();
              setState(() => _torchOn = !_torchOn);
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final val = barcode.rawValue;
                if (val != null && val.trim().isNotEmpty) {
                  _handled = true;
                  Navigator.pop(context, val.trim());
                  break;
                }
              }
            },
          ),
          Center(
            child: Container(
              width: 240,
              height: 240,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.primaryLight, width: 3),
                borderRadius: BorderRadius.circular(20),
              ),
            ),
          ),
          Positioned(
            bottom: 42,
            left: 24,
            right: 24,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(180),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Text(
                'Arahkan kamera ke QR Code Kartu Tani Digital petani untuk membuka kuota penebusan otomatis.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
