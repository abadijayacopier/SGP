import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'auth_session_service.dart';

/// Layanan Autentikasi Biometrik Sidik Jari / Wajah Native Android (local_auth)
class BiometricAuthService {
  static final BiometricAuthService instance = BiometricAuthService._();
  BiometricAuthService._();

  final LocalAuthentication _localAuth = LocalAuthentication();

  static const String _keyBiometricEnabled = 'biometric_login_enabled';
  static const String _keyBiometricUser = 'biometric_saved_user';

  /// Cek apakah perangkat memiliki sensor sidik jari / biometrik aktif
  Future<bool> isBiometricAvailable() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      if (!canCheck && !isSupported) return false;

      final available = await _localAuth.getAvailableBiometrics();
      return available.isNotEmpty || isSupported;
    } on PlatformException catch (e) {
      debugPrint('Biometric check error: $e');
      return false;
    } catch (e) {
      debugPrint('Biometric check unknown error: $e');
      return false;
    }
  }

  Future<bool> isBiometricEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_keyBiometricEnabled) ?? false;
    final hasUser = prefs.getString(_keyBiometricUser) != null;
    return enabled && hasUser;
  }

  Future<AuthUser?> getSavedBiometricUser() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyBiometricUser);
    if (raw == null || raw.isEmpty) return null;
    try {
      return AuthUser.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Aktifkan login sidik jari untuk akun yang sedang login (meminta scan 1x untuk konfirmasi)
  Future<Map<String, dynamic>> enableBiometricForUser(AuthUser user) async {
    final available = await isBiometricAvailable();
    if (!available) {
      return {
        'success': false,
        'message': 'Perangkat ini tidak mendukung atau belum mendaftarkan sidik jari di pengaturan HP.',
      };
    }

    final authenticated = await _promptBiometric(
      reason: 'Verifikasi sidik jari Anda untuk mengaktifkan Login Cepat SGP Lembeyan',
    );

    if (!authenticated) {
      return {'success': false, 'message': 'Verifikasi sidik jari dibatalkan atau gagal.'};
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBiometricEnabled, true);
    await prefs.setString(_keyBiometricUser, jsonEncode(user.toJson()));

    return {'success': true, 'message': 'Login Sidik Jari berhasil diaktifkan untuk ${user.name}.'};
  }

  Future<void> disableBiometric() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyBiometricEnabled, false);
    await prefs.remove(_keyBiometricUser);
  }

  /// Proses Login Cepat menggunakan Sidik Jari di Halaman Login
  Future<Map<String, dynamic>> loginWithBiometrics() async {
    final available = await isBiometricAvailable();
    if (!available) {
      return {
        'success': false,
        'message': 'Sensor sidik jari tidak tersedia atau belum diatur pada perangkat Android ini.',
      };
    }

    final enabled = await isBiometricEnabled();
    final savedUser = await getSavedBiometricUser();

    if (!enabled || savedUser == null) {
      return {
        'success': false,
        'message': 'Login sidik jari belum diaktifkan. Silakan masuk dengan Username/NIK terlebih dahulu, lalu aktifkan Sidik Jari di menu Profil.',
      };
    }

    final authenticated = await _promptBiometric(
      reason: 'Tempelkan sidik jari untuk masuk sebagai ${savedUser.name}',
    );

    if (!authenticated) {
      return {'success': false, 'message': 'Verifikasi sidik jari gagal atau dibatalkan.'};
    }

    await AuthSessionService.instance.restoreBiometricSession(savedUser);
    return {'success': true, 'user': savedUser};
  }

  Future<bool> _promptBiometric({required String reason}) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: false,
          useErrorDialogs: true,
        ),
      );
    } on PlatformException catch (e) {
      debugPrint('Biometric auth PlatformException: ${e.code} - ${e.message}');
      return false;
    } catch (e) {
      debugPrint('Biometric auth error: $e');
      return false;
    }
  }
}
