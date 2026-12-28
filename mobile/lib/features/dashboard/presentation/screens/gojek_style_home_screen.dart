import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/weather_service.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../gis_mapping/presentation/screens/field_map_screen.dart';
import '../../../pupuk/presentation/screens/kartu_tani_screen.dart';
import '../../../pupuk/presentation/screens/riwayat_tebus_screen.dart';
import '../../../petani/presentation/screens/petani_list_screen.dart';
import '../../../jadwal_tanam/presentation/screens/jadwal_tanam_screen.dart';
import '../../../gapoktan/presentation/screens/gapoktan_puap_screen.dart';
import '../../../opt/presentation/screens/laporan_opt_screen.dart';
import '../../../ltt_ubinan/presentation/screens/ltt_ubinan_screen.dart';
import '../../../kios/presentation/screens/stok_kios_screen.dart';
import '../../../buku_kas/presentation/screens/buku_kas_poktan_screen.dart';
import '../../../pengajuan/presentation/screens/pengajuan_erdkk_screen.dart';
import '../../../notifikasi/presentation/screens/notifikasi_screen.dart';
import '../../../sync/presentation/screens/sync_screen.dart';
import '../../../settings/presentation/screens/settings_screen.dart';

/// Halaman Beranda Utama SGP Lembeyan Mobile
/// Rapi tanpa menu duplikat, dilengkapi Cuaca Live, Kuota Real Neon, Statistik Lahan Terpetakan, dan Pengaturan
class GojekStyleHomeScreen extends StatefulWidget {
  const GojekStyleHomeScreen({super.key});

  @override
  State<GojekStyleHomeScreen> createState() => _GojekStyleHomeScreenState();
}

class _GojekStyleHomeScreenState extends State<GojekStyleHomeScreen> with WidgetsBindingObserver {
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

  // Statistik Lahan Terpetakan Real (/api/lahan)
  int _totalLahanMapped = 0;
  double _totalLuasMappedHa = 0;

  // Ringkasan Gapoktan & PUAP (khusus login peran GAPOKTAN)
  Map<String, dynamic>? _gapoktanSummary;
  bool _gapoktanLoading = false;

