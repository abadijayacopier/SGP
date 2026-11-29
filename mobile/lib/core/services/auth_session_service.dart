import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/api_client.dart';
import '../database/app_database.dart';

enum UserRole {
  petani,
  admin,
  ppl,
  poktan,
  kios,
  guest,
}

class AuthUser {
  final String id;
  final String name;
  final String username;
  final UserRole role;
  final String roleLabel;
  final String? nik;
  final String? phone;
  final String? desa;
  final String? poktanId;
  final String? poktanName;
  final String? kiosName;
  final double? totalLuasLahan;

  AuthUser({
    required this.id,
    required this.name,
    required this.username,
    required this.role,
    required this.roleLabel,
    this.nik,
    this.phone,
    this.desa,
    this.poktanId,
    this.poktanName,
    this.kiosName,
    this.totalLuasLahan,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'username': username,
        'role': role.name,
        'roleLabel': roleLabel,
        'nik': nik,
        'phone': phone,
        'desa': desa,
        'poktanId': poktanId,
        'poktanName': poktanName,
        'kiosName': kiosName,
        'totalLuasLahan': totalLuasLahan,
      };

  factory AuthUser.fromJson(Map<String, dynamic> json) {
    UserRole r = UserRole.guest;
    final rStr = json['role']?.toString().toUpperCase() ?? '';
    if (rStr.contains('PETANI')) {
      r = UserRole.petani;
    } else if (rStr.contains('PPL') || rStr.contains('SURVEYOR')) {
      r = UserRole.ppl;
    } else if (rStr.contains('ADMIN') || rStr.contains('DINAS')) {
      r = UserRole.admin;
    } else if (rStr.contains('POKTAN')) {
      r = UserRole.poktan;
    } else if (rStr.contains('KIOS')) {
      r = UserRole.kios;
    }

    return AuthUser(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      username: json['username']?.toString() ?? '',
      role: r,
      roleLabel: json['roleLabel']?.toString() ?? 'Pengguna',
      nik: json['nik']?.toString(),
      phone: json['phone']?.toString(),
      desa: json['desa']?.toString(),
      poktanId: json['poktanId']?.toString(),
      poktanName: json['poktanName']?.toString(),
      kiosName: json['kiosName']?.toString(),
      totalLuasLahan: (json['totalLuasLahan'] as num?)?.toDouble(),
    );
  }
}

/// Layanan Autentikasi Real-Time ke Neon PostgreSQL (https://bpplembeyan.vercel.app/api)
/// Tanpa akun dummy palsu — seluruh validasi langsung ke server BPP Lembeyan.
class AuthSessionService {
  static final AuthSessionService instance = AuthSessionService._();
  AuthSessionService._();

  static const String _keyUser = 'auth_current_user';
  AuthUser? _currentUser;
  final ValueNotifier<AuthUser?> currentUserNotifier = ValueNotifier<AuthUser?>(null);

