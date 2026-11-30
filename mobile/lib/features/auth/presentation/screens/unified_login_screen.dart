import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/biometric_auth_service.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/services/app_update_service.dart';
import '../../../dashboard/presentation/screens/gojek_style_home_screen.dart';
import '../../../about/presentation/screens/about_app_screen.dart';

/// Halaman Login Bersih & Minimalis — Standar Visual Portal Pertanian BPP Lembeyan
/// Mendukung: Login Username & Kata Sandi (Neon), Login Sidik Jari (Biometrik), dan Cek Kartu Tani (NIK Petani)
class UnifiedLoginScreen extends StatefulWidget {
  const UnifiedLoginScreen({super.key});

  @override
  State<UnifiedLoginScreen> createState() => _UnifiedLoginScreenState();
}

class _UnifiedLoginScreenState extends State<UnifiedLoginScreen> {
  bool _isPetaniMode = false;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;
  String? _biometricUserName;

  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _nikController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _checkBiometricStatus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppUpdateService.instance.checkForUpdate(context);
      }
    });
  }

  Future<void> _checkBiometricStatus() async {
    final available = await BiometricAuthService.instance.isBiometricAvailable();
    final enabled = await BiometricAuthService.instance.isBiometricEnabled();
    final savedUser = enabled ? await BiometricAuthService.instance.getSavedBiometricUser() : null;

    if (mounted) {
      setState(() {
        _biometricAvailable = available;
        _biometricEnabled = enabled;
        _biometricUserName = savedUser?.name;
      });
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _nikController.dispose();
    super.dispose();
  }

  Future<void> _afterLoginSuccess(AuthUser user) async {
    // Sinkronisasi data real Neon PostgreSQL di latar belakang
    SyncService.instance.syncAll();

    // Tawarkan aktivasi sidik jari jika perangkat mendukung dan belum aktif untuk akun ini
    final savedBioUser = await BiometricAuthService.instance.getSavedBiometricUser();
    final shouldOfferBiometric =
        _biometricAvailable && (!_biometricEnabled || savedBioUser?.id != user.id);

    if (shouldOfferBiometric && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.fingerprint, color: Color(0xFF0F766E), size: 28),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Aktifkan Sidik Jari?',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
            ],
          ),
          content: Text(
            'Gunakan sensor sidik jari HP Anda agar masuk berikutnya sebagai ${user.name} lebih cepat dan aman tanpa mengetik ulang.',
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted, height: 1.4),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Nanti Saja', style: TextStyle(color: AppColors.textMuted)),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F766E),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () async {
                final res = await BiometricAuthService.instance.enableBiometricForUser(user);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(res['message'] ?? 'Status sidik jari diperbarui'),
                      backgroundColor: res['success'] == true ? AppColors.primary : AppColors.danger,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.fingerprint, size: 18),
              label: const Text('Aktifkan'),
            ),
          ],
        ),
      );
    }

    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const GojekStyleHomeScreen()),
    );
  }

  Future<void> _handleLoginStaff() async {
    final u = _usernameController.text.trim();
    final p = _passwordController.text.trim();

    if (u.isEmpty || p.isEmpty) {
      _showSnack('Username dan Kata Sandi wajib diisi.', isError: true);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);
    final res = await AuthSessionService.instance.loginStaff(u, p);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (res['success'] == true) {
      final user = res['user'] as AuthUser;
      _showSnack('Selamat datang, ${user.name}');
      await _afterLoginSuccess(user);
    } else {
      _showErrorDialog(res['message'] ?? 'Username atau kata sandi salah.');
    }
  }

  Future<void> _handleLoginPetani() async {
    final cleanNik = _nikController.text.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanNik.length < 8) {
      _showSnack('Masukkan 16 digit NIK KTP terdaftar e-RDKK.', isError: true);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isLoading = true);
    final res = await AuthSessionService.instance.loginPetani(cleanNik);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (res['success'] == true) {
      final user = res['user'] as AuthUser;
      _showSnack('Selamat datang, Bapak/Ibu ${user.name}');
      await _afterLoginSuccess(user);
    } else {
      _showErrorDialog(res['message'] ?? 'NIK tidak ditemukan pada database e-RDKK Lembeyan.');
    }
  }

  Future<void> _handleBiometricLogin() async {
    setState(() => _isLoading = true);
    final res = await BiometricAuthService.instance.loginWithBiometrics();
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (res['success'] == true) {
      final user = res['user'] as AuthUser;
      SyncService.instance.syncAll();
      _showSnack('Verifikasi sidik jari berhasil • ${user.name}');
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const GojekStyleHomeScreen()),
      );
    } else {
      _showErrorDialog(res['message'] ?? 'Verifikasi sidik jari gagal.');
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? AppColors.danger : const Color(0xFF0F766E),
      ),
    );
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.info_outline, color: AppColors.danger),
            SizedBox(width: 8),
            Text('Informasi Masuk', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: Text(message, style: const TextStyle(fontSize: 13, height: 1.4)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup', style: TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight - 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1. TOP INSTITUTIONAL HEADER (Kiri atas resmi ala referensi + tombol Tentang Aplikasi)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.asset(
                                'assets/icons/app_icon.png',
                                width: 32,
                                height: 32,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.eco,
                                  color: Color(0xFF15803D),
                                  size: 28,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'BPP KEC. LEMBEYAN',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A),
                                    letterSpacing: 0.4,
                                  ),
                                ),
                                Text(
                                  'KABUPATEN MAGETAN',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF64748B),
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        IconButton(
                          icon: const Icon(Icons.info_outline, color: Color(0xFF64748B), size: 22),
                          tooltip: 'Tentang Aplikasi',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const AboutAppScreen()),
                            );
                          },
                        ),
                      ],
                    ),

                    // 2. CENTER HERO BRANDING & CLEAN MINIMAL FORM
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Center Leaf / App Emblem
                          Center(
                            child: Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0FDF4),
                                borderRadius: BorderRadius.circular(24),
                                border: Border.all(color: const Color(0xFFBBF7D0), width: 1.2),
                              ),
                              padding: const EdgeInsets.all(14),
                              child: Image.asset(
                                'assets/icons/app_icon.png',
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => const Icon(
                                  Icons.eco_rounded,
                                  size: 52,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 22),

                          // App Title (Gaya Tipografi Tegas seperti Referensi)
                          const Text(
                            'SGP LEMBEYAN',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF14532D),
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'PORTAL PERTANIAN & e-RDKK',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF334155),
                              letterSpacing: 1.6,
                            ),
                          ),

                          const SizedBox(height: 36),

                          // Dynamic Form Area (Petugas vs Petani NIK)
                          if (!_isPetaniMode) ...[
                            _buildCleanTextField(
                              controller: _usernameController,
                              hintText: 'Username',
                              keyboardType: TextInputType.text,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            _buildCleanTextField(
                              controller: _passwordController,
                              hintText: 'Kata Sandi',
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _isLoading ? null : _handleLoginStaff(),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                  color: const Color(0xFF64748B),
                                  size: 20,
                                ),
                                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              ),
                            ),
                            const SizedBox(height: 22),

                            // Primary CTA Row: MASUK + Tombol Sidik Jari
                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 52,
                                    child: ElevatedButton(
                                      onPressed: _isLoading ? null : _handleLoginStaff,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF0F766E),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                      ),
                                      child: _isLoading
                                          ? const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                                            )
                                          : const Text(
                                              'MASUK',
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 1.0,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                // Tombol Biometrik Sidik Jari (48dp+ touch target)
                                Tooltip(
                                  message: _biometricEnabled && _biometricUserName != null
                                      ? 'Masuk dengan Sidik Jari ($_biometricUserName)'
                                      : 'Login Sidik Jari',
                                  child: InkWell(
                                    onTap: _isLoading ? null : _handleBiometricLogin,
                                    borderRadius: BorderRadius.circular(12),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: 52,
                                          height: 52,
                                          decoration: BoxDecoration(
                                            color: _biometricEnabled
                                                ? const Color(0xFFF0FDF4)
                                                : const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(12),
                                            border: Border.all(
                                              color: _biometricEnabled
                                                  ? const Color(0xFF0F766E)
                                                  : const Color(0xFFCBD5E1),
                                              width: 1.3,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.fingerprint,
                                            size: 28,
                                            color: _biometricEnabled
                                                ? const Color(0xFF0F766E)
                                                : const Color(0xFF475569),
                                          ),
                                        ),
                                        if (_biometricEnabled)
                                          Positioned(
                                            right: 4,
                                            top: 4,
                                            child: Container(
                                              width: 9,
                                              height: 9,
                                              decoration: const BoxDecoration(
                                                color: Color(0xFF16A34A),
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 14),

                            // Secondary Outlined Button (Cek Kartu Tani / Login Petani NIK)
                            SizedBox(
                              height: 50,
                              child: OutlinedButton(
                                onPressed: _isLoading
                                    ? null
                                    : () => setState(() => _isPetaniMode = true),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF0F766E),
                                  side: const BorderSide(color: Color(0xFF94A3B8), width: 1.2),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'CEK KARTU TANI (NIK PETANI)',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                            ),
                          ] else ...[
                            // Mode Login Petani (16 Digit NIK KTP)
                            _buildCleanTextField(
                              controller: _nikController,
                              hintText: 'Masukkan 16 Digit NIK KTP',
                              keyboardType: TextInputType.number,
                              maxLength: 16,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _isLoading ? null : _handleLoginPetani(),
                              suffixIcon: _nikController.text.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.clear, size: 18, color: Color(0xFF64748B)),
                                      onPressed: () {
                                        _nikController.clear();
                                        setState(() {});
                                      },
                                    )
                                  : null,
                            ),
                            const SizedBox(height: 18),

                            Row(
                              children: [
                                Expanded(
                                  child: SizedBox(
                                    height: 52,
                                    child: ElevatedButton(
                                      onPressed: _isLoading ? null : _handleLoginPetani,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(0xFF0F766E),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                      ),
                                      child: _isLoading
                                          ? const SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.2),
                                            )
                                          : const Text(
                                              'CEK KTP & MASUK',
                                              style: TextStyle(
                                                fontSize: 14.5,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.8,
                                              ),
                                            ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                InkWell(
                                  onTap: _isLoading ? null : _handleBiometricLogin,
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    width: 52,
                                    height: 52,
                                    decoration: BoxDecoration(
                                      color: _biometricEnabled
                                          ? const Color(0xFFF0FDF4)
                                          : const Color(0xFFF8FAFC),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: _biometricEnabled
                                            ? const Color(0xFF0F766E)
                                            : const Color(0xFFCBD5E1),
                                        width: 1.3,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.fingerprint,
                                      size: 28,
                                      color: _biometricEnabled
                                          ? const Color(0xFF0F766E)
                                          : const Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 14),

                            SizedBox(
                              height: 50,
                              child: OutlinedButton(
                                onPressed: _isLoading
                                    ? null
                                    : () => setState(() => _isPetaniMode = false),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF334155),
                                  side: const BorderSide(color: Color(0xFF94A3B8), width: 1.2),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text(
                                  'LOGIN PETUGAS / PENGURUS',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                            ),
                          ],

                          if (_biometricEnabled && _biometricUserName != null) ...[
                            const SizedBox(height: 16),
                            Text(
                              'Sidik jari aktif untuk $_biometricUserName',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF0F766E),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Spacer bawah halus tanpa footer pengembang
                    const SizedBox(height: 12),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildCleanTextField({
    required TextEditingController controller,
    required String hintText,
    bool obscureText = false,
    TextInputType keyboardType = TextInputType.text,
    TextInputAction? textInputAction,
    int? maxLength,
    List<TextInputFormatter>? inputFormatters,
    Widget? suffixIcon,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      maxLength: maxLength,
      inputFormatters: inputFormatters,
      onSubmitted: onSubmitted,
      onChanged: (_) => setState(() {}),
      style: const TextStyle(
        fontSize: 15,
        color: Color(0xFF0F172A),
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14.5),
        counterText: '',
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        suffixIcon: suffixIcon,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF0F766E), width: 1.8),
        ),
      ),
    );
  }
}
