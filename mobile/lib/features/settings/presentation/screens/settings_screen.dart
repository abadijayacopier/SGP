import 'package:flutter/material.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/biometric_auth_service.dart';
import '../../../../core/services/app_preferences_service.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../../core/services/bluetooth_printer_service.dart';
import '../../../../core/services/notification_service.dart';
import '../../../../core/services/server_config_service.dart';
import '../../../../core/services/sync_service.dart';
import '../../../sync/presentation/screens/sync_screen.dart';
import '../../../about/presentation/screens/about_app_screen.dart';
import '../../../auth/presentation/screens/unified_login_screen.dart';
import 'printer_settings_screen.dart';
import 'user_management_screen.dart';

/// Halaman Pengaturan Terpusat SGP Lembeyan Mobile
/// Mengatur: Biometrik Sidik Jari, Printer Thermal Bluetooth, Manajemen User, Preferensi Peta GIS, Pembaruan Aplikasi OTA, Sinkronisasi Neon, Tentang Aplikasi, dan Keluar Akun
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _bioAvailable = false;
  bool _bioEnabled = false;
  String _defaultMapLayer = 'google_hybrid';
  bool _showOwnerLabels = true;
  bool _notificationsEnabled = true;
  int _cachedPetaniCount = 0;
  int _pendingSurveyCount = 0;
  String _installedVersionText = 'v1.3.0 (Build 4)';
  String _printerSummary = 'Belum diatur — Ketuk untuk menghubungkan';
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final bioAvail = await BiometricAuthService.instance.isBiometricAvailable();
    final bioEn = await BiometricAuthService.instance.isBiometricEnabled();
    final petaniCount = await SyncService.instance.getCachedPetaniCount();
    final pendingCount = await SyncService.instance.getPendingSurveyCount();
    final ver = await AppUpdateService.instance.getInstalledVersion();
    await BluetoothPrinterService.instance.ensureLoaded();

    if (mounted) {
      setState(() {
        _bioAvailable = bioAvail;
        _bioEnabled = bioEn;
        _defaultMapLayer = AppPreferencesService.instance.defaultMapLayer;
        _showOwnerLabels = AppPreferencesService.instance.showOwnerLabels;
        _notificationsEnabled = AppPreferencesService.instance.notificationsEnabled;
        _cachedPetaniCount = petaniCount;
        _pendingSurveyCount = pendingCount;
        _installedVersionText = 'v${ver.versionName} (Build ${ver.buildNumber})';
        _printerSummary = BluetoothPrinterService.instance.savedSummary;
      });
    }
  }

  String _layerLabel(String code) {
    switch (code) {
      case 'google_roadmap':
        return 'Google Maps (Jalan, Toko & Tempat)';
      case 'esri_satellite':
        return 'Satelit Esri World Imagery';
      case 'osm':
        return 'Peta Jalan OpenStreetMap';
      default:
        return 'Google Satelit Hybrid (Rekomendasi)';
    }
  }

  void _showMapLayerPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Layer Peta GIS Default', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 12),
            _buildLayerOption(ctx, 'google_hybrid', 'Google Satelit Hybrid (Rekomendasi)', 'Citra satelit tajam + nama toko, jalan & desa'),
            _buildLayerOption(ctx, 'google_roadmap', 'Google Maps (Jalan, Toko & Tempat)', 'Peta jalan & ikon tempat ala Google Maps'),
            _buildLayerOption(ctx, 'esri_satellite', 'Satelit Esri World Imagery', 'Citra satelit murni tanpa teks nama jalan'),
            _buildLayerOption(ctx, 'osm', 'Peta Jalan OpenStreetMap', 'Peta vektor ringan & hemat kuota data'),
          ],
        ),
      ),
    );
  }

  Widget _buildLayerOption(BuildContext ctx, String value, String title, String subtitle) {
    final selected = _defaultMapLayer == value;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        color: selected ? AppColors.primary : AppColors.textMuted,
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
      onTap: () async {
        await AppPreferencesService.instance.setDefaultMapLayer(value);
        if (ctx.mounted) Navigator.pop(ctx);
        if (mounted) setState(() => _defaultMapLayer = value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = AuthSessionService.instance.currentUser;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Pengaturan', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Kartu Profil Akun
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 26,
                  backgroundColor: AppColors.primarySurface,
                  child: Icon(Icons.person, color: AppColors.primaryDark, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name ?? 'Belum Masuk',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5, color: AppColors.textMain),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.roleLabel ?? 'Silakan login untuk akses penuh',
                        style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                      ),
                      if (user != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          user.nik != null ? 'NIK: ${user.nik}' : 'Username: ${user.username}',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),
          _buildSectionTitle('KEAMANAN & AKSES'),
          _buildCardWrapper([
            SwitchListTile(
              activeThumbColor: AppColors.primary,
              secondary: _buildIconBox(Icons.fingerprint, AppColors.primary),
              title: const Text('Login Sidik Jari (Biometrik)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: Text(
                _bioAvailable
                    ? (_bioEnabled ? 'Aktif untuk masuk cepat dengan sidik jari' : 'Ketuk untuk mengaktifkan verifikasi sidik jari')
                    : 'Sensor sidik jari tidak tersedia di perangkat ini',
                style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
              value: _bioEnabled,
              onChanged: (!_bioAvailable || user == null)
                  ? null
                  : (val) async {
                      if (val) {
                        final res = await BiometricAuthService.instance.enableBiometricForUser(user);
                        if (res['success'] == true && mounted) {
                          setState(() => _bioEnabled = true);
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
                        if (mounted) {
                          setState(() => _bioEnabled = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Login Sidik Jari dinonaktifkan.')),
                          );
                        }
                      }
                    },
            ),
          ]),

          const SizedBox(height: 18),
          _buildSectionTitle('PERANGKAT & ADMINISTRASI'),
          _buildCardWrapper([
            ListTile(
              leading: _buildIconBox(Icons.print_rounded, const Color(0xFF0F766E)),
              title: const Text('Printer Bluetooth Thermal', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: Text(_printerSummary, style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const PrinterSettingsScreen()))
                    .then((_) => _loadSettings());
              },
            ),
            if (user != null && user.role != UserRole.petani) ...[
              const Divider(height: 1, indent: 64),
              ListTile(
                leading: _buildIconBox(Icons.manage_accounts_rounded, AppColors.primaryDark),
                title: const Text('Manajemen User & Hak Akses', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text(
                  user.hasPermission(AppPermissions.manajemenUser)
                      ? 'Kelola akun petugas & atur pilihan hak akses per petugas'
                      : 'Lihat daftar akun petugas terdaftar (Ubah khusus pemilik hak akses)',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                ),
                trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
                onTap: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const UserManagementScreen()))
                      .then((_) => _loadSettings());
                },
              ),
            ],
          ]),

          const SizedBox(height: 18),
          _buildSectionTitle('NOTIFIKASI & PERINGATAN DINI'),
          _buildCardWrapper([
            SwitchListTile(
              activeThumbColor: AppColors.primary,
              secondary: _buildIconBox(Icons.notifications_active_outlined, AppColors.danger),
              title: const Text('Notifikasi Peringatan Dini HP', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text(
                'Tampilkan banner status bar untuk wabah OPT Darurat, Jadwal Tanam H-1 & Verifikasi BPP',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
              value: _notificationsEnabled,
              onChanged: (val) async {
                if (val) {
                  await NotificationService.instance.requestPermission();
                }
                await AppPreferencesService.instance.setNotificationsEnabled(val);
                if (val) {
                  NotificationService.instance.startPolling();
                } else {
                  NotificationService.instance.stopPolling();
                }
                if (mounted) setState(() => _notificationsEnabled = val);
              },
            ),
            const Divider(height: 1, indent: 64),
            ListTile(
              leading: _buildIconBox(Icons.notification_important_outlined, AppColors.accentAmber),
              title: const Text('Uji Notifikasi Status Bar HP', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text(
                'Kirim notifikasi tes untuk memastikan suara & banner peringatan aktif di HP ini',
                style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
              ),
              trailing: const Icon(Icons.send_rounded, color: AppColors.primary, size: 20),
              onTap: () async {
                final ok = await NotificationService.instance.sendTestNotification();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        ok
                            ? 'Notifikasi tes terkirim! Periksa bar notifikasi di bagian atas layar HP.'
                            : 'Izin notifikasi belum aktif. Aktifkan izin notifikasi di pengaturan Android.',
                      ),
                      backgroundColor: ok ? AppColors.primary : AppColors.danger,
                    ),
                  );
                }
              },
            ),
          ]),

          const SizedBox(height: 18),
          _buildSectionTitle('PREFERENSI PETA GIS'),
          _buildCardWrapper([
            ListTile(
              leading: _buildIconBox(Icons.satellite_alt, AppColors.accentBlue),
              title: const Text('Layer Peta Default', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: Text(_layerLabel(_defaultMapLayer), style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: _showMapLayerPicker,
            ),
            const Divider(height: 1, indent: 64),
            SwitchListTile(
              activeThumbColor: AppColors.primary,
              secondary: _buildIconBox(Icons.label_outline, AppColors.primaryDark),
              title: const Text('Tampilkan Label Nama Pemilik', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text('Menampilkan nama petani & luas sawah di atas poligon peta', style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              value: _showOwnerLabels,
              onChanged: (val) async {
                await AppPreferencesService.instance.setShowOwnerLabels(val);
                if (mounted) setState(() => _showOwnerLabels = val);
              },
            ),
          ]),

          const SizedBox(height: 18),
          _buildSectionTitle('PEMBARUAN & DATABASE NEON'),
          _buildCardWrapper([
            ListTile(
              leading: _buildIconBox(Icons.system_update_rounded, AppColors.primaryDark),
              title: const Text('Cek Pembaruan Aplikasi', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: Text('Versi terpasang: $_installedVersionText • Update otomatis dalam aplikasi', style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              trailing: _checkingUpdate
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                  : const Icon(Icons.download_for_offline_outlined, color: AppColors.primary),
              onTap: _checkingUpdate
                  ? null
                  : () async {
                      setState(() => _checkingUpdate = true);
                      await AppUpdateService.instance.checkForUpdate(context, manual: true);
                      if (mounted) setState(() => _checkingUpdate = false);
                    },
            ),
            const Divider(height: 1, indent: 64),
            ListTile(
              leading: _buildIconBox(Icons.cloud_sync_outlined, const Color(0xFF0F766E)),
              title: const Text('Sinkronisasi & Konfigurasi Server', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: Text(
                '${ServerConfigService.instance.baseUrl}\nCache lokal: $_cachedPetaniCount petani • Antrean ukur: $_pendingSurveyCount',
                style: const TextStyle(fontSize: 11, color: AppColors.textMuted, height: 1.35),
              ),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncScreen()))
                    .then((_) => _loadSettings());
              },
            ),
          ]),

          const SizedBox(height: 18),
          _buildSectionTitle('INFORMASI & AKUN'),
          _buildCardWrapper([
            ListTile(
              leading: _buildIconBox(Icons.info_outline, AppColors.accentAmber),
              title: const Text('Tentang Aplikasi & Pengembang', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text('Versi Aplikasi, BPP Lembeyan & Kontak Supriyanto', style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              trailing: const Icon(Icons.chevron_right, color: AppColors.textMuted),
              onTap: () {
                Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutAppScreen()));
              },
            ),
            const Divider(height: 1, indent: 64),
            ListTile(
              leading: _buildIconBox(Icons.logout, AppColors.danger),
              title: const Text('Keluar / Ganti Akun', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.danger)),
              subtitle: const Text('Akhiri sesi saat ini dan kembali ke halaman login', style: TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
              onTap: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: Colors.white,
                    title: const Text('Keluar dari Akun?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    content: const Text('Anda akan kembali ke layar masuk SGP Lembeyan.', style: TextStyle(fontSize: 13)),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Keluar'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await AuthSessionService.instance.logout();
                  if (context.mounted) {
                    Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(builder: (_) => const UnifiedLoginScreen()),
                      (_) => false,
                    );
                  }
                }
              },
            ),
          ]),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        title,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.8),
      ),
    );
  }

  Widget _buildCardWrapper(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(children: children),
    );
  }

  Widget _buildIconBox(IconData icon, Color color) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, color: color, size: 22),
    );
  }
}