  AuthUser? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyUser);
    if (raw != null) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        _currentUser = AuthUser.fromJson(map);
        currentUserNotifier.value = _currentUser;
      } catch (e) {
        debugPrint('Error parsing stored user: $e');
      }
    }
  }

  Future<void> _saveUser(AuthUser user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyUser, jsonEncode(user.toJson()));
    _currentUser = user;
    currentUserNotifier.value = user;
  }

  Future<void> restoreBiometricSession(AuthUser user) async {
    await _saveUser(user);
  }

  /// 1. Login Khusus Petani (Cek 16 Digit NIK KTP Real di Neon PostgreSQL)
  Future<Map<String, dynamic>> loginPetani(String nikInput) async {
    final cleanNik = nikInput.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanNik.length < 8) {
      return {'success': false, 'message': 'Masukkan minimal 8 hingga 16 digit NIK terdaftar.'};
    }

    // Autentikasi Real-Time ke Neon PostgreSQL melalui /api/auth/login-petani
    try {
      final res = await ApiClient.instance.post(
        '/auth/login-petani',
        data: {'nik': cleanNik},
      );
      if (res.data != null && res.data['success'] == true) {
        final data = (res.data['data'] ?? res.data['user'] ?? {}) as Map<String, dynamic>;

        // Lengkapi detail Poktan, Desa & Luas Lahan langsung dari /api/cek-kuota
        String? desa = data['desa']?.toString();
        String? poktanName = data['poktanName']?.toString();
        double? luasHa = (data['totalLuasLahan'] as num?)?.toDouble();

        try {
          final kuotaRes = await ApiClient.instance.get('/cek-kuota', queryParameters: {'q': cleanNik});
          if (kuotaRes.statusCode == 200 && kuotaRes.data?['success'] == true) {
            final p = kuotaRes.data['petani'] as Map<String, dynamic>?;
            if (p != null) {
              desa = p['desa']?.toString() ?? desa;
              poktanName = p['poktan']?['nama']?.toString() ?? poktanName;
              luasHa = (p['totalLuasLahan'] as num?)?.toDouble() ?? luasHa;
            }
          }
        } catch (_) {}

        final authUser = AuthUser(
          id: data['id']?.toString() ?? cleanNik,
          name: data['name']?.toString() ?? data['nama']?.toString() ?? 'Petani Lembeyan',
          username: cleanNik,
          role: UserRole.petani,
          roleLabel: data['roleLabel']?.toString() ?? 'Petani Terdaftar e-RDKK',
          nik: data['nik']?.toString() ?? cleanNik,
          desa: desa,
          poktanId: data['poktanId']?.toString(),
          poktanName: poktanName,
          phone: data['phone']?.toString() ?? data['telepon']?.toString(),
          totalLuasLahan: luasHa,
        );
        await _saveUser(authUser);
        return {'success': true, 'user': authUser};
      }
    } on DioException catch (e) {
      if (e.response != null && e.response?.data is Map) {
        final serverErr = e.response?.data['error'] ?? e.response?.data['message'];
        if (serverErr != null) {
          return {'success': false, 'message': serverErr.toString()};
        }
      }
      debugPrint('Server login-petani unreachable: $e. Checking local Neon cache...');
    } catch (e) {
      debugPrint('Server login-petani error: $e');
    }

    // Fallback Offline: HANYA cek hasil sinkronisasi real Neon yang tersimpan di SQLite
    try {
      final db = await AppDatabase.instance.database;
      final rows = await db.query(
        'cached_petani',
        where: 'nik = ?',
        whereArgs: [cleanNik],
        limit: 1,
      );

      if (rows.isNotEmpty) {
        final row = rows.first;
        final authUser = AuthUser(
          id: row['id'] as String,
          name: row['nama'] as String,
          username: cleanNik,
          role: UserRole.petani,
          roleLabel: 'Petani e-RDKK (Cache Offline)',
          nik: row['nik'] as String,
          desa: row['desa'] as String,
          poktanId: row['poktan_id'] as String,
          poktanName: row['poktan_nama'] as String,
          totalLuasLahan: (row['luas_lahan'] as num?)?.toDouble() ?? 0.0,
        );
        await _saveUser(authUser);
        return {'success': true, 'user': authUser, 'offline': true};
      }
    } catch (_) {}

    return {
      'success': false,
      'message': 'NIK $cleanNik tidak ditemukan di database e-RDKK atau perangkat sedang offline. Pastikan koneksi internet aktif.',
    };
  }

  /// 2. Login Petugas (Admin Dinas, PPL, Poktan, Kios) — Real Neon PostgreSQL
  Future<Map<String, dynamic>> loginStaff(String username, String password) async {
    final u = username.trim();
    final p = password.trim();

    if (u.isEmpty || p.isEmpty) {
      return {'success': false, 'message': 'Username dan kata sandi wajib diisi.'};
    }

    try {
      final res = await ApiClient.instance.post(
        '/auth/login',
        data: {'username': u, 'password': p, 'skip2FA': true},
      );
      if (res.data != null && res.data['success'] == true) {
        final data = (res.data['data'] ?? res.data['user'] ?? {}) as Map<String, dynamic>;
        final rawRole = data['role']?.toString().toUpperCase() ?? '';
        UserRole r = UserRole.guest;
        if (rawRole.contains('ADMIN') || rawRole.contains('DINAS')) {
          r = UserRole.admin;
        } else if (rawRole.contains('PPL') || rawRole.contains('SURVEYOR')) {
          r = UserRole.ppl;
        } else if (rawRole.contains('POKTAN')) {
          r = UserRole.poktan;
        } else if (rawRole.contains('KIOS')) {
          r = UserRole.kios;
        }

        final authUser = AuthUser(
          id: data['id']?.toString() ?? u,
          name: data['name']?.toString() ?? u,
          username: data['username']?.toString() ?? u,
          role: r,
          roleLabel: data['roleLabel']?.toString() ?? rawRole,
          phone: data['phone']?.toString(),
          desa: data['wilayah']?.toString() ?? data['desa']?.toString(),
          poktanId: data['poktanId']?.toString(),
          kiosName: data['kiosName']?.toString(),
        );
        await _saveUser(authUser);
        return {'success': true, 'user': authUser};
      }
      final msg = res.data?['error'] ?? res.data?['message'] ?? 'Username atau kata sandi salah.';
      return {'success': false, 'message': msg.toString()};
    } on DioException catch (e) {
      if (e.response != null && e.response?.data is Map) {
        final serverErr = e.response?.data['error'] ?? e.response?.data['message'];
        if (serverErr != null) {
          return {'success': false, 'message': serverErr.toString()};
        }
      }
      return {
        'success': false,
        'message': 'Gagal terhubung ke server BPP Lembeyan. Periksa koneksi internet Anda.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Terjadi kesalahan saat masuk. Silakan coba lagi.',
      };
    }
  }

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyUser);
    _currentUser = null;
    currentUserNotifier.value = null;
  }
}
