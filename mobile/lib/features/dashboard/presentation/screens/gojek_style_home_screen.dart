import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/biometric_auth_service.dart';
import '../../../../core/services/weather_service.dart';
import '../../../gis_mapping/presentation/screens/field_map_screen.dart';
import '../../../pupuk/presentation/screens/kartu_tani_screen.dart';
import '../../../pupuk/presentation/screens/riwayat_tebus_screen.dart';
import '../../../petani/presentation/screens/petani_list_screen.dart';
import '../../../jadwal_tanam/presentation/screens/jadwal_tanam_screen.dart';
import '../../../pengajuan/presentation/screens/pengajuan_erdkk_screen.dart';
import '../../../notifikasi/presentation/screens/notifikasi_screen.dart';
import '../../../sync/presentation/screens/sync_screen.dart';
import '../../../auth/presentation/screens/unified_login_screen.dart';
import '../../../about/presentation/screens/about_app_screen.dart';

/// Halaman Beranda Utama SGP Lembeyan Mobile
/// 100% Real-Time Sinkron dengan Neon PostgreSQL + Cuaca Live & Rekomendasi Pemupukan + Biometrik Sidik Jari
class GojekStyleHomeScreen extends StatefulWidget {
  const GojekStyleHomeScreen({super.key});

  @override
  State<GojekStyleHomeScreen> createState() => _GojekStyleHomeScreenState();
}

class _GojekStyleHomeScreenState extends State<GojekStyleHomeScreen> {
  int _currentNavIndex = 0;
  int _pendingSurveys = 0;
  int _unreadNotifCount = 0;

  // Data Cuaca Live (/api/cuaca)
  WeatherInfo? _weather;
  bool _weatherLoading = true;

  // Data Kuota Real Neon (/api/cek-kuota atau /api/pupuk/alokasi)
  bool _quotaLoading = true;
  bool _quotaLoadedFromNeon = false;
  double _sisaUreaKg = 0;
  double _sisaNpkKg = 0;
  double _sisaOrganikKg = 0;
  int _totalAlokasiRecords = 0;

  @override
  void initState() {
    super.initState();
    _loadAllDashboardData();
  }

  Future<void> _loadAllDashboardData({bool useGpsForWeather = false}) async {
    await Future.wait([
      _loadPendingSurveys(),
      _loadWeather(useDeviceGps: useGpsForWeather),
      _loadRealNeonQuotas(),
      _loadNotifCounts(),
    ]);
  }

  Future<void> _loadPendingSurveys() async {
    final count = await SyncService.instance.getPendingSurveyCount();
    if (mounted) {
      setState(() => _pendingSurveys = count);
    }
  }

  Future<void> _loadWeather({bool useDeviceGps = false}) async {
    if (mounted) setState(() => _weatherLoading = true);
    final info = await WeatherService.instance.fetchLiveWeather(useDeviceGps: useDeviceGps);
    if (mounted) {
      setState(() {
        _weather = info;
        _weatherLoading = false;
      });
    }
  }

