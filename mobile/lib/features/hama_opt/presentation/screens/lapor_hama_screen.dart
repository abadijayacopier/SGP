import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/auth_session_service.dart';

class LaporHamaScreen extends StatefulWidget {
  const LaporHamaScreen({super.key});

  @override
  State<LaporHamaScreen> createState() => _LaporHamaScreenState();
}

class _LaporHamaScreenState extends State<LaporHamaScreen> {
  final _formKey = GlobalKey<FormState>();
  String _selectedHama = 'Wereng Batang Coklat (WBC)';
  String _selectedSeverity = 'Sedang (Pencegahan & Pengendalian)';
  String _selectedDesa = 'Kediren';
  final TextEditingController _lokasiController = TextEditingController(text: 'Blok Sawah Krajan');
  final TextEditingController _catatanController = TextEditingController();
  bool _isSubmitting = false;

  final List<String> _daftarHama = [
    'Wereng Batang Coklat (WBC)',
    'Penggerek Batang Padi (Sundep / Beluk)',
    'Tikus Sawah',
    'Penyakit Blas / Kresek (Xanthomonas)',
    'Ulat Grayak (Spodoptera)',
    'Walang Sangit',
    'Lainnya / Gejala Tidak Dikenal',
  ];

  final List<String> _daftarDesa = [
    'Kediren',
    'Pupus',
    'Kedungpanji',
    'Lembeyan Kulon',
    'Lembeyan Wetan',
    'Tapen',
    'Tunggur',
    'Krowe',
    'Dukuh',
  ];

  @override
  void dispose() {
    _lokasiController.dispose();
    _catatanController.dispose();
    super.dispose();
  }

  void _submitLaporan() {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSubmitting = true);
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle, color: AppColors.success),
              SizedBox(width: 8),
              Text('Laporan Terkirim', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ],
          ),
          content: Text(
            'Laporan serangan $_selectedHama di Desa $_selectedDesa telah berhasil diteruskan ke tim PPL BPP Kecamatan Lembeyan untuk peninjauan lapangan dan bantuan obat/pestisida.',
            style: const TextStyle(fontSize: 13),
          ),
          actions: [
            ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pop(context);
              },
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
              child: const Text('Kembali ke Beranda'),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Lapor Serangan Hama (OPT)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Info Banner
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primarySurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.primaryBorder),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.bug_report, color: AppColors.primaryDark, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Peringatan Dini BPP Lembeyan',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryDark),
                          ),
                          Text(
                            'Pelapor: ${user?.name ?? "Petani Lembeyan"} • Poktan: ${user?.poktanName ?? "Sri Mulyo"}',
                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
              const Text('Jenis Hama / Penyakit Tanaman', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: _selectedHama,
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                items: _daftarHama.map((h) => DropdownMenuItem(value: h, child: Text(h, style: const TextStyle(fontSize: 13)))).toList(),
                onChanged: (v) => setState(() => _selectedHama = v!),
              ),

              const SizedBox(height: 14),
              const Text('Desa Wilayah Sawah', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: _selectedDesa,
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
                items: _daftarDesa.map((d) => DropdownMenuItem(value: d, child: Text('Desa $d', style: const TextStyle(fontSize: 13)))).toList(),
                onChanged: (v) => setState(() => _selectedDesa = v!),
              ),

              const SizedBox(height: 14),
              const Text('Nama Blok / Hamparan Sawah', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _lokasiController,
                decoration: InputDecoration(
                  hintText: 'Contoh: Blok Sawah Lor Pompa Air',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  filled: true,
                  fillColor: Colors.white,
                ),
                validator: (v) => (v == null || v.isEmpty) ? 'Lokasi sawah wajib diisi' : null,
              ),

              const SizedBox(height: 14),
              const Text('Tingkat Keparahan / Luas Serangan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: _selectedSeverity,
                decoration: InputDecoration(
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  filled: true,
                  fillColor: Colors.white,
                ),
                items: [
                  'Ringan (Spot kecil di bawah 0.1 Ha)',
                  'Sedang (Pencegahan & Pengendalian)',
                  'Berat (Puso / Perlu Penanganan Darurat)',
                ].map((s) => DropdownMenuItem(value: s, child: Text(s, style: const TextStyle(fontSize: 13)))).toList(),
                onChanged: (v) => setState(() => _selectedSeverity = v!),
              ),

              const SizedBox(height: 14),
              const Text('Keterangan Tambahan / Gejala', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 6),
              TextFormField(
                controller: _catatanController,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Tuliskan ciri daun menguning, batang patah, atau kebutuhan bantuan obat...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                  filled: true,
                  fillColor: Colors.white,
                ),
              ),

              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isSubmitting ? null : _submitLaporan,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  icon: _isSubmitting
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : const Icon(Icons.send),
                  label: Text(_isSubmitting ? 'Mengirim...' : 'Kirim Laporan ke PPL BPP', style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
