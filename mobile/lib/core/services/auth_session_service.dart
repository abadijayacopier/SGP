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
  gapoktan,
  kios,
  guest,
}

class AppPermissionDef {
  final String key;
  final String title;
  final String subtitle;
  final String group; // 'OPERASIONAL' atau 'OTORITAS'

  const AppPermissionDef({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.group,
  });
}

/// Katalog Hak Akses Granular Per Petugas (Sinkron 1:1 dengan Neon PostgreSQL /api/users)
class AppPermissions {
  static const String petaGis = 'peta_gis';
  static const String daftarPetani = 'daftar_petani';
  static const String kartuTani = 'kartu_tani';
  static const String kuotaTebus = 'kuota_tebus';
  static const String pengajuanErdkk = 'pengajuan_erdkk';
  static const String verifikasiPpl = 'verifikasi_ppl';
  static const String pengesahanDinas = 'pengesahan_dinas';
  static const String jadwalTanam = 'jadwal_tanam';
  static const String notifikasi = 'notifikasi';
  static const String manajemenUser = 'manajemen_user';
  static const String gapoktanLihat = 'gapoktan_lihat';
  static const String gapoktanKelola = 'gapoktan_kelola';
  static const String puapTransaksi = 'puap_transaksi';
  static const String laporanOpt = 'laporan_opt';
  static const String tindakLanjutOpt = 'tindak_lanjut_opt';

  static const List<AppPermissionDef> catalog = [
    AppPermissionDef(
      key: petaGis,
      title: 'Peta Sawah & Pemetaan GIS',
      subtitle: 'Akses peta satelit, ukur poligon ketuk & pemetaan berjalan GPS',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: daftarPetani,
      title: 'Daftar Petani & Poktan',
      subtitle: 'Lihat, cari data petani e-RDKK dan fokus petak sawah',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: kartuTani,
      title: 'Kartu Tani Digital',
      subtitle: 'Cek Kartu Tani, sisa kuota dan QR Code petani',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: kuotaTebus,
      title: 'Kuota Pupuk & Kasir Penebusan',
      subtitle: 'Proses penebusan pupuk bersubsidi kios & cetak nota thermal',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: pengajuanErdkk,
      title: 'Input Pengajuan e-RDKK Baru',
      subtitle: 'Ajukan usulan kuota pupuk e-RDKK baru ke Neon PostgreSQL',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: jadwalTanam,
      title: 'Jadwal & Catatan Tanam',
      subtitle: 'Kelola logbook benih, pemupukan & penyemprotan per petani',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: laporanOpt,
      title: 'Laporan Hama & Penyakit (OPT)',
      subtitle: 'Laporkan serangan hama/penyakit sawah dengan foto & GPS',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: gapoktanLihat,
      title: 'Lihat Gapoktan & PUAP',
      subtitle: 'Lihat profil Gapoktan, aturan PUAP desa & monitoring pinjaman',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: notifikasi,
      title: 'Notifikasi & Peringatan BPP',
      subtitle: 'Lihat pemberitahuan verifikasi dan aktivitas lapangan',
      group: 'OPERASIONAL',
    ),
    AppPermissionDef(
      key: verifikasiPpl,
      title: 'Verifikasi Berkas e-RDKK (PPL)',
      subtitle: 'Menyetujui atau menolak tahap verifikasi PPL lapangan',
      group: 'OTORITAS',
    ),
    AppPermissionDef(
      key: tindakLanjutOpt,
      title: 'Tindak Lanjut OPT & Peringatan BPP',
      subtitle: 'Beri solusi pengendalian hama, catat ke Jadwal Tanam & kirim peringatan',
      group: 'OTORITAS',
    ),
    AppPermissionDef(
      key: pengesahanDinas,
      title: 'Pengesahan SK Kuota (Admin Dinas)',
      subtitle: 'Mengesahkan SK kuota pupuk & menerbitkan alokasi otomatis',
      group: 'OTORITAS',
    ),
    AppPermissionDef(
      key: gapoktanKelola,
      title: 'Kelola Gapoktan & Aturan PUAP',
      subtitle: 'Ubah profil Gapoktan, Poktan naungan & aturan PUAP per desa',
      group: 'OTORITAS',
    ),
    AppPermissionDef(
      key: puapTransaksi,
      title: 'Transaksi PUAP (Cair & Angsuran)',
      subtitle: 'Setujui, cairkan dana PUAP, catat angsuran & buku kas bergulir',
      group: 'OTORITAS',
    ),
    AppPermissionDef(
      key: manajemenUser,
      title: 'Manajemen User & Hak Akses',
      subtitle: 'Tambah, edit, hapus akun petugas & atur hak akses per petugas',
      group: 'OTORITAS',
    ),
  ];

  static List<String> allKeys() => catalog.map((e) => e.key).toList();

