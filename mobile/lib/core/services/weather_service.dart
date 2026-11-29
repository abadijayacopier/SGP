import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/api_client.dart';
import 'gps_service.dart';

class WeatherInfo {
  final String wilayah;
  final bool isGpsDevice;
  final String updatedAt;
  final String source;
  final String cuaca;
  final String icon;
  final int suhuC;
  final int feelsLikeC;
  final int kelembabanPersen;
  final int kecepatanAnginKmH;
  final String arahAngin;
  final String indeksUv;
  final int peluangHujan;

  // Rekomendasi Pemupukan Cerdas
  final String rekStatus; // LAYAK, WASPADA, TUNDA
  final String rekBadgeLabel;
  final String rekHeadline;
  final String rekDetail;
  final String rekWaktuIdeal;
  final List<String> tipsPetani;

  // Prakiraan 3 Hari
  final List<Map<String, dynamic>> prakiraan3Hari;

  WeatherInfo({
    required this.wilayah,
    required this.isGpsDevice,
    required this.updatedAt,
    required this.source,
    required this.cuaca,
    required this.icon,
    required this.suhuC,
    required this.feelsLikeC,
    required this.kelembabanPersen,
    required this.kecepatanAnginKmH,
    required this.arahAngin,
    required this.indeksUv,
    required this.peluangHujan,
    required this.rekStatus,
    required this.rekBadgeLabel,
    required this.rekHeadline,
    required this.rekDetail,
    required this.rekWaktuIdeal,
    required this.tipsPetani,
    required this.prakiraan3Hari,
  });

  factory WeatherInfo.fromJson(Map<String, dynamic> data) {
    final kondisi = (data['kondisiSaatIni'] as Map<String, dynamic>?) ?? {};
    final rek = (data['rekomendasiPemupukan'] as Map<String, dynamic>?) ?? {};
    final rawTips = (rek['tipsPetani'] as List?) ?? [];
    final rawForecast = (data['prakiraan3Hari'] as List?) ?? [];

    return WeatherInfo(
      wilayah: data['wilayah']?.toString() ?? 'Kec. Lembeyan, Kab. Magetan',
      isGpsDevice: data['isGpsDevice'] == true,
      updatedAt: data['updatedAt']?.toString() ?? '',
      source: data['source']?.toString() ?? 'Meteorological Live',
      cuaca: kondisi['cuaca']?.toString() ?? '-',
      icon: kondisi['icon']?.toString() ?? 'berawan',
      suhuC: (kondisi['suhuC'] as num?)?.round() ?? 0,
      feelsLikeC: (kondisi['feelsLikeC'] as num?)?.round() ?? 0,
      kelembabanPersen: (kondisi['kelembabanPersen'] as num?)?.round() ?? 0,
      kecepatanAnginKmH: (kondisi['kecepatanAnginKmH'] as num?)?.round() ?? 0,
      arahAngin: kondisi['arahAngin']?.toString() ?? '-',
      indeksUv: kondisi['indeksUv']?.toString() ?? '-',
      peluangHujan: (kondisi['peluangHujan'] as num?)?.round() ?? 0,
      rekStatus: rek['status']?.toString() ?? 'LAYAK',
      rekBadgeLabel: rek['badgeLabel']?.toString() ?? 'LAYAK PEMUPUKAN',
      rekHeadline: rek['headline']?.toString() ?? '',
      rekDetail: rek['detail']?.toString() ?? '',
      rekWaktuIdeal: rek['waktuIdeal']?.toString() ?? '',
      tipsPetani: rawTips.map((e) => e.toString()).toList(),
      prakiraan3Hari: rawForecast.map((e) => Map<String, dynamic>.from(e as Map)).toList(),
    );
  }
}

/// Layanan Cuaca Pertanian Live & Rekomendasi Pemupukan dari /api/cuaca
class WeatherService {
  static final WeatherService instance = WeatherService._();
  WeatherService._();

  static const String _cacheKey = 'cached_live_weather_json';
  final GpsService _gpsService = GpsService();

  Future<WeatherInfo?> fetchLiveWeather({bool useDeviceGps = false}) async {
    try {
      final params = <String, dynamic>{};

      if (useDeviceGps) {
        final pos = await _gpsService.getCurrentLocation();
        if (pos != null) {
          params['lat'] = pos.position.latitude.toStringAsFixed(4);
          params['lon'] = pos.position.longitude.toStringAsFixed(4);
          params['isGps'] = 'true';
        }
      }

      final res = await ApiClient.instance.get('/cuaca', queryParameters: params);
      if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
        final data = Map<String, dynamic>.from(res.data['data'] as Map);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_cacheKey, jsonEncode(data));
        return WeatherInfo.fromJson(data);
      }
    } catch (e) {
      debugPrint('WeatherService fetch error: $e');
    }

    // Jika offline, kembalikan cache cuaca terakhir (jika pernah dimuat)
    return await getCachedWeather();
  }

  Future<WeatherInfo?> getCachedWeather() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        return WeatherInfo.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      }
    } catch (_) {}
    return null;
  }
}