  Future<void> _loadNotifCounts() async {
    try {
      final res = await ApiClient.instance.get('/notifikasi');
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final counts = res.data['counts'] as Map<String, dynamic>?;
        final total = (counts?['totalUnread'] as num?)?.toInt() ?? 0;
        if (mounted) setState(() => _unreadNotifCount = total);
      }
    } catch (_) {}
  }

  Future<void> _loadRealNeonQuotas() async {
    if (mounted) setState(() => _quotaLoading = true);
    final user = AuthSessionService.instance.currentUser;
    final isPetani = user?.role == UserRole.petani && user?.nik != null && user!.nik!.isNotEmpty;

    try {
      if (isPetani) {
        final res = await ApiClient.instance.get('/cek-kuota', queryParameters: {'q': user.nik});
        if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
          final petani = res.data['petani'] as Map<String, dynamic>?;
          final alokasi = (petani?['alokasiPupuk'] as List?) ?? [];
          double u = 0, n = 0, o = 0;
          for (final item in alokasi) {
            final a = item as Map<String, dynamic>;
            u += (a['sisaUreaKg'] as num?)?.toDouble() ?? (a['jatahUreaKg'] as num?)?.toDouble() ?? 0.0;
            n += (a['sisaNpkKg'] as num?)?.toDouble() ?? (a['jatahNpkKg'] as num?)?.toDouble() ?? 0.0;
            o += (a['sisaOrganikKg'] as num?)?.toDouble() ?? (a['jatahOrganikKg'] as num?)?.toDouble() ?? 0.0;
          }
          if (mounted) {
            setState(() {
              _sisaUreaKg = u;
              _sisaNpkKg = n;
              _sisaOrganikKg = o;
              _totalAlokasiRecords = alokasi.length;
              _quotaLoadedFromNeon = true;
              _quotaLoading = false;
            });
          }
          return;
        }
      } else {
        final res = await ApiClient.instance.get('/pupuk/alokasi');
        if (res.statusCode == 200) {
          final raw = res.data;
          final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
          double u = 0, n = 0, o = 0;
          for (final item in items) {
            final a = item as Map<String, dynamic>;
            u += (a['sisaUreaKg'] as num?)?.toDouble() ?? 0.0;
            n += (a['sisaNpkKg'] as num?)?.toDouble() ?? 0.0;
            o += (a['sisaOrganikKg'] as num?)?.toDouble() ?? 0.0;
          }
          if (mounted) {
            setState(() {
              _sisaUreaKg = u;
              _sisaNpkKg = n;
              _sisaOrganikKg = o;
              _totalAlokasiRecords = items.length;
              _quotaLoadedFromNeon = true;
              _quotaLoading = false;
            });
          }
          return;
        }
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _quotaLoading = false;
        _quotaLoadedFromNeon = false;
      });
    }
  }

  String _formatKg(double val) {
    final rounded = val.round().toString();
    final reg = RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))');
    return '${rounded.replaceAllMapped(reg, (m) => '${m[1]}.')} kg';
  }

  Future<void> _showProfileOrLogin() async {
    final user = AuthSessionService.instance.currentUser;
    bool bioAvailable = await BiometricAuthService.instance.isBiometricAvailable();
    bool bioEnabled = await BiometricAuthService.instance.isBiometricEnabled();

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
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
                          user != null ? user.name : 'Belum Masuk',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textMain),
                        ),
                        Text(
                          user != null ? user.roleLabel : 'Masuk untuk akses penuh sistem e-RDKK',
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

              // Pengaturan Sidik Jari Biometrik (jika sudah login & HP mendukung)
              if (user != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: AppColors.primary,
                  secondary: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.fingerprint, color: AppColors.primary, size: 22),
                  ),
                  title: const Text('Login Sidik Jari (Biometrik)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: Text(
                    bioAvailable
                        ? (bioEnabled ? 'Aktif untuk login cepat tanpa ketik ulang' : 'Aktifkan verifikasi sidik jari perangkat')
                        : 'Sensor sidik jari tidak terdeteksi di HP ini',
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                  value: bioEnabled,
                  onChanged: !bioAvailable
                      ? null
                      : (val) async {
                          if (val) {
                            final res = await BiometricAuthService.instance.enableBiometricForUser(user);
                            if (res['success'] == true) {
                              setSheetState(() => bioEnabled = true);
                            }
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(res['message'] ?? ''),
                                  backgroundColor: res['success'] == true ? AppColors.primary : AppColors.danger,
                                ),
                              );
                            }
                          } else {
                            await BiometricAuthService.instance.disableBiometric();
                            setSheetState(() => bioEnabled = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Login Sidik Jari dinonaktifkan.')),
                              );
                            }
                          }
                        },
                ),

              // Link ke Halaman Khusus Tentang Aplikasi & Kontak Pengembang
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.info_outline, color: AppColors.primary, size: 22),
                ),
                title: const Text('Tentang Aplikasi', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: const Text('Informasi Sistem & Pengembang BPP Lembeyan', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textMuted),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutAppScreen()));
                },
              ),

              const SizedBox(height: 8),

              if (user != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.logout, color: AppColors.danger),
                  title: const Text('Keluar / Ganti Akun', style: TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await AuthSessionService.instance.logout();
                    if (mounted) {
                      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const UnifiedLoginScreen()));
                    }
                  },
                )
              else
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const UnifiedLoginScreen()));
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                    icon: const Icon(Icons.login),
                    label: const Text('Masuk ke Sistem', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showWeatherDetailSheet(WeatherInfo w) {
    final isTunda = w.rekStatus.toUpperCase() == 'TUNDA';
    final isWaspada = w.rekStatus.toUpperCase() == 'WASPADA';
    final Color statusColor = isTunda ? AppColors.danger : (isWaspada ? AppColors.accentAmber : AppColors.success);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.5,
        maxChildSize: 0.92,
        expand: false,
        builder: (ctx, scrollCtrl) => ListView(
          controller: scrollCtrl,
          padding: const EdgeInsets.all(20),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cuaca Pertanian & Saran Pemupukan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      Text(w.wilayah, style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                    ],
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 12),

            // Card Kondisi Utama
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
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(_weatherIconData(w.icon), color: Colors.white, size: 44),
                          const SizedBox(width: 14),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${w.suhuC}°C', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)),
                              Text('${w.cuaca} • Terasa ${w.feelsLikeC}°C', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _loadWeather(useDeviceGps: true);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white54),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        ),
                        icon: const Icon(Icons.my_location, size: 14),
                        label: const Text('GPS Saya', style: TextStyle(fontSize: 11)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _buildWeatherMetric('Hujan', '${w.peluangHujan}%'),
                      _buildWeatherMetric('Lembab', '${w.kelembabanPersen}%'),
                      _buildWeatherMetric('Angin', '${w.kecepatanAnginKmH} km/j'),
                      _buildWeatherMetric('UV', w.indeksUv),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Rekomendasi Pemupukan
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(18),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: statusColor.withAlpha(90)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      w.rekBadgeLabel.replaceAll(RegExp(r'[^\x00-\x7F]+'), '').trim(),
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(w.rekHeadline, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.textMain)),
                  const SizedBox(height: 4),
                  Text(w.rekDetail, style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.45)),
                  if (w.rekWaktuIdeal.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Waktu Ideal: ${w.rekWaktuIdeal}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: statusColor)),
                  ],
                ],
              ),
            ),

            // Prakiraan 3 Hari
            if (w.prakiraan3Hari.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Prakiraan 3 Hari & Kelayakan Pemupukan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 8),
              ...w.prakiraan3Hari.map((day) {
                final layak = day['kelayakanPupuk']?.toString() == 'LAYAK';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(_weatherIconData(day['icon']?.toString() ?? ''), color: AppColors.primaryDark, size: 22),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${day['hari']} (${day['tanggal']})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                            Text('${day['cuaca']} • Hujan ${day['peluangHujan']}%', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('${day['suhuMin']}° - ${day['suhuMax']}°C', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          Text(
                            layak ? 'Layak Pupuk' : 'Tunda Pupuk',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: layak ? AppColors.success : AppColors.danger,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
            ],

            // Tips Agronomis Petani
            if (w.tipsPetani.isNotEmpty) ...[
              const SizedBox(height: 14),
              const Text('Tips Agronomis BPP Lembeyan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 8),
              ...w.tipsPetani.map((tip) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• ', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
                        Expanded(child: Text(tip, style: const TextStyle(fontSize: 12, color: AppColors.textMuted, height: 1.4))),
                      ],
                    ),
                  )),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWeatherMetric(String label, String val) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
        const SizedBox(height: 2),
        Text(val, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
      ],
    );
  }

  IconData _weatherIconData(String iconCode) {
    switch (iconCode) {
      case 'cerah':
        return Icons.wb_sunny_rounded;
      case 'hujan_ringan':
        return Icons.grain_rounded;
      case 'hujan_lebat':
        return Icons.thunderstorm_rounded;
      default:
        return Icons.cloud_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6F9),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () => _loadAllDashboardData(),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. TOP HEADER BAR & FLOATING SEARCH
                _buildTopSearchBar(user),

                const SizedBox(height: 14),

                // 2. WIDGET CUACA PERTANIAN LIVE & REKOMENDASI PEMUPUKAN (/api/cuaca)
                _buildLiveWeatherCard(),

                const SizedBox(height: 14),

                // 3. KARTU KUOTA PUPUK REAL NEON & KARTU TANI
                _buildNeonQuotaCard(user),

                const SizedBox(height: 18),

                // 4. GRID 8 MENU LAYANAN 100% REAL NEON
                _buildServiceGrid(user),

                const SizedBox(height: 18),

                // 5. HERO BANNER PEMETAAN SAWAH SATELIT
                _buildGisHeroBanner(),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(user),
    );
  }

  Widget _buildTopSearchBar(AuthUser? user) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: _showProfileOrLogin,
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 42,
                  height: 42,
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user != null ? 'Halo, ${user.name}' : 'SGP Lembeyan Mobile',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMain,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      user != null ? user.roleLabel : 'BPP Kecamatan Lembeyan • Magetan',
                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                    ),
                  ],
                ),
              ),
              // Tombol Notifikasi Live
              IconButton(
                icon: Badge(
                  isLabelVisible: _unreadNotifCount > 0,
                  label: Text('$_unreadNotifCount'),
                  child: const Icon(Icons.notifications_outlined, color: AppColors.textMain),
                ),
                tooltip: 'Notifikasi BPP',
                onPressed: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const NotifikasiScreen()))
                      .then((_) => _loadNotifCounts());
                },
              ),
              // Tombol Sinkronisasi Server
              IconButton(
                icon: Badge(
                  isLabelVisible: _pendingSurveys > 0,
                  label: Text('$_pendingSurveys'),
                  child: const Icon(Icons.sync, color: AppColors.primary),
                ),
                tooltip: 'Sinkronisasi Data Neon',
                onPressed: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()));
                  _loadAllDashboardData();
                },
              ),
              // Tombol Tentang Aplikasi
              IconButton(
                icon: const Icon(Icons.info_outline, color: AppColors.textMain),
                tooltip: 'Tentang Aplikasi',
                onPressed: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutAppScreen()));
                },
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
                      'Cari NIK atau nama petani e-RDKK Lembeyan...',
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

  Widget _buildLiveWeatherCard() {
    if (_weatherLoading && _weather == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
          ),
          child: const Row(
            children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
              SizedBox(width: 12),
              Text('Memuat cuaca live & saran pemupukan Lembeyan...', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
            ],
          ),
        ),
      );
    }

    if (_weather == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: InkWell(
          onTap: () => _loadWeather(),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.border),
            ),
            child: const Row(
              children: [
                Icon(Icons.cloud_off_outlined, color: AppColors.textMuted),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Cuaca live belum dimuat (ketuk untuk segarkan)', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                ),
                Icon(Icons.refresh, color: AppColors.primary, size: 18),
              ],
            ),
          ),
        ),
      );
    }

    final w = _weather!;
    final isTunda = w.rekStatus.toUpperCase() == 'TUNDA';
    final isWaspada = w.rekStatus.toUpperCase() == 'WASPADA';
    final Color statusColor = isTunda ? AppColors.danger : (isWaspada ? AppColors.accentAmber : AppColors.success);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        onTap: () => _showWeatherDetailSheet(w),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 3)),
            ],
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFECFEFF),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(_weatherIconData(w.icon), color: const Color(0xFF0F766E), size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '${w.suhuC}°C • ${w.cuaca}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: AppColors.textMain),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '(Hujan ${w.peluangHujan}%)',
                              style: const TextStyle(fontSize: 11, color: AppColors.accentBlue, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${w.wilayah} • Lembab ${w.kelembabanPersen}% • Angin ${w.kecepatanAnginKmH} km/j',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.textMuted),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: statusColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: statusColor.withAlpha(70)),
                ),
                child: Row(
                  children: [
                    Icon(
                      isTunda ? Icons.warning_amber_rounded : Icons.eco_outlined,
                      size: 16,
                      color: statusColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        w.rekBadgeLabel.replaceAll(RegExp(r'[^\x00-\x7F]+'), '').trim(),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: statusColor),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Text('Detail', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNeonQuotaCard(AuthUser? user) {
    final bool isPetani = user?.role == UserRole.petani;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 4)),
          ],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primarySurface,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.credit_card, color: AppColors.primaryDark, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                isPetani ? 'KARTU TANI • ${user?.name}' : 'SISA KUOTA e-RDKK REAL',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.textMain,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: _quotaLoadedFromNeon ? AppColors.primarySurface : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _quotaLoadedFromNeon ? 'NEON LIVE' : 'OFFLINE',
                                style: TextStyle(
                                  color: _quotaLoadedFromNeon ? AppColors.primaryDark : AppColors.textMuted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isPetani
                              ? 'Poktan ${user?.poktanName ?? "-"} • Desa ${user?.desa ?? "-"}'
                              : 'Sinkron $_totalAlokasiRecords alokasi petani BPP Lembeyan',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => KartuTaniScreen(initialNik: isPetani ? user?.nik : null),
                        ),
                      );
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

            // Kuota Ringkasan 3 Pupuk Real dari Neon
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _quotaLoading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: LinearProgressIndicator(color: AppColors.primary, minHeight: 3),
                    )
                  : Row(
                      children: [
                        _buildQuotaItem('Urea', _quotaLoadedFromNeon ? _formatKg(_sisaUreaKg) : '--', AppColors.primary),
                        _buildQuotaItem('NPK', _quotaLoadedFromNeon ? _formatKg(_sisaNpkKg) : '--', AppColors.accentAmber),
                        _buildQuotaItem('Organik', _quotaLoadedFromNeon ? _formatKg(_sisaOrganikKg) : '--', AppColors.accentBlue),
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
                  _buildQuickAction(
                    icon: Icons.qr_code,
                    label: 'Kartu Tani',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => KartuTaniScreen(initialNik: isPetani ? user?.nik : null)),
                    ),
                  ),
                  _buildQuickAction(
                    icon: Icons.receipt_long,
                    label: 'Kuota & Tebus',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RiwayatTebusScreen())),
                  ),
                  _buildQuickAction(
                    icon: Icons.map,
                    label: 'Ukur Sawah',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldMapScreen()))
                        .then((_) => _loadPendingSurveys()),
                  ),
                  _buildQuickAction(
                    icon: Icons.assignment_outlined,
                    label: 'Pengajuan',
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PengajuanErdkkScreen())),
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

  Widget _buildQuickAction({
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
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }

  // 8 Layanan Utama — 100% Terhubung Real ke Neon PostgreSQL
  Widget _buildServiceGrid(AuthUser? user) {
    final bool isPetani = user?.role == UserRole.petani;

    final services = [
      {'title': 'Peta Sawah', 'icon': Icons.map_outlined, 'color': AppColors.primary, 'screen': const FieldMapScreen()},
      {'title': 'Kartu Tani', 'icon': Icons.badge_outlined, 'color': const Color(0xFF047857), 'screen': KartuTaniScreen(initialNik: isPetani ? user?.nik : null)},
      {'title': 'Kuota & Tebus', 'icon': Icons.storefront_outlined, 'color': AppColors.accentAmber, 'screen': const RiwayatTebusScreen()},
      {'title': 'Daftar Petani', 'icon': Icons.groups_outlined, 'color': const Color(0xFF0D9488), 'screen': const PetaniListScreen()},
      {'title': 'Pengajuan', 'icon': Icons.assignment_outlined, 'color': AppColors.accentBlue, 'screen': const PengajuanErdkkScreen()},
      {'title': 'Notifikasi', 'icon': Icons.notifications_active_outlined, 'color': const Color(0xFFD97706), 'screen': const NotifikasiScreen()},
      {'title': 'Jadwal Tanam', 'icon': Icons.event_note_outlined, 'color': const Color(0xFF16A34A), 'screen': const JadwalTanamScreen()},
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
            childAspectRatio: 0.88,
          ),
          itemBuilder: (context, index) {
            final item = services[index];
            final Color color = item['color'] as Color;
            return InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => item['screen'] as Widget),
                ).then((_) => _loadAllDashboardData());
              },
              borderRadius: BorderRadius.circular(14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: color.withAlpha(25),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(item['icon'] as IconData, color: color, size: 24),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item['title'] as String,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textMain),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildGisHeroBanner() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        onTap: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldMapScreen()))
              .then((_) => _loadPendingSurveys());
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
                        'Satelit GIS Resolusi Tinggi',
                        style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Ukur Poligon Sawah & Sinkron ke Web',
                      style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Petakan batas sempadan real-time langsung ke database Neon BPP Lembeyan.',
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

  Widget _buildBottomNav(AuthUser? user) {
    final bool isPetani = user?.role == UserRole.petani;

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
            Navigator.push(context, MaterialPageRoute(builder: (_) => const FieldMapScreen()))
                .then((_) => _loadPendingSurveys());
          } else if (index == 2) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => KartuTaniScreen(initialNik: isPetani ? user?.nik : null)),
            );
          } else if (index == 3) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()))
                .then((_) => _loadAllDashboardData());
          }
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.primaryDark,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontSize: 11),
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: 'Beranda'),
          BottomNavigationBarItem(icon: Icon(Icons.map_outlined), activeIcon: Icon(Icons.map), label: 'Peta GIS'),
          BottomNavigationBarItem(icon: Icon(Icons.badge_outlined), activeIcon: Icon(Icons.badge), label: 'Kartu Tani'),
          BottomNavigationBarItem(icon: Icon(Icons.sync_outlined), activeIcon: Icon(Icons.sync), label: 'Sinkron'),
        ],
      ),
    );
  }
}
