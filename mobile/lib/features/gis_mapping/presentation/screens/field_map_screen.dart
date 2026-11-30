import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/gps_service.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/app_preferences_service.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/database/app_database.dart';
import '../../../pupuk/presentation/screens/kartu_tani_screen.dart';
import '../../providers/survey_provider.dart';

enum MapLayerType {
  googleHybrid,
  googleRoadmap,
  esriSatellite,
  openStreetMap,
}

/// Layar Peta Spasial GIS Interaktif BPP Lembeyan
/// Fitur lengkap setara Web GIS:
/// - Google Satelit Hybrid resolusi tinggi (hingga zoom 20 tanpa blank tile)
/// - Pencarian Lokasi Wilayah (/api/geocode) & Pencarian Petani/Sawah Neon
/// - Label nama pemilik & luas di atas setiap poligon sawah
/// - Klik poligon/label -> Detail Petak Sawah lengkap (Pemilik, NIK, Luas, Komoditas, Batas, Kartu Tani)
/// - Deep-link fokus otomatis ke sawah petani tertentu dari halaman Daftar Petani
/// - Mode Jelajah vs Mode Ukur Poligon Sawah (anti salah klik patok)
class FieldMapScreen extends ConsumerStatefulWidget {
  final String? focusPetaniId;
  final String? focusPetaniNik;
  final String? focusPetaniName;

  const FieldMapScreen({
    super.key,
    this.focusPetaniId,
    this.focusPetaniNik,
    this.focusPetaniName,
  });

  @override
  ConsumerState<FieldMapScreen> createState() => _FieldMapScreenState();
}

class _FieldMapScreenState extends ConsumerState<FieldMapScreen> {
  final MapController _mapController = MapController();
  final GpsService _gpsService = GpsService();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  LatLng? _currentGpsPos;
  double _gpsAccuracy = 0.0;
  MapLayerType _currentLayer = MapLayerType.googleHybrid;
  bool _showRegisteredLahan = true;
  bool _showOwnerLabels = true;
  bool _isMeasuringMode = false;
  bool _isLoadingLahan = true;

  List<Map<String, dynamic>> _registeredLahan = [];
  String? _selectedLahanId;

  // Pencarian Lokasi & Lahan
  Timer? _searchDebounce;
  bool _isSearching = false;
  bool _showSearchDropdown = false;
  List<Map<String, dynamic>> _localMatches = [];
  List<Map<String, dynamic>> _geocodeMatches = [];
  LatLng? _searchPinPos;
  String? _searchPinLabel;

  // Titik default Kecamatan Lembeyan, Magetan
  static const LatLng _centerLembeyan = LatLng(-7.7475, 111.3822);

  bool get _hasFocusTarget =>
      (widget.focusPetaniId != null && widget.focusPetaniId!.isNotEmpty) ||
      (widget.focusPetaniNik != null && widget.focusPetaniNik!.isNotEmpty) ||
      (widget.focusPetaniName != null && widget.focusPetaniName!.isNotEmpty);

  @override
  void initState() {
    super.initState();
    _loadMapPreferences();
    _loadRegisteredLahan();
    // Jangan pindah kamera ke GPS jika sedang deep-link fokus ke sawah petani tertentu
    _initGps(moveCamera: !_hasFocusTarget);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _loadMapPreferences() {
    final prefLayer = AppPreferencesService.instance.defaultMapLayer;
    _showOwnerLabels = AppPreferencesService.instance.showOwnerLabels;
    if (prefLayer == 'google_roadmap') {
      _currentLayer = MapLayerType.googleRoadmap;
    } else if (prefLayer == 'esri_satellite') {
      _currentLayer = MapLayerType.esriSatellite;
    } else if (prefLayer == 'osm') {
      _currentLayer = MapLayerType.openStreetMap;
    } else {
      _currentLayer = MapLayerType.googleHybrid;
    }
  }

  Future<void> _openGoogleMaps(LatLng target) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1&query=${target.latitude},${target.longitude}',
    );
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  Future<void> _initGps({bool moveCamera = true}) async {
    final pos = await _gpsService.getCurrentLocation();
    if (pos != null && mounted) {
      setState(() {
        _currentGpsPos = pos.position;
        _gpsAccuracy = pos.accuracyMeters;
      });
      if (moveCamera) {
        _mapController.move(pos.position, 17.5);
      }
    }
  }

