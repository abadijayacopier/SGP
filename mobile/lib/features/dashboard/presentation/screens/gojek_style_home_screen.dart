import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../gis_mapping/presentation/screens/field_map_screen.dart';
import '../../../pupuk/presentation/screens/kartu_tani_screen.dart';
import '../../../pupuk/presentation/screens/riwayat_tebus_screen.dart';
import '../../../petani/presentation/screens/petani_list_screen.dart';
import '../../../jadwal_tanam/presentation/screens/jadwal_tanam_screen.dart';
import '../../../sync/presentation/screens/sync_screen.dart';
import '../../../hama_opt/presentation/screens/lapor_hama_screen.dart';
import '../../../harga_pasar/presentation/screens/harga_komoditas_screen.dart';
import '../../../auth/presentation/screens/unified_login_screen.dart';

/// Halaman Beranda Modern dengan Desain Super-App ala Gojek
/// Disesuaikan untuk Kebutuhan Pertanian BPP Kecamatan Lembeyan & Multi-Role
class GojekStyleHomeScreen extends StatefulWidget {
  const GojekStyleHomeScreen({super.key});

  @override
  State<GojekStyleHomeScreen> createState() => _GojekStyleHomeScreenState();
}

class _GojekStyleHomeScreenState extends State<GojekStyleHomeScreen> {
  int _currentNavIndex = 0;
  int _pendingSurveys = 0;

  @override
  void initState() {
    super.initState();
    _loadPendingSurveys();
  }

  Future<void> _loadPendingSurveys() async {
    final count = await SyncService.instance.getPendingSurveyCount();
    if (mounted) {
      setState(() => _pendingSurveys = count);
    }
  }

  Future<void> _openWhatsAppPengembang() async {
    final uri = Uri.parse('https://wa.me/6285655620979?text=Halo%20Pak%20Supriyanto,%20saya%20pengguna%20aplikasi%20GIS%20Pertanian%20Lembeyan');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  Future<void> _callPengembang() async {
    final uri = Uri.parse('tel:085655620979');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
    } catch (_) {}
  }

