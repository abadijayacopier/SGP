import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/app_update_service.dart';

class AboutAppScreen extends StatelessWidget {
  const AboutAppScreen({super.key});

  Future<void> _openWhatsApp() async {
    final uri = Uri.parse('https://wa.me/6285655620979?text=Halo%20Pak%20Supriyanto,%20saya%20pengguna%20aplikasi%20GIS%20Pertanian%20Lembeyan');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  Future<void> _callPhone() async {
    final uri = Uri.parse('tel:085655620979');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Tentang Aplikasi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const SizedBox(height: 10),
            // Logo Aplikasi
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(color: Colors.black.withAlpha(20), blurRadius: 12, offset: const Offset(0, 4)),
                ],
              ),
              child: Image.asset(
                'assets/icons/app_icon.png',
                width: 64,
                height: 64,
                errorBuilder: (ctx, err, stack) => const Icon(Icons.agriculture, color: AppColors.primaryDark, size: 60),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'SGP - GIS Pertanian Lembeyan',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textMain),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: FutureBuilder(
                future: AppUpdateService.instance.getInstalledVersion(),
                builder: (context, snapshot) {
                  final ver = snapshot.data;
                  final label = ver != null
                      ? 'Versi ${ver.versionName} (Build ${ver.buildNumber} • Rilis Resmi BPP)'
                      : 'Versi 1.3.0 (Rilis Resmi BPP)';
                  return Text(
                    label,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                  );
                },
              ),
            ),
            const SizedBox(height: 20),

            // Card Deskripsi
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.border),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Deskripsi Sistem', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textMain)),
                  SizedBox(height: 8),
                  Text(
                    'Sistem Informasi Pertanian & Spasial Terpadu (SGP) dikembangkan untuk Balai Penyuluhan Pertanian (BPP) Kecamatan Lembeyan, Kabupaten Magetan.\n\nAplikasi ini mengintegrasikan pemetaan poligon sawah satelit (GIS), validasi batas sempadan lahan, pengelolaan alokasi pupuk bersubsidi e-RDKK, penebusan Kartu Tani digital, dan monitoring musim tanam secara offline-first.',
                    style: TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.5),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Card Pengembang Aplikasi (Supriyanto)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primaryBorder),
                boxShadow: [
                  BoxShadow(color: Colors.black.withAlpha(10), blurRadius: 8, offset: const Offset(0, 2)),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
                        child: const Icon(Icons.engineering, color: AppColors.primaryDark, size: 24),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Pengembang Aplikasi', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                            Text('Supriyanto', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textMain)),
                            Text('085655620979', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _openWhatsApp,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF25D366),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.chat, size: 18),
                          label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _callPhone,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: const Icon(Icons.phone, size: 18),
                          label: const Text('Telepon', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),
            const Text(
              'Pemerintah Kecamatan Lembeyan • Kabupaten Magetan\nJawa Timur, Indonesia',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }
}