  Future<void> _loadRegisteredLahan() async {
    if (mounted) setState(() => _isLoadingLahan = true);
    final db = await AppDatabase.instance.database;

    // 1. Tarik data poligon lahan lengkap real-time dari Neon (/api/lahan)
    try {
      final res = await ApiClient.instance.get('/lahan');
      if (res.statusCode == 200) {
        final raw = res.data;
        final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
        if (items.isNotEmpty) {
          final batch = db.batch();
          batch.delete('cached_lahan');
          for (final l in items) {
            final map = Map<String, dynamic>.from(l as Map);
            final petaniObj = map['petani'] as Map<String, dynamic>?;
            String coordsJson = '[]';
            if (map['coordinates'] is String) {
              coordsJson = map['coordinates'];
            } else if (map['coordinates'] is List) {
              coordsJson = jsonEncode(map['coordinates']);
            }
            batch.insert('cached_lahan', {
              'id': map['id']?.toString() ?? '',
              'kode_lahan': map['kodeLahan']?.toString() ?? '',
              'nama_lahan': map['namaLahan']?.toString() ?? 'Lahan',
              'petani_nama': petaniObj?['nama']?.toString() ?? map['petaniNama']?.toString() ?? 'Petani',
              'desa': petaniObj?['desa']?.toString() ?? map['desa']?.toString() ?? 'Kediren',
              'komoditas': map['komoditas']?.toString() ?? 'Padi',
              'luas_ha': (map['luasHa'] as num?)?.toDouble() ?? 0.0,
              'coordinates_json': coordsJson,
              'detail_json': jsonEncode(map),
            });
          }
          await batch.commit(noResult: true);
        }
      }
    } catch (_) {}

    // 2. Parse seluruh poligon lahan dari cache SQLite
    try {
      final rows = await db.query('cached_lahan');
      final List<Map<String, dynamic>> parsed = [];

      for (final r in rows) {
        final rawCoords = r['coordinates_json'] as String? ?? '[]';
        final decoded = jsonDecode(rawCoords) as List<dynamic>;
        final points = decoded.map((c) {
          final lat = (c[0] as num).toDouble();
          final lng = (c[1] as num).toDouble();
          return LatLng(lat, lng);
        }).toList();

        if (points.length < 3) continue;

        Map<String, dynamic> detail = {};
        final detailStr = r['detail_json'] as String?;
        if (detailStr != null && detailStr.isNotEmpty) {
          try {
            detail = Map<String, dynamic>.from(jsonDecode(detailStr) as Map);
          } catch (_) {}
        }

        final petaniObj = detail['petani'] as Map<String, dynamic>?;
        final poktanObj = petaniObj?['poktan'] as Map<String, dynamic>?;

        // Hitung centroid poligon
        double cLat = (detail['centerLat'] as num?)?.toDouble() ?? 0.0;
        double cLng = (detail['centerLng'] as num?)?.toDouble() ?? 0.0;
        if (cLat == 0.0 && cLng == 0.0) {
          for (final pt in points) {
            cLat += pt.latitude;
            cLng += pt.longitude;
          }
          cLat /= points.length;
          cLng /= points.length;
        }

        parsed.add({
          'id': r['id']?.toString() ?? '',
          'kodeLahan': detail['kodeLahan']?.toString() ?? r['kode_lahan']?.toString() ?? '-',
          'namaLahan': detail['namaLahan']?.toString() ?? r['nama_lahan']?.toString() ?? 'Lahan Sawah',
          'petaniId': detail['petaniId']?.toString() ?? petaniObj?['id']?.toString() ?? '',
          'petaniNik': petaniObj?['nik']?.toString() ?? '',
          'petaniNama': petaniObj?['nama']?.toString() ?? r['petani_nama']?.toString() ?? 'Petani',
          'poktanNama': poktanObj?['nama']?.toString() ?? '-',
          'desa': petaniObj?['desa']?.toString() ?? r['desa']?.toString() ?? 'Kediren',
          'komoditas': detail['komoditas']?.toString() ?? r['komoditas']?.toString() ?? 'Padi',
          'luasHa': (detail['luasHa'] as num?)?.toDouble() ?? (r['luas_ha'] as num?)?.toDouble() ?? 0.0,
          'luasM2': (detail['luasM2'] as num?)?.toDouble() ?? ((r['luas_ha'] as num?)?.toDouble() ?? 0.0) * 10000,
          'statusKepemilikan': detail['statusKepemilikan']?.toString() ?? 'Milik Sendiri',
          'statusIrigasi': detail['statusIrigasi']?.toString() ?? 'Irigasi Teknis',
          'statusVerifikasi': detail['statusVerifikasi']?.toString() ?? 'TERVERIFIKASI',
          'batasUtara': detail['batasUtara']?.toString() ?? '-',
          'batasSelatan': detail['batasSelatan']?.toString() ?? '-',
          'batasTimur': detail['batasTimur']?.toString() ?? '-',
          'batasBarat': detail['batasBarat']?.toString() ?? '-',
          'centroid': LatLng(cLat, cLng),
          'points': points,
        });
      }

      if (mounted) {
        setState(() {
          _registeredLahan = parsed;
          _isLoadingLahan = false;
        });

        // Fokus otomatis jika dibuka dari halaman Daftar Petani
        if (_hasFocusTarget) {
          _focusOnRequestedFarmer();
        } else if (_currentGpsPos == null && parsed.isNotEmpty) {
          // Arahkan peta ke hamparan sawah terdaftar pertama jika GPS belum mengunci
          final firstCenter = parsed.first['centroid'] as LatLng;
          _mapController.move(firstCenter, 17.5);
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingLahan = false);
    }
  }

  void _focusOnRequestedFarmer() {
    Map<String, dynamic>? matched;
    for (final lahan in _registeredLahan) {
      final pid = lahan['petaniId']?.toString() ?? '';
      final pnik = lahan['petaniNik']?.toString() ?? '';
      final pname = (lahan['petaniNama']?.toString() ?? '').toLowerCase();

      if (widget.focusPetaniId != null && widget.focusPetaniId!.isNotEmpty && pid == widget.focusPetaniId) {
        matched = lahan;
        break;
      }
      if (widget.focusPetaniNik != null && widget.focusPetaniNik!.isNotEmpty && pnik == widget.focusPetaniNik) {
        matched = lahan;
        break;
      }
      if (widget.focusPetaniName != null &&
          widget.focusPetaniName!.isNotEmpty &&
          pname == widget.focusPetaniName!.toLowerCase()) {
        matched = lahan;
        break;
      }
    }

    if (matched != null) {
      final centroid = matched['centroid'] as LatLng;
      setState(() => _selectedLahanId = matched!['id']?.toString());
      Future.delayed(const Duration(milliseconds: 250), () {
        if (!mounted) return;
        _mapController.move(centroid, 18.5);
        _showLahanDetailBottomSheet(matched!);
      });
    } else if (mounted) {
      final targetName = widget.focusPetaniName ?? widget.focusPetaniNik ?? 'petani ini';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Belum ada poligon sawah terpetakan untuk $targetName. Ketuk "Mulai Ukur Sawah" untuk memetakannya.'),
          backgroundColor: AppColors.accentAmber,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  // Pencarian Gabungan: Poligon Sawah Neon + Pencarian Lokasi /api/geocode (sama seperti Web GIS)
  void _onSearchChanged(String raw) {
    final q = raw.trim();
    _searchDebounce?.cancel();

    if (q.isEmpty) {
      setState(() {
        _localMatches = [];
        _geocodeMatches = [];
        _showSearchDropdown = false;
        _isSearching = false;
      });
      return;
    }

    final lower = q.toLowerCase();
    final local = _registeredLahan.where((l) {
      final nama = (l['petaniNama']?.toString() ?? '').toLowerCase();
      final nik = (l['petaniNik']?.toString() ?? '').toLowerCase();
      final lahan = (l['namaLahan']?.toString() ?? '').toLowerCase();
      final kode = (l['kodeLahan']?.toString() ?? '').toLowerCase();
      final desa = (l['desa']?.toString() ?? '').toLowerCase();
      return nama.contains(lower) || nik.contains(lower) || lahan.contains(lower) || kode.contains(lower) || desa.contains(lower);
    }).take(6).toList();

    setState(() {
      _localMatches = local;
      _showSearchDropdown = true;
      _isSearching = q.length >= 2;
    });

    if (q.length >= 2) {
      _searchDebounce = Timer(const Duration(milliseconds: 420), () async {
        try {
          final res = await ApiClient.instance.get('/geocode', queryParameters: {'q': q});
          if (res.statusCode == 200 && res.data is Map && res.data['success'] == true) {
            final rawResults = (res.data['results'] as List?) ?? [];
            if (mounted) {
              setState(() {
                _geocodeMatches = rawResults.map((e) => Map<String, dynamic>.from(e as Map)).take(6).toList();
                _isSearching = false;
              });
            }
            return;
          }
        } catch (_) {}
        if (mounted) setState(() => _isSearching = false);
      });
    }
  }

  /// Ray-casting Point-in-Polygon untuk mendeteksi klik di dalam poligon sawah
  bool _isPointInPolygon(LatLng point, List<LatLng> polygon) {
    bool isInside = false;
    int j = polygon.length - 1;
    for (int i = 0; i < polygon.length; i++) {
      final xi = polygon[i].latitude;
      final yi = polygon[i].longitude;
      final xj = polygon[j].latitude;
      final yj = polygon[j].longitude;

      final intersect = ((yi > point.longitude) != (yj > point.longitude)) &&
          (point.latitude < (xj - xi) * (point.longitude - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
      if (intersect) isInside = !isInside;
      j = i;
    }
    return isInside;
  }

  void _handleMapTap(LatLng point, SurveyNotifier surveyNotifier) {
    if (_showSearchDropdown) {
      setState(() => _showSearchDropdown = false);
      _searchFocusNode.unfocus();
      return;
    }

    if (_isMeasuringMode) {
      HapticFeedback.selectionClick();
      surveyNotifier.addPoint(point);
      return;
    }

    // Mode Jelajah: cek apakah klik berada di dalam salah satu poligon sawah terdaftar
    if (_showRegisteredLahan) {
      for (final lahan in _registeredLahan) {
        final pts = lahan['points'] as List<LatLng>;
        if (_isPointInPolygon(point, pts)) {
          HapticFeedback.lightImpact();
          setState(() => _selectedLahanId = lahan['id']?.toString());
          _showLahanDetailBottomSheet(lahan);
          return;
        }
      }
    }
  }

  void _showLahanDetailBottomSheet(Map<String, dynamic> lahan) {
    final luasHa = (lahan['luasHa'] as num?)?.toDouble() ?? 0.0;
    final luasM2 = (lahan['luasM2'] as num?)?.toDouble() ?? (luasHa * 10000);
    final nik = lahan['petaniNik']?.toString() ?? '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(4)),
                ),
              ),

              // Header Kode & Status
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.primarySurface, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      lahan['kodeLahan'] ?? '-',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      lahan['statusVerifikasi'] ?? 'TERVERIFIKASI',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.success),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),

              // Nama Pemilik & Petak
              Text(
                lahan['petaniNama']?.toString().toUpperCase() ?? 'PETANI',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.textMain),
              ),
              const SizedBox(height: 2),
              Text(
                'Petak: ${lahan['namaLahan']} • Poktan ${lahan['poktanNama']} • Desa ${lahan['desa']}',
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              if (nik.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  'NIK: $nik',
                  style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                ),
              ],

              const SizedBox(height: 14),

              // Grid Metrik Utama
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _buildDetailMetric('Luas Sawah', '${luasHa.toStringAsFixed(2)} Ha', '${luasM2.toStringAsFixed(0)} m²', AppColors.primaryDark),
                        _buildDetailMetric('Komoditas', lahan['komoditas'] ?? 'Padi', lahan['statusIrigasi'] ?? '-', AppColors.accentAmber),
                        _buildDetailMetric('Kepemilikan', lahan['statusKepemilikan'] ?? '-', 'Desa ${lahan['desa']}', AppColors.accentBlue),
                      ],
                    ),
                    const Divider(height: 20),
                    // Batas Sempadan
                    Row(
                      children: [
                        Expanded(child: _buildBatasText('Utara', lahan['batasUtara'])),
                        Expanded(child: _buildBatasText('Timur', lahan['batasTimur'])),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(child: _buildBatasText('Selatan', lahan['batasSelatan'])),
                        Expanded(child: _buildBatasText('Barat', lahan['batasBarat'])),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Tombol Aksi Langsung
              Row(
                children: [
                  if (nik.isNotEmpty)
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primaryDark,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => KartuTaniScreen(initialNik: nik)),
                          );
                        },
                        icon: const Icon(Icons.badge_outlined, size: 18),
                        label: const Text('Kartu Tani', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  if (nik.isNotEmpty) const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primaryDark,
                        side: const BorderSide(color: AppColors.primaryDark),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showFertilizerCalculatorModal(luasHa);
                      },
                      icon: const Icon(Icons.calculate_outlined, size: 18),
                      label: const Text('Hitung Pupuk', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.accentBlue,
                    side: const BorderSide(color: AppColors.accentBlue),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => _openGoogleMaps(lahan['centroid'] as LatLng),
                  icon: const Icon(Icons.directions, size: 18),
                  label: const Text('Buka Rute di Google Maps', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailMetric(String label, String value, String sub, Color color) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            sub,
            style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildBatasText(String arah, dynamic val) {
    final text = (val == null || val.toString().trim().isEmpty || val.toString() == 'null') ? '-' : val.toString();
    return Text(
      '$arah: $text',
      style: const TextStyle(fontSize: 11, color: AppColors.textMain),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  void _confirmResetSurvey(SurveyNotifier notifier) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.danger),
            SizedBox(width: 8),
            Text('Reset Poligon Peta', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: const Text(
          'Hapus seluruh titik patok yang sedang diukur dan kosongkan gambar poligon saat ini?',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal', style: TextStyle(color: AppColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              notifier.resetSurvey();
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            child: const Text('Hapus & Reset'),
          ),
        ],
      ),
    );
  }

  void _showFertilizerCalculatorModal(double luasHa) {
    final urea = luasHa * 250.0;
    final npk = luasHa * 300.0;
    final organik = luasHa * 500.0;
    final benih = luasHa * 25.0;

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
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
                  child: const Icon(Icons.calculate, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 10),
                const Text('Kalkulator Dosis Pupuk Otomatis', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Rekomendasi BPP Lembeyan untuk luas ${luasHa.toStringAsFixed(2)} Ha (${(luasHa * 10000).toStringAsFixed(0)} m²)',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const Divider(height: 22),
            _buildCalcRow('Kebutuhan Benih', '${benih.toStringAsFixed(1)} kg', 'Standar Rekomendasi MT Lembeyan'),
            _buildCalcRow('Pupuk Urea (Subsidi)', '${urea.toStringAsFixed(0)} kg', 'Aplikasi 2 tahap (fase vegetatif)'),
            _buildCalcRow('Pupuk NPK Phonska', '${npk.toStringAsFixed(0)} kg', 'Formula 15-10-12'),
            _buildCalcRow('Pupuk Organik / Kompos', '${organik.toStringAsFixed(0)} kg', 'Pembenah struktur tanah sawah'),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                child: const Text('Tutup', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalcRow(String title, String qty, String note) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              Text(note, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
            ],
          ),
          Text(qty, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.primaryDark)),
        ],
      ),
    );
  }

  void _showLayerSelector() {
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
            const Text('Pengaturan Lapisan Peta GIS', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.satellite, color: AppColors.primary),
              title: const Text('Google Satelit Hybrid (Rekomendasi)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text('Citra satelit tajam + nama toko, masjid, jalan & desa', style: TextStyle(fontSize: 11.5)),
              trailing: _currentLayer == MapLayerType.googleHybrid ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
              onTap: () {
                setState(() => _currentLayer = MapLayerType.googleHybrid);
                AppPreferencesService.instance.setDefaultMapLayer('google_hybrid');
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.storefront_outlined, color: AppColors.accentAmber),
              title: const Text('Google Maps (Jalan, Toko & Tempat)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text('Tampilan peta jalan & ikon tempat persis Google Maps', style: TextStyle(fontSize: 11.5)),
              trailing: _currentLayer == MapLayerType.googleRoadmap ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
              onTap: () {
                setState(() => _currentLayer = MapLayerType.googleRoadmap);
                AppPreferencesService.instance.setDefaultMapLayer('google_roadmap');
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.satellite_alt, color: AppColors.accentBlue),
              title: const Text('Esri World Imagery', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text('Citra satelit murni tanpa teks nama jalan', style: TextStyle(fontSize: 11.5)),
              trailing: _currentLayer == MapLayerType.esriSatellite ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
              onTap: () {
                setState(() => _currentLayer = MapLayerType.esriSatellite);
                AppPreferencesService.instance.setDefaultMapLayer('esri_satellite');
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.map_outlined, color: AppColors.textMain),
              title: const Text('Peta Jalan OpenStreetMap', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
              subtitle: const Text('Peta vektor jalan dan batas administrasi ringan', style: TextStyle(fontSize: 11.5)),
              trailing: _currentLayer == MapLayerType.openStreetMap ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
              onTap: () {
                setState(() => _currentLayer = MapLayerType.openStreetMap);
                AppPreferencesService.instance.setDefaultMapLayer('osm');
                Navigator.pop(ctx);
              },
            ),
            const Divider(),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tampilkan Poligon Sawah Terdaftar', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              value: _showRegisteredLahan,
              activeThumbColor: AppColors.primary,
              onChanged: (val) {
                setState(() => _showRegisteredLahan = val);
                Navigator.pop(ctx);
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tampilkan Label Nama Pemilik', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              value: _showOwnerLabels,
              activeThumbColor: AppColors.primary,
              onChanged: (val) {
                setState(() => _showOwnerLabels = val);
                AppPreferencesService.instance.setShowOwnerLabels(val);
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  String _currentTileUrl() {
    switch (_currentLayer) {
      case MapLayerType.googleRoadmap:
        return ApiEndpoints.googleRoadmapUrl;
      case MapLayerType.esriSatellite:
        return ApiEndpoints.esriSatelliteUrl;
      case MapLayerType.openStreetMap:
        return ApiEndpoints.openStreetMapUrl;
      case MapLayerType.googleHybrid:
        return ApiEndpoints.googleSatelliteHybridUrl;
    }
  }

  int _currentMaxNativeZoom() {
    switch (_currentLayer) {
      case MapLayerType.esriSatellite:
        return 17; // Cegah grey tile "Map data not yet available" saat zoom dekat di Magetan
      case MapLayerType.openStreetMap:
        return 19;
      case MapLayerType.googleRoadmap:
      case MapLayerType.googleHybrid:
        return 20;
    }
  }

  String _currentLayerSubtitle() {
    switch (_currentLayer) {
      case MapLayerType.googleRoadmap:
        return 'Google Maps • ${_registeredLahan.length} Petak Neon';
      case MapLayerType.esriSatellite:
        return 'Esri Satelit • ${_registeredLahan.length} Petak Neon';
      case MapLayerType.openStreetMap:
        return 'OpenStreetMap • ${_registeredLahan.length} Petak Neon';
      case MapLayerType.googleHybrid:
        return 'Google Satelit Hybrid • ${_registeredLahan.length} Petak Neon';
    }
  }

  @override
  Widget build(BuildContext context) {
    final survey = ref.watch(surveyProvider);
    final surveyNotifier = ref.read(surveyProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _isMeasuringMode ? 'Mode Ukur Poligon Sawah' : 'Peta Sawah GIS Lembeyan',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
            ),
            Text(
              _currentLayerSubtitle(),
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          if (_isMeasuringMode && survey.points.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep),
              tooltip: 'Reset Titik Patok',
              onPressed: () => _confirmResetSurvey(surveyNotifier),
            ),
          IconButton(
            icon: const Icon(Icons.layers_outlined),
            tooltip: 'Pilih Layer Peta',
            onPressed: _showLayerSelector,
          ),
          IconButton(
            icon: const Icon(Icons.my_location),
            tooltip: 'Pusatkan GPS Saya',
            onPressed: () => _initGps(moveCamera: true),
          ),
        ],
      ),
      body: Stack(
        children: [
          // 1. PETA GIS SATELIT INTERAKTIF
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _centerLembeyan,
              initialZoom: 16.5,
              maxZoom: 20.0,
              minZoom: 11.0,
              onTap: (tapPosition, point) => _handleMapTap(point, surveyNotifier),
            ),
            children: [
              TileLayer(
                urlTemplate: _currentTileUrl(),
                userAgentPackageName: 'com.bpplembeyan.pertanian_mobile',
                maxNativeZoom: _currentMaxNativeZoom(),
                maxZoom: 20,
              ),

              // Poligon Lahan Terdaftar dari Neon PostgreSQL
              if (_showRegisteredLahan && _registeredLahan.isNotEmpty)
                PolygonLayer(
                  polygons: _registeredLahan.map((lahan) {
                    final isSelected = lahan['id'] == _selectedLahanId;
                    return Polygon(
                      points: lahan['points'] as List<LatLng>,
                      color: isSelected
                          ? const Color(0xFFF59E0B).withAlpha(115)
                          : const Color(0xFF10B981).withAlpha(80),
                      borderColor: isSelected ? const Color(0xFFFBBF24) : const Color(0xFFFFFFFF),
                      borderStrokeWidth: isSelected ? 3.2 : 1.8,
                      isFilled: true,
                    );
                  }).toList(),
                ),

              // Label Nama Pemilik + Luas di atas setiap Poligon Sawah (dapat diklik!)
              if (_showRegisteredLahan && _showOwnerLabels && _registeredLahan.isNotEmpty)
                MarkerLayer(
                  markers: _registeredLahan.map((lahan) {
                    final isSelected = lahan['id'] == _selectedLahanId;
                    final centroid = lahan['centroid'] as LatLng;
                    final owner = lahan['petaniNama']?.toString() ?? 'Petani';
                    final luas = (lahan['luasHa'] as num?)?.toDouble() ?? 0.0;

                    return Marker(
                      point: centroid,
                      width: 126,
                      height: 36,
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          setState(() => _selectedLahanId = lahan['id']?.toString());
                          _mapController.move(centroid, 18.5);
                          _showLahanDetailBottomSheet(lahan);
                        },
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFD97706)
                                  : const Color(0xD90F172A),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected ? Colors.white : const Color(0xFF34D399),
                                width: 1.1,
                              ),
                              boxShadow: const [
                                BoxShadow(color: Colors.black38, blurRadius: 4, offset: Offset(0, 1)),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  owner,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                                ),
                                Text(
                                  '${luas.toStringAsFixed(2)} Ha',
                                  style: TextStyle(
                                    color: isSelected ? Colors.white : const Color(0xFFA7F3D0),
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w700,
                                    height: 1.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),

              // Poligon Sawah yang sedang diukur (Mode Ukur)
              if (_isMeasuringMode && survey.points.length >= 3)
                PolygonLayer(
                  polygons: [
                    Polygon(
                      points: survey.points,
                      color: AppColors.primary.withAlpha(100),
                      borderColor: AppColors.accentYellow,
                      borderStrokeWidth: 3.2,
                      isFilled: true,
                    ),
                  ],
                ),

              // Garis batas antar patok ukur
              if (_isMeasuringMode && survey.points.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: survey.points,
                      color: AppColors.accentYellow,
                      strokeWidth: 3.0,
                    ),
                  ],
                ),

              // Marker titik patok ukur + GPS + Pin Hasil Pencarian
              MarkerLayer(
                markers: [
                  if (_isMeasuringMode)
                    for (int i = 0; i < survey.points.length; i++)
                      Marker(
                        point: survey.points[i],
                        width: 26,
                        height: 26,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppColors.primaryDark,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: Center(
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                      ),

                  if (_searchPinPos != null)
                    Marker(
                      point: _searchPinPos!,
                      width: 150,
                      height: 56,
                      child: GestureDetector(
                        onTap: () => _openGoogleMaps(_searchPinPos!),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: AppColors.danger,
                                borderRadius: BorderRadius.circular(8),
                                boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                              ),
                              child: Text(
                                _searchPinLabel ?? 'Lokasi',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                              ),
                            ),
                            const Icon(Icons.location_on, color: AppColors.danger, size: 30),
                          ],
                        ),
                      ),
                    ),

                  if (_currentGpsPos != null)
                    Marker(
                      point: _currentGpsPos!,
                      width: 30,
                      height: 30,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.accentBlue.withAlpha(230),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
                        ),
                        child: const Icon(Icons.my_location, color: Colors.white, size: 15),
                      ),
                    ),
                ],
              ),
            ],
          ),

          // 2. FLOATING SEARCH BAR (Pencarian Toko, Tempat, Desa, Petani & Koordinat ala Google Maps)
          Positioned(
            top: 10,
            left: 12,
            right: 12,
            child: Column(
              children: [
                Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(14),
                  color: Colors.white,
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: _onSearchChanged,
                    style: const TextStyle(fontSize: 13.5),
                    decoration: InputDecoration(
                      hintText: 'Cari toko, tempat, desa, petani, atau koordinat...',
                      hintStyle: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                      prefixIcon: const Icon(Icons.search, color: AppColors.primaryDark, size: 21),
                      suffixIcon: _isSearching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : _searchController.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _localMatches = [];
                                      _geocodeMatches = [];
                                      _showSearchDropdown = false;
                                      _searchPinPos = null;
                                      _searchPinLabel = null;
                                    });
                                  },
                                )
                              : null,
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),

                // Dropdown Hasil Pencarian (Petak Sawah Neon + Toko/Tempat/Lokasi Geocode)
                if (_showSearchDropdown && (_localMatches.isNotEmpty || _geocodeMatches.isNotEmpty))
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    constraints: const BoxConstraints(maxHeight: 300),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 10, offset: Offset(0, 4))],
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      children: [
                        if (_localMatches.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(14, 6, 14, 4),
                            child: Text(
                              'PETAK SAWAH TERDAFTAR (NEON)',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.primaryDark),
                            ),
                          ),
                          ..._localMatches.map((l) => ListTile(
                                dense: true,
                                leading: const Icon(Icons.agriculture, color: AppColors.primary, size: 20),
                                title: Text(
                                  '${l['petaniNama']} • ${l['namaLahan']}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                subtitle: Text(
                                  'Desa ${l['desa']} • ${(l['luasHa'] as num).toStringAsFixed(2)} Ha • ${l['komoditas']}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                ),
                                onTap: () {
                                  final c = l['centroid'] as LatLng;
                                  setState(() {
                                    _selectedLahanId = l['id']?.toString();
                                    _showSearchDropdown = false;
                                    _searchPinPos = null;
                                  });
                                  _searchFocusNode.unfocus();
                                  _mapController.move(c, 18.5);
                                  _showLahanDetailBottomSheet(l);
                                },
                              )),
                        ],
                        if (_geocodeMatches.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(14, 8, 14, 4),
                            child: Text(
                              'TOKO / TEMPAT / LOKASI',
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: AppColors.accentBlue),
                            ),
                          ),
                          ..._geocodeMatches.map((g) {
                            final dist = g['distanceKm'];
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.place, color: AppColors.danger, size: 20),
                              title: Text(
                                g['name']?.toString() ?? 'Lokasi',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              subtitle: Text(
                                (g['address']?.toString() ?? '').replaceAll('&bull;', '•'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                              ),
                              trailing: dist != null
                                  ? Text(
                                      '$dist km',
                                      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                    )
                                  : null,
                              onTap: () {
                                final lat = (g['lat'] as num?)?.toDouble();
                                final lng = (g['lng'] as num?)?.toDouble();
                                if (lat != null && lng != null) {
                                  final target = LatLng(lat, lng);
                                  setState(() {
                                    _searchPinPos = target;
                                    _searchPinLabel = g['name']?.toString() ?? 'Lokasi';
                                    _showSearchDropdown = false;
                                  });
                                  _searchFocusNode.unfocus();
                                  _mapController.move(target, 17.5);
                                }
                              },
                            );
                          }),
                        ],
                      ],
                    ),
                  ),

                // Panel Live Measurement saat Mode Ukur Sawah aktif
                if (_isMeasuringMode) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(245),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${survey.liveLuasHa} Ha (${survey.liveLuasM2.toStringAsFixed(0)} m²)',
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                              ),
                              Text(
                                '${survey.points.length} Patok • Keliling: ${survey.livePerimeterMeters} m${_gpsAccuracy > 0 ? " • GPS ±${_gpsAccuracy.toStringAsFixed(0)}m" : ""}',
                                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        if (survey.liveLuasHa > 0)
                          IconButton(
                            onPressed: () => _showFertilizerCalculatorModal(survey.liveLuasHa),
                            icon: const Icon(Icons.calculate, color: AppColors.primary),
                            tooltip: 'Kalkulator Pupuk',
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Loading indicator halus saat memuat poligon
          if (_isLoadingLahan)
            const Positioned(
              top: 70,
              right: 20,
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Colors.white,
                child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
              ),
            ),

          // 3. PANEL AKSI BAWAH (Mode Jelajah vs Mode Ukur Sawah)
          Positioned(
            bottom: 18,
            left: 16,
            right: 16,
            child: !_isMeasuringMode
                ? Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(245),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3))],
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.touch_app, color: AppColors.primaryDark, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Ketuk petak sawah untuk detail (${_registeredLahan.length} petak)',
                                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: AppColors.textMain),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          onPressed: () {
                            setState(() => _isMeasuringMode = true);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Mode Ukur aktif: Ketuk sudut-sudut pematang sawah pada peta untuk menggambar poligon.'),
                                backgroundColor: AppColors.primaryDark,
                                duration: Duration(seconds: 3),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryDark,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          icon: const Icon(Icons.square_foot, size: 18),
                          label: const Text('Ukur Sawah', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        ),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () {
                              setState(() => _isMeasuringMode = false);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: AppColors.textMain,
                              elevation: 3,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            icon: const Icon(Icons.close, size: 18),
                            label: const Text('Selesai Ukur', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ),
                          Row(
                            children: [
                              if (survey.points.isNotEmpty)
                                FloatingActionButton.small(
                                  heroTag: 'btn_reset_m',
                                  onPressed: () => _confirmResetSurvey(surveyNotifier),
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppColors.danger,
                                  child: const Icon(Icons.delete_outline),
                                ),
                              const SizedBox(width: 6),
                              if (survey.points.isNotEmpty)
                                FloatingActionButton.small(
                                  heroTag: 'btn_undo_m',
                                  onPressed: () => surveyNotifier.undoLastPoint(),
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppColors.accentAmber,
                                  child: const Icon(Icons.undo),
                                ),
                              const SizedBox(width: 6),
                              FloatingActionButton.small(
                                heroTag: 'btn_gps_pin',
                                onPressed: () {
                                  if (_currentGpsPos != null) {
                                    surveyNotifier.addPoint(_currentGpsPos!);
                                  } else {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('Menunggu sinyal GPS... Anda dapat langsung mengetuk peta.')),
                                    );
                                  }
                                },
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                child: const Icon(Icons.add_location_alt),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: survey.points.length >= 3 ? AppColors.primaryDark : Colors.grey.shade400,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: survey.points.length >= 3 ? () => _showSaveBottomSheet(context, survey) : null,
                          icon: const Icon(Icons.save_outlined),
                          label: Text(
                            survey.points.length >= 3
                                ? 'Simpan Petak Sawah (${survey.liveLuasHa} Ha)'
                                : 'Ketuk Minimal ${3 - survey.points.length} Sudut Sawah Lagi',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _showSaveBottomSheet(BuildContext context, SurveyState survey) async {
    final TextEditingController namaLahanController = TextEditingController();
    final TextEditingController utaraController = TextEditingController();
    final TextEditingController timurController = TextEditingController();
    final TextEditingController selatanController = TextEditingController();
    final TextEditingController baratController = TextEditingController();
    String selectedKomoditas = 'Padi';

    final user = AuthSessionService.instance.currentUser;
    final db = await AppDatabase.instance.database;
    List<Map<String, dynamic>> farmers = [];

    if (user != null && user.role == UserRole.petani) {
      farmers = [
        {
          'id': user.id,
          'nama': user.name,
          'nik': user.nik ?? '',
          'poktan_nama': user.poktanName ?? '-',
        }
      ];
    } else {
      final cached = await db.query('cached_petani', orderBy: 'nama ASC');
      farmers = cached.map((e) => Map<String, dynamic>.from(e)).toList();
      if (farmers.isEmpty) {
        try {
          final res = await ApiClient.instance.get('/petani');
          if (res.statusCode == 200) {
            final raw = res.data;
            final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
            farmers = items.map((e) {
              final m = Map<String, dynamic>.from(e as Map);
              return {
                'id': m['id']?.toString() ?? '',
                'nama': m['nama']?.toString() ?? '',
                'nik': m['nik']?.toString() ?? '',
                'poktan_nama': m['poktan']?['nama']?.toString() ?? '-',
              };
            }).toList();
          }
        } catch (_) {}
      }
    }

    // Jika dibuka dari halaman petani tertentu, otomatis pilih petani tersebut
    String? selectedPetaniId;
    if (widget.focusPetaniId != null && farmers.any((f) => f['id']?.toString() == widget.focusPetaniId)) {
      selectedPetaniId = widget.focusPetaniId;
    } else if (farmers.isNotEmpty) {
      selectedPetaniId = farmers.first['id']?.toString();
    }

    bool isSaving = false;
    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            left: 20,
            right: 20,
            top: 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Simpan Petak Sawah Hasil Ukur', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text(
                  'Hasil: ${survey.liveLuasHa} Ha (${survey.liveLuasM2.toStringAsFixed(0)} m²)',
                  style: const TextStyle(fontSize: 12, color: AppColors.primaryDark, fontWeight: FontWeight.bold),
                ),
                const Divider(height: 22),

                if (farmers.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    initialValue: selectedPetaniId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pemilik Lahan (Data Real Neon) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: farmers
                        .take(250)
                        .map((f) => DropdownMenuItem(
                              value: f['id']?.toString(),
                              child: Text('${f['nama']} (${f['nik']})', overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                            ))
                        .toList(),
                    onChanged: (v) => setSheetState(() => selectedPetaniId = v),
                  ),
                  const SizedBox(height: 12),
                ],

                TextField(
                  controller: namaLahanController,
                  decoration: const InputDecoration(
                    labelText: 'Nama Petak / Blok Hamparan *',
                    hintText: 'Contoh: Klampisireng / Blok Krajan',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),

                DropdownButtonFormField<String>(
                  initialValue: selectedKomoditas,
                  decoration: const InputDecoration(
                    labelText: 'Komoditas Tanaman',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ['Padi', 'Jagung', 'Tebu', 'Kedelai', 'Bawang Merah', 'Tembakau', 'Hortikultura']
                      .map((k) => DropdownMenuItem(value: k, child: Text(k, style: const TextStyle(fontSize: 13))))
                      .toList(),
                  onChanged: (v) => setSheetState(() => selectedKomoditas = v ?? selectedKomoditas),
                ),
                const SizedBox(height: 12),

                const Text('Batas Sempadan Fisik Lahan:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: utaraController,
                        decoration: const InputDecoration(labelText: 'Utara', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: timurController,
                        decoration: const InputDecoration(labelText: 'Timur', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: selatanController,
                        decoration: const InputDecoration(labelText: 'Selatan', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: baratController,
                        decoration: const InputDecoration(labelText: 'Barat', border: OutlineInputBorder(), isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primaryDark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: isSaving
                        ? null
                        : () async {
                            final namaLahan = namaLahanController.text.trim();
                            if (namaLahan.isEmpty || selectedPetaniId == null) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Pemilik lahan dan nama petak wajib diisi!'), backgroundColor: AppColors.danger),
                              );
                              return;
                            }
                            setSheetState(() => isSaving = true);

                            final selectedFarmer = farmers.firstWhere(
                              (f) => f['id']?.toString() == selectedPetaniId,
                              orElse: () => {'id': selectedPetaniId, 'nama': 'Petani', 'poktan_nama': '-'},
                            );
                            final coords = survey.points.map((p) => [p.latitude, p.longitude]).toList();

                            await db.insert('offline_surveys', {
                              'id': 'srv-${DateTime.now().millisecondsSinceEpoch}',
                              'nama_lahan': namaLahan,
                              'petani_id': selectedFarmer['id']?.toString() ?? '',
                              'petani_nama': selectedFarmer['nama']?.toString() ?? '',
                              'poktan_nama': selectedFarmer['poktan_nama']?.toString() ?? '-',
                              'komoditas': selectedKomoditas,
                              'coordinates_json': jsonEncode(coords),
                              'luas_ha': survey.liveLuasHa,
                              'luas_m2': survey.liveLuasM2,
                              'batas_utara': utaraController.text.trim(),
                              'batas_selatan': selatanController.text.trim(),
                              'batas_timur': timurController.text.trim(),
                              'batas_barat': baratController.text.trim(),
                              'client_submission_id': 'mob-${DateTime.now().millisecondsSinceEpoch}',
                              'sync_status': 'PENDING',
                              'recorded_at': DateTime.now().toIso8601String(),
                            });

                            final syncRes = await SyncService.instance.syncAll();
                            await _loadRegisteredLahan();

                            if (context.mounted) {
                              Navigator.pop(ctx);
                              setState(() => _isMeasuringMode = false);
                              ref.read(surveyProvider.notifier).resetSurvey();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    syncRes.uploadedSurveys > 0
                                        ? 'Petak sawah berhasil disimpan & langsung tersinkron ke Neon PostgreSQL!'
                                        : 'Petak sawah tersimpan di antrean offline dan siap disinkronkan.',
                                  ),
                                  backgroundColor: AppColors.primary,
                                ),
                              );
                            }
                          },
                    icon: isSaving
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.cloud_upload),
                    label: Text(isSaving ? 'Menyimpan...' : 'Simpan & Sinkronkan ke Neon'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