  void _showProfileOrLogin() {
    final user = AuthSessionService.instance.currentUser;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.primarySurface,
                  radius: 26,
                  child: Icon(
                    user != null ? Icons.person : Icons.person_outline,
                    color: AppColors.primaryDark,
                    size: 30,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user != null ? user.name : 'Tamu (Belum Login)',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textMain),
                      ),
                      Text(
                        user != null ? user.roleLabel : 'Masuk untuk akses penuh profil & Kartu Tani',
                        style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                      ),
                      if (user?.nik != null)
                        Text(
                          'NIK: ${user!.nik}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),

            // Card Pengembang Aplikasi
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: Row(
                children: [
                  const Icon(Icons.code, color: AppColors.primary, size: 22),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pengembang Aplikasi:', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                        Text('Supriyanto (085655620979)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryDark)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _openWhatsAppPengembang,
                    icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                    tooltip: 'WhatsApp Pengembang',
                  ),
                  IconButton(
                    onPressed: _callPengembang,
                    icon: const Icon(Icons.phone, color: AppColors.primary, size: 20),
                    tooltip: 'Telepon Pengembang',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            if (user != null) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.logout, color: AppColors.danger),
                title: const Text('Keluar / Ganti Akun', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await AuthSessionService.instance.logout();
                  if (context.mounted) {
                    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const UnifiedLoginScreen()));
                  }
                },
              ),
            ] else ...[
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const UnifiedLoginScreen()));
                  },
                  style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                  icon: const Icon(Icons.login),
                  label: const Text('Login Petani / Petugas Sekarang', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showBppHelpDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.support_agent, color: AppColors.primary),
            SizedBox(width: 8),
            Text('Pusat Bantuan BPP', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Balai Penyuluhan Pertanian (BPP) Kecamatan Lembeyan',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 4),
            const Text('Kabupaten Magetan, Jawa Timur', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            const Divider(height: 16),
            const Text('• Verifikasi e-RDKK & Cetak Kartu Tani', style: TextStyle(fontSize: 12)),
            const Text('• Pendampingan PPL Pemetaan Batas Sawah', style: TextStyle(fontSize: 12)),
            const Text('• Penanganan Serangan Hama Wereng & OPT', style: TextStyle(fontSize: 12)),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(Icons.contact_phone, color: AppColors.primary, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('Kontak Pengembang: Supriyanto (085655620979)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F8),
      body: SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. TOP BAR & SEARCH BAR ALA GOJEK
              _buildTopSearchBar(user),

              // Banner Notifikasi Pending Sync (jika ada survei sawah offline)
              if (_pendingSurveys > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: InkWell(
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()));
                      _loadPendingSurveys();
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.amber),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.sync_problem, color: Colors.amber, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Ada $_pendingSurveys survei sawah offline yang belum terkirim ke server.',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.amber.shade900),
                            ),
                          ),
                          const Text('Kirim', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary)),
                        ],
                      ),
                    ),
                  ),
                ),

              const SizedBox(height: 14),

              // 2. KARTU KUOTA PUPUK SUBSIDI & KARTU TANI (ALA GOPAY WALLET CARD)
              _buildGopayStyleQuotaCard(user),

              const SizedBox(height: 18),

              // 3. GRID 8 MENU LAYANAN UTAMA
              _buildGojekServiceGrid(),

              const SizedBox(height: 20),

              // 4. KARTU AKSES CEPAT PEMETAAN SAWAH (HERO BANNER)
              _buildGisHeroBanner(),

              const SizedBox(height: 18),

              // 5. BANNER INFO MUSIM TANAM & JADWAL PEMUPUKAN
              _buildMusimTanamInfoSection(),

              const SizedBox(height: 16),

              // 6. CARD PENGEMBANG SUPRIYANTO DI BAGIAN BAWAH
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.primaryBorder),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
                        child: const Icon(Icons.verified_user, color: AppColors.primary, size: 22),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Pengembang Aplikasi GIS Lembeyan', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                            Text('Supriyanto • 085655620979', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _openWhatsAppPengembang,
                        icon: const Icon(Icons.chat, color: Color(0xFF25D366), size: 22),
                        tooltip: 'WhatsApp Pengembang',
                      ),
                      IconButton(
                        onPressed: _callPengembang,
                        icon: const Icon(Icons.phone, color: AppColors.primary, size: 22),
                        tooltip: 'Telepon Pengembang',
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),

      // BOTTOM NAVIGATION BAR
      bottomNavigationBar: _buildGojekBottomNav(),
    );
  }

  // Widget 1: Top Bar & Search Bar Input
  Widget _buildTopSearchBar(AuthUser? user) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        children: [
          Row(
            children: [
              // Avatar Profil / Login
              InkWell(
                onTap: _showProfileOrLogin,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.primaryBorder),
                  ),
                  child: Icon(
                    user != null ? Icons.person : Icons.person_outline,
                    color: AppColors.primaryDark,
                    size: 24,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // Greeting & Role
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user != null ? 'Halo, ${user.name} 👋' : 'SGP Lembeyan Mobile 🌾',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMain,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      user != null ? user.roleLabel : 'Kecamatan Lembeyan • Magetan',
                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              // Tombol Sinkronisasi Server
              IconButton(
                icon: Badge(
                  isLabelVisible: _pendingSurveys > 0,
                  label: Text('$_pendingSurveys'),
                  child: const Icon(Icons.sync, color: AppColors.primary),
                ),
                tooltip: 'Sinkronisasi Data',
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()));
                  _loadPendingSurveys();
                },
              ),
              // Tombol Bantuan
              IconButton(
                icon: const Icon(Icons.help_outline, color: AppColors.textMain),
                tooltip: 'Bantuan BPP',
                onPressed: _showBppHelpDialog,
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Floating Search Bar Input
          InkWell(
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PetaniListScreen()));
            },
            borderRadius: BorderRadius.circular(24),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Row(
                children: [
                  Icon(Icons.search, color: AppColors.textMuted, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cari NIK, nama petani, atau blok sawah...',
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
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

  // Widget 2: Kartu Alokasi Kuota Pupuk & Kartu Tani
  Widget _buildGopayStyleQuotaCard(AuthUser? user) {
    final bool isPetani = user?.role == UserRole.petani;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0F000000),
              blurRadius: 10,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF047857), Color(0xFF059669)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.credit_card, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              isPetani ? 'KARTU TANI • ${user?.name}' : 'KUOTA e-RDKK 2026',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textMain,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.primarySurface,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'AKTIF',
                                style: TextStyle(color: AppColors.primaryDark, fontSize: 9, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isPetani
                              ? 'Poktan: ${user?.poktanName ?? "Sri Mulyo"} • Desa ${user?.desa ?? "Kediren"}'
                              : 'Alokasi Pupuk Bersubsidi BPP Lembeyan',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const KartuTaniScreen()));
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primarySurface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text('Detail', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                    ),
                  ),
                ],
              ),
            ),

            // Kuota Ringkasan 3 Pupuk
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _buildQuotaItem('Urea', isPetani ? '67 kg' : '9.200 kg', AppColors.primary),
                  _buildQuotaItem('NPK', isPetani ? '50 kg' : '7.400 kg', AppColors.accentAmber),
                  _buildQuotaItem('Organik', isPetani ? '102 kg' : '3.100 kg', AppColors.accentBlue),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Quick Actions Bar
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              decoration: const BoxDecoration(
                color: Color(0xFF047857),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildGopayActionButton(
                    icon: Icons.qr_code,
                    label: 'Scan Kartu',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const KartuTaniScreen())),
                  ),
                  _buildGopayActionButton(
                    icon: Icons.receipt_long,
                    label: 'Riwayat Tebus',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RiwayatTebusScreen())),
                  ),
                  _buildGopayActionButton(
                    icon: Icons.map,
                    label: 'Ukur Sawah',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldMapScreen())).then((_) => _loadPendingSurveys()),
                  ),
                  _buildGopayActionButton(
                    icon: Icons.calendar_month,
                    label: 'Jadwal Tanam',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const JadwalTanamScreen())),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuotaItem(String label, String value, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: color)),
        ],
      ),
    );
  }

  Widget _buildGopayActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }

  // Widget 3: Grid 8 Layanan Utama (Lengkap & Terhubung)
  Widget _buildGojekServiceGrid() {
    final services = [
      {'title': 'Peta Sawah', 'icon': Icons.map_outlined, 'color': AppColors.primary, 'screen': const FieldMapScreen()},
      {'title': 'Kartu Tani', 'icon': Icons.badge_outlined, 'color': const Color(0xFF047857), 'screen': const KartuTaniScreen()},
      {'title': 'Tebus Pupuk', 'icon': Icons.storefront_outlined, 'color': AppColors.accentAmber, 'screen': const RiwayatTebusScreen()},
      {'title': 'Jadwal Tanam', 'icon': Icons.event_note_outlined, 'color': AppColors.accentBlue, 'screen': const JadwalTanamScreen()},
      {'title': 'Daftar Petani', 'icon': Icons.groups_outlined, 'color': const Color(0xFF0D9488), 'screen': const PetaniListScreen()},
      {'title': 'Lapor Hama', 'icon': Icons.bug_report_outlined, 'color': const Color(0xFFE11D48), 'screen': const LaporHamaScreen()},
      {'title': 'Harga Pasar', 'icon': Icons.trending_up, 'color': const Color(0xFF16A34A), 'screen': const HargaKomoditasScreen()},
      {'title': 'Sinkron Data', 'icon': Icons.sync_outlined, 'color': const Color(0xFF475569), 'screen': const SyncScreen()},
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(color: Color(0x0D000000), blurRadius: 8, offset: Offset(0, 3)),
          ],
        ),
        child: GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: services.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 16,
            crossAxisSpacing: 4,
            childAspectRatio: 0.85,
          ),
          itemBuilder: (context, index) {
            final item = services[index];
            final color = item['color'] as Color;
            final icon = item['icon'] as IconData;
            final title = item['title'] as String;
            final screen = item['screen'] as Widget?;

            return InkWell(
              onTap: () {
                if (screen != null) {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => screen)).then((_) => _loadPendingSurveys());
                }
              },
              borderRadius: BorderRadius.circular(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color.withAlpha(25),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: color, size: 24),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textMain,
                    ),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // Widget 4: Hero Banner GIS Pemetaan
  Widget _buildGisHeroBanner() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        onTap: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldMapScreen())).then((_) => _loadPendingSurveys());
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF047857), Color(0xFF065F46)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [
              BoxShadow(color: Color(0x2A047857), blurRadius: 12, offset: Offset(0, 5)),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(50),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        '🛰️ Satelit Resolusi Tinggi',
                        style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Ukur Poligon Sawah & Reset Patok',
                      style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Rekam batas sempadan, kalkulator dosis pupuk otomatis & sinkron ke web.',
                      style: TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, color: Colors.white, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  // Widget 5: Info Musim Tanam
  Widget _buildMusimTanamInfoSection() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.calendar_today, color: AppColors.primary, size: 18),
                const SizedBox(width: 8),
                const Text(
                  'Kalender Pola Tanam Lembeyan',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textMain),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const JadwalTanamScreen()));
                  },
                  child: const Text('Lihat Semua', style: TextStyle(fontSize: 11, color: AppColors.primary)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              '• MT 1 (Walikan): Komoditas Utama Padi Sawah\n• MT 2 (Kemarau I): Padi / Palawija Jagung Pipil\n• MT 3 (Kemarau II / Rendeng): Palawija Tahan Kering',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  // Widget 6: Bottom Navigation Bar
  Widget _buildGojekBottomNav() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: BottomNavigationBar(
        currentIndex: _currentNavIndex,
        onTap: (index) {
          setState(() => _currentNavIndex = index);
          if (index == 1) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldMapScreen())).then((_) => _loadPendingSurveys());
          } else if (index == 2) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const KartuTaniScreen()));
          } else if (index == 3) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen())).then((_) => _loadPendingSurveys());
          }
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.primaryDark,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
        unselectedLabelStyle: const TextStyle(fontSize: 11),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Beranda'),
          BottomNavigationBarItem(icon: Icon(Icons.map_outlined), label: 'Peta GIS'),
          BottomNavigationBarItem(icon: Icon(Icons.credit_card), label: 'Kartu Tani'),
          BottomNavigationBarItem(icon: Icon(Icons.sync), label: 'Sinkron'),
        ],
      ),
    );
  }
}