  // Peringatan Dini Serangan Hama / Penyakit (OPT)
  List<Map<String, dynamic>> _optPeringatan = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.instance.unreadCountNotifier.addListener(_onUnreadNotifChanged);
    _loadAllDashboardData();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await NotificationService.instance.requestPermission();
      NotificationService.instance.startPolling();
      if (mounted) {
        AppUpdateService.instance.checkForUpdate(context);
      }
    });
  }

  void _onUnreadNotifChanged() {
    if (mounted) {
      setState(() {
        _unreadNotifCount = NotificationService.instance.unreadCountNotifier.value;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotificationService.instance.checkNow(triggerSystemNotif: true);
      _loadOptPeringatan();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.instance.unreadCountNotifier.removeListener(_onUnreadNotifChanged);
    NotificationService.instance.stopPolling();
    super.dispose();
  }

  Future<void> _loadAllDashboardData({bool useGpsForWeather = false}) async {
    await Future.wait([
      AuthSessionService.instance.refreshCurrentUserPermissions(),
      _loadPendingSurveys(),
      _loadWeather(useDeviceGps: useGpsForWeather),
      _loadRealNeonQuotas(),
      _loadGapoktanSummary(),
      _loadOptPeringatan(),
      _loadNotifCounts(),
      _loadLahanStats(),
    ]);
    if (mounted) setState(() {});
  }

  Future<void> _loadOptPeringatan() async {
    try {
      final res = await ApiClient.instance.get('/opt', queryParameters: {'aktifOnly': '1'});
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final list = (res.data['peringatan'] as List?) ?? [];
        if (mounted) {
          setState(() {
            _optPeringatan = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _loadGapoktanSummary() async {
    final user = AuthSessionService.instance.currentUser;
    if (user?.role != UserRole.gapoktan) return;
    final scopeDesa = (user?.desa ?? '')
        .replaceFirst(RegExp(r'^desa\s+', caseSensitive: false), '')
        .trim();
    if (mounted) setState(() => _gapoktanLoading = true);
    try {
      final res = await ApiClient.instance.get(
        '/gapoktan',
        queryParameters: {'desa': scopeDesa.isNotEmpty ? scopeDesa : '__none__'},
      );
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final list = (res.data['data'] as List?) ?? [];
        if (mounted) {
          setState(() {
            _gapoktanSummary = list.isNotEmpty ? Map<String, dynamic>.from(list.first as Map) : null;
            _gapoktanLoading = false;
          });
        }
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _gapoktanLoading = false);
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
    await NotificationService.instance.checkNow(triggerSystemNotif: true);
    if (mounted) {
      setState(() => _unreadNotifCount = NotificationService.instance.unreadCountNotifier.value);
    }
  }

  Future<void> _loadLahanStats() async {
    try {
      final res = await ApiClient.instance.get('/lahan');
      if (res.statusCode == 200) {
        final raw = res.data;
        final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
        double totalHa = 0;
        for (final item in items) {
          totalHa += ((item as Map)['luasHa'] as num?)?.toDouble() ?? 0.0;
        }
        if (mounted) {
          setState(() {
            _totalLahanMapped = items.length;
            _totalLuasMappedHa = totalHa;
          });
        }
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

  void _openSettings() {
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()))
        .then((_) => _loadAllDashboardData());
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
            if (w.prakiraan3Hari.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text('Prakiraan 3 Hari & Kelayakan Pemupukan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 8),
              ...w.prakiraan3Hari.map((day) {
                final layak = day['kelayakanPupuk']?.toString() == 'LAYAK';
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(12)),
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
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 680;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. TOP HEADER BAR & PENCARIAN PETANI
                    _buildTopSearchBar(user),

                    const SizedBox(height: 12),

                    // 2 & 3. CUACA + KUOTA/GAPOKTAN (2 kolom di tablet, bertumpuk di HP)
                    if (isWide)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildLiveWeatherCard(noOuterPadding: true)),
                            const SizedBox(width: 12),
                            Expanded(child: _buildNeonQuotaCard(user, noOuterPadding: true)),
                          ],
                        ),
                      )
                    else ...[
                      _buildLiveWeatherCard(),
                      const SizedBox(height: 12),
                      _buildNeonQuotaCard(user),
                    ],

                    if (_optPeringatan.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _buildOptEarlyWarningBanner(),
                    ],

                    const SizedBox(height: 12),

                    // 4. GRID MENU UTAMA COMPACT & RESPONSIF (TANPA JARAK REGANG)
                    _buildServiceGrid(user),

                    const SizedBox(height: 12),

                    // 5. RINGKASAN STATISTIK LAHAN TERPETAKAN & STATUS SINKRONISASI NEON
                    _buildNeonStatsCard(),

                    const SizedBox(height: 20),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomNav(user),
    );
  }

  Widget _buildTopSearchBar(AuthUser? user) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF064E3B), Color(0xFF047857), Color(0xFF0F766E)],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              InkWell(
                onTap: _openSettings,
                borderRadius: BorderRadius.circular(22),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(35),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withAlpha(90), width: 1.5),
                  ),
                  child: Icon(
                    user != null ? Icons.person : Icons.person_outline,
                    color: Colors.white,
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
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Colors.white),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(30),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        user != null ? user.roleLabel : 'BPP Kecamatan Lembeyan • Magetan',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              _headerActionBtn(
                tooltip: 'Notifikasi BPP',
                badgeCount: _unreadNotifCount,
                icon: Icons.notifications_outlined,
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const NotifikasiScreen()))
                      .then((_) => _loadNotifCounts());
                },
              ),
              const SizedBox(width: 6),
              _headerActionBtn(
                tooltip: 'Sinkronisasi Data Neon',
                badgeCount: _pendingSurveys,
                icon: Icons.sync,
                onTap: () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()));
                  _loadAllDashboardData();
                },
              ),
              const SizedBox(width: 6),
              _headerActionBtn(
                tooltip: 'Pengaturan',
                badgeCount: 0,
                icon: Icons.settings_outlined,
                onTap: _openSettings,
              ),
            ],
          ),
          const SizedBox(height: 12),
          InkWell(
            onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const PetaniListScreen()));
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))],
              ),
              child: const Row(
                children: [
                  Icon(Icons.search, color: AppColors.primaryDark, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Cari NIK atau nama petani e-RDKK Lembeyan...',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Icon(Icons.tune_rounded, color: AppColors.textMuted, size: 18),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerActionBtn({
    required String tooltip,
    required int badgeCount,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(28),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Center(
            child: Badge(
              isLabelVisible: badgeCount > 0,
              label: Text('$badgeCount', style: const TextStyle(fontSize: 9)),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveWeatherCard({bool noOuterPadding = false}) {
    final outerPad = noOuterPadding ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16);
    if (_weatherLoading && _weather == null) {
      return Padding(
        padding: outerPad,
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
        padding: outerPad,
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
                Expanded(child: Text('Cuaca live belum dimuat (ketuk untuk segarkan)', style: TextStyle(fontSize: 12, color: AppColors.textMuted))),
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
      padding: outerPad,
      child: InkWell(
        onTap: () => _showWeatherDetailSheet(w),
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.border),
            boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 3))],
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFFECFEFF), borderRadius: BorderRadius.circular(14)),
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
                    Icon(isTunda ? Icons.warning_amber_rounded : Icons.eco_outlined, size: 16, color: statusColor),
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

  Widget _buildNeonQuotaCard(AuthUser? user, {bool noOuterPadding = false}) {
    if (user?.role == UserRole.gapoktan) {
      return _buildGapoktanHeroCard(user!, noOuterPadding: noOuterPadding);
    }
    final bool isPetani = user?.role == UserRole.petani;

    return Padding(
      padding: noOuterPadding ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 4))],
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(12)),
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
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textMain),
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
                        MaterialPageRoute(builder: (_) => KartuTaniScreen(initialNik: isPetani ? user?.nik : null)),
                      );
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(8)),
                      child: const Text('Detail', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                    ),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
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

  // Layanan Utama — Tersaring Dinamis Berdasarkan Hak Akses Per Petugas dari Neon
  String _fmtRpShort(num? v) {
    final val = (v ?? 0).round();
    final s = val.abs().toString().replaceAllMapped(
          RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
          (m) => '${m[1]}.',
        );
    return '${val < 0 ? "-" : ""}Rp $s';
  }

  Widget _buildGapoktanHeroCard(AuthUser user, {bool noOuterPadding = false}) {
    final g = _gapoktanSummary;
    final ring = (g?['ringkasan'] as Map?) ?? {};
    final poktans = (g?['poktan'] as List?) ?? [];
    final saldoKas = (ring['saldoKas'] as num?) ?? 0;
    final danaBeredar = (ring['danaBeredar'] as num?) ?? 0;
    final pinjamanAktif = (ring['pinjamanAktif'] as num?)?.toInt() ?? 0;
    final belumAtur = g?['aturanBelumDiatur'] == true;
    final desaLabel = g?['desa']?.toString() ??
        (user.desa ?? '').replaceFirst(RegExp(r'^desa\s+', caseSensitive: false), '').trim();

    return Padding(
      padding: noOuterPadding ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        onTap: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const GapoktanPuapScreen()))
              .then((_) => _loadAllDashboardData());
        },
        borderRadius: BorderRadius.circular(20),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFCCFBF1)),
            boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 4))],
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDFA),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.account_balance_rounded, color: Color(0xFF0F766E), size: 22),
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
                                  g != null ? 'GAPOKTAN ${g['nama']}' : 'GAPOKTAN & DANA PUAP',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.textMain),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: g != null ? AppColors.primarySurface : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  g != null ? 'NEON LIVE' : (_gapoktanLoading ? 'MUAT...' : 'BELUM SET'),
                                  style: TextStyle(
                                    color: g != null ? AppColors.primaryDark : AppColors.textMuted,
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            g != null
                                ? 'Desa $desaLabel • ${poktans.length} Poktan • ${g['jumlahPetani'] ?? 0} Petani'
                                : 'Wilayah Desa ${desaLabel.isEmpty ? "-" : desaLabel} • Ketuk untuk kelola PUAP',
                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F766E),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text('Kelola', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white)),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Saldo Kas PUAP', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(_fmtRpShort(saldoKas), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.primaryDark)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Dana Beredar', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(_fmtRpShort(danaBeredar), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.accentBlue)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text('Pinjaman Aktif', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                        const SizedBox(height: 2),
                        Text('$pinjamanAktif berkas', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFF0F766E))),
                      ],
                    ),
                  ],
                ),
              ),
              if (belumAtur)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.vertical(bottom: Radius.circular(20)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, size: 15, color: Color(0xFFB45309)),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Aturan PUAP desa belum disimpan — ketuk untuk atur',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF92400E)),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOptEarlyWarningBanner() {
    final first = _optPeringatan.first;
    final darurat = first['tingkat'] == 'DARURAT';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: InkWell(
        onTap: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const LaporanOptScreen()))
              .then((_) => _loadAllDashboardData());
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: darurat ? const Color(0xFFFFF1F2) : const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: darurat ? const Color(0xFFFECDD3) : const Color(0xFFFDE68A)),
          ),
          child: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: darurat ? AppColors.danger : AppColors.accentAmber, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'WASPADA ${first['namaOpt'].toString().toUpperCase()} · DESA ${first['desa'].toString().toUpperCase()}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: darurat ? const Color(0xFF9F1239) : const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      first['pesan']?.toString() ?? '',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppColors.textMain),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildServiceGrid(AuthUser? user) {
    final bool isPetani = user?.role == UserRole.petani;
    final bool isGapoktan = user?.role == UserRole.gapoktan;
    bool can(String permKey) => user == null ? true : user.hasPermission(permKey);

    final gapoktanTile = {'title': 'Gapoktan PUAP', 'icon': Icons.account_balance_outlined, 'color': const Color(0xFF0F766E), 'screen': const GapoktanPuapScreen()};
    final hasGapoktan = can(AppPermissions.gapoktanLihat) || can(AppPermissions.gapoktanKelola) || can(AppPermissions.puapTransaksi);

    final allServices = <Map<String, dynamic>>[
      if (isGapoktan && hasGapoktan) gapoktanTile,
      if (can(AppPermissions.petaGis))
        {'title': 'Peta Sawah', 'icon': Icons.map_outlined, 'color': AppColors.primary, 'screen': const FieldMapScreen()},
      if (can(AppPermissions.daftarPetani))
        {'title': 'Daftar Petani', 'icon': Icons.groups_outlined, 'color': const Color(0xFF0D9488), 'screen': const PetaniListScreen()},
      if (can(AppPermissions.kartuTani))
        {'title': 'Kartu Tani', 'icon': Icons.badge_outlined, 'color': const Color(0xFF047857), 'screen': KartuTaniScreen(initialNik: isPetani ? user?.nik : null)},
      if (can(AppPermissions.kuotaTebus))
        {'title': 'Kuota & Tebus', 'icon': Icons.storefront_outlined, 'color': AppColors.accentAmber, 'screen': const RiwayatTebusScreen()},
      if (can(AppPermissions.pengajuanErdkk) || can(AppPermissions.verifikasiPpl) || can(AppPermissions.pengesahanDinas))
        {'title': 'Pengajuan', 'icon': Icons.assignment_outlined, 'color': AppColors.accentBlue, 'screen': const PengajuanErdkkScreen()},
      if (can(AppPermissions.notifikasi))
        {'title': 'Notifikasi', 'icon': Icons.notifications_active_outlined, 'color': const Color(0xFFD97706), 'screen': const NotifikasiScreen()},
      if (can(AppPermissions.jadwalTanam))
        {'title': 'Jadwal Tanam', 'icon': Icons.event_note_outlined, 'color': const Color(0xFF16A34A), 'screen': const JadwalTanamScreen()},
      if (can(AppPermissions.laporanOpt) || can(AppPermissions.tindakLanjutOpt))
        {'title': 'Lapor Hama', 'icon': Icons.bug_report_outlined, 'color': AppColors.danger, 'screen': const LaporanOptScreen()},
      {'title': 'LTT & Ubinan', 'icon': Icons.agriculture_outlined, 'color': const Color(0xFF15803D), 'screen': const LttUbinanScreen()},
      if (user?.role == UserRole.admin || user?.role == UserRole.kios || user?.role == UserRole.ppl)
        {'title': 'Stok Kios DO', 'icon': Icons.warehouse_outlined, 'color': const Color(0xFFB45309), 'screen': const StokKiosScreen()},
      if (user?.role == UserRole.admin || user?.role == UserRole.poktan || user?.role == UserRole.ppl || user?.role == UserRole.gapoktan)
        {'title': 'Buku Kas', 'icon': Icons.account_balance_wallet_outlined, 'color': const Color(0xFF0F766E), 'screen': const BukuKasPoktanScreen()},
      if (!isGapoktan && hasGapoktan) gapoktanTile,
      {'title': 'Pengaturan', 'icon': Icons.settings_outlined, 'color': const Color(0xFF475569), 'screen': const SettingsScreen()},
    ];
    final services = allServices;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.grid_view_rounded, size: 17, color: AppColors.primaryDark),
                    SizedBox(width: 7),
                    Text(
                      'Layanan Utama',
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.textMain),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primarySurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${services.length} Menu',
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final cols = w >= 860 ? 6 : (w >= 580 ? 5 : 4);
                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: services.length,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 8,
                    mainAxisExtent: 86,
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
                              color: color.withAlpha(22),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: color.withAlpha(45)),
                            ),
                            child: Icon(item['icon'] as IconData, color: color, size: 23),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item['title'] as String,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMain,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNeonStatsCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.cloud_done_outlined, color: AppColors.primary, size: 18),
                    SizedBox(width: 8),
                    Text('Ringkasan Database Neon BPP', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                  ],
                ),
                InkWell(
                  onTap: () {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()))
                        .then((_) => _loadAllDashboardData());
                  },
                  child: const Text('Sinkronkan', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: AppColors.primary)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                _buildStatMiniBox('Petak Terpetakan', '$_totalLahanMapped petak', AppColors.primaryDark),
                const SizedBox(width: 10),
                _buildStatMiniBox('Total Luas GIS', '${_totalLuasMappedHa.toStringAsFixed(2)} Ha', AppColors.accentBlue),
                const SizedBox(width: 10),
                _buildStatMiniBox('Antrean Offline', '$_pendingSurveys survei', _pendingSurveys > 0 ? AppColors.accentAmber : AppColors.textMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatMiniBox(String label, String value, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
            const SizedBox(height: 3),
            Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNav(AuthUser? user) {
    final bool isPetani = user?.role == UserRole.petani;
    final bool isGapoktan = user?.role == UserRole.gapoktan;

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
            final Widget target = isGapoktan ? const GapoktanPuapScreen() : const FieldMapScreen();
            Navigator.push(context, MaterialPageRoute(builder: (_) => target)).then((_) {
              if (mounted) setState(() => _currentNavIndex = 0);
              _loadAllDashboardData();
            });
          } else if (index == 2) {
            final Widget target = isGapoktan
                ? const PetaniListScreen()
                : KartuTaniScreen(initialNik: isPetani ? user?.nik : null);
            Navigator.push(context, MaterialPageRoute(builder: (_) => target)).then((_) {
              if (mounted) setState(() => _currentNavIndex = 0);
            });
          } else if (index == 3) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())).then((_) {
              if (mounted) setState(() => _currentNavIndex = 0);
              _loadAllDashboardData();
            });
          }
        },
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.primaryDark,
        unselectedItemColor: AppColors.textMuted,
        selectedLabelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
        unselectedLabelStyle: const TextStyle(fontSize: 11),
        items: isGapoktan
            ? const [
                BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: 'Beranda'),
                BottomNavigationBarItem(icon: Icon(Icons.account_balance_outlined), activeIcon: Icon(Icons.account_balance), label: 'Gapoktan'),
                BottomNavigationBarItem(icon: Icon(Icons.groups_outlined), activeIcon: Icon(Icons.groups), label: 'Petani'),
                BottomNavigationBarItem(icon: Icon(Icons.settings_outlined), activeIcon: Icon(Icons.settings), label: 'Pengaturan'),
              ]
            : const [
                BottomNavigationBarItem(icon: Icon(Icons.home_outlined), activeIcon: Icon(Icons.home), label: 'Beranda'),
                BottomNavigationBarItem(icon: Icon(Icons.map_outlined), activeIcon: Icon(Icons.map), label: 'Peta GIS'),
                BottomNavigationBarItem(icon: Icon(Icons.badge_outlined), activeIcon: Icon(Icons.badge), label: 'Kartu Tani'),
                BottomNavigationBarItem(icon: Icon(Icons.settings_outlined), activeIcon: Icon(Icons.settings), label: 'Pengaturan'),
              ],
      ),
    );
  }
}