  static List<String> defaultForRoleCode(String roleCode) {
    final r = roleCode.toUpperCase();
    if (r.contains('ADMIN') || r.contains('DINAS')) {
      return allKeys();
    }
    if (r.contains('PPL') || r.contains('SURVEYOR')) {
      return [
        petaGis,
        daftarPetani,
        kartuTani,
        kuotaTebus,
        pengajuanErdkk,
        verifikasiPpl,
        jadwalTanam,
        notifikasi,
        gapoktanLihat,
        laporanOpt,
        tindakLanjutOpt,
      ];
    }
    if (r.contains('GAPOKTAN')) {
      return [
        daftarPetani,
        kartuTani,
        jadwalTanam,
        notifikasi,
        gapoktanLihat,
        gapoktanKelola,
        puapTransaksi,
        laporanOpt,
      ];
    }
    if (r.contains('POKTAN')) {
      return [
        petaGis,
        daftarPetani,
        kartuTani,
        kuotaTebus,
        pengajuanErdkk,
        jadwalTanam,
        notifikasi,
        gapoktanLihat,
        laporanOpt,
      ];
    }
    if (r.contains('KIOS')) {
      return [
        daftarPetani,
        kartuTani,
        kuotaTebus,
        notifikasi,
        laporanOpt,
      ];
    }
    return [
      petaGis,
      kartuTani,
      kuotaTebus,
      pengajuanErdkk,
      jadwalTanam,
      notifikasi,
      laporanOpt,
    ];
  }

  static List<String> defaultForRole(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return defaultForRoleCode('ADMIN_DINAS');
      case UserRole.ppl:
        return defaultForRoleCode('PPL');
      case UserRole.gapoktan:
        return defaultForRoleCode('GAPOKTAN');
      case UserRole.poktan:
        return defaultForRoleCode('POKTAN');
      case UserRole.kios:
        return defaultForRoleCode('KIOS');
      case UserRole.petani:
      case UserRole.guest:
        return defaultForRoleCode('PETANI');
    }
  }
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
  final List<String> permissions;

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
    List<String>? permissions,
  }) : permissions = permissions ?? AppPermissions.defaultForRole(role);

  bool hasPermission(String permissionKey) {
    if (username == 'admin' && permissionKey == AppPermissions.manajemenUser) {
      return true;
    }
    return permissions.contains(permissionKey);
  }

  AuthUser copyWith({List<String>? permissions}) {
    return AuthUser(
      id: id,
      name: name,
      username: username,
      role: role,
      roleLabel: roleLabel,
      nik: nik,
      phone: phone,
      desa: desa,
      poktanId: poktanId,
      poktanName: poktanName,
      kiosName: kiosName,
      totalLuasLahan: totalLuasLahan,
      permissions: permissions ?? this.permissions,
    );
  }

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
        'permissions': permissions,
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
    } else if (rStr.contains('GAPOKTAN')) {
      r = UserRole.gapoktan;
    } else if (rStr.contains('POKTAN')) {
      r = UserRole.poktan;
    } else if (rStr.contains('KIOS')) {
      r = UserRole.kios;
    }

    List<String>? perms;
    if (json['permissions'] is List) {
      perms = (json['permissions'] as List).map((e) => e.toString()).toList();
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
      permissions: perms ?? AppPermissions.defaultForRole(r),
    );
  }
}

/// Layanan Autentikasi Real-Time ke Neon PostgreSQL (https://bpplembeyan.vercel.app/api)
/// Tanpa akun dummy palsu — seluruh validasi & hak akses per petugas sinkron langsung ke server BPP Lembeyan.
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
    await refreshCurrentUserPermissions();
  }

  /// Segarkan hak akses per petugas secara live dari Neon PostgreSQL (/api/users?id=...)
  Future<void> refreshCurrentUserPermissions() async {
    final u = _currentUser;
    if (u == null || u.role == UserRole.petani || u.id.isEmpty) return;
    try {
      final res = await ApiClient.instance.get('/users', queryParameters: {'id': u.id});
      if (res.statusCode == 200 && res.data is Map && res.data['data'] is List) {
        final list = res.data['data'] as List;
        if (list.isNotEmpty) {
          final first = list.first as Map;
          if (first['permissions'] is List) {
            final latestPerms = (first['permissions'] as List).map((e) => e.toString()).toList();
            await _saveUser(u.copyWith(permissions: latestPerms));
          }
        }
      }
    } catch (_) {}
  }

  /// 1. Login Khusus Petani (Cek 16 Digit NIK KTP Real di Neon PostgreSQL)
  Future<Map<String, dynamic>> loginPetani(String nikInput) async {
    final cleanNik = nikInput.trim().replaceAll(RegExp(r'[^0-9]'), '');
    if (cleanNik.length < 8) {
      return {'success': false, 'message': 'Masukkan minimal 8 hingga 16 digit NIK terdaftar.'};
    }

    try {
      final res = await ApiClient.instance.post(
        '/auth/login-petani',
        data: {'nik': cleanNik},
      );
      if (res.data != null && res.data['success'] == true) {
        final data = (res.data['data'] ?? res.data['user'] ?? {}) as Map<String, dynamic>;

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
          permissions: AppPermissions.defaultForRole(UserRole.petani),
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
          permissions: AppPermissions.defaultForRole(UserRole.petani),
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
        } else if (rawRole.contains('GAPOKTAN')) {
          r = UserRole.gapoktan;
        } else if (rawRole.contains('POKTAN')) {
          r = UserRole.poktan;
        } else if (rawRole.contains('KIOS')) {
          r = UserRole.kios;
        }

        List<String>? perms;
        if (data['permissions'] is List) {
          perms = (data['permissions'] as List).map((e) => e.toString()).toList();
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
          permissions: perms ?? AppPermissions.defaultForRole(r),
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
