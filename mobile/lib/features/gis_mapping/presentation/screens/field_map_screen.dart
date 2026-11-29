import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/api_endpoints.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/gps_service.dart';
import '../../../../core/services/auth_session_service.dart';
import '../../../../core/services/sync_service.dart';
import '../../../../core/database/app_database.dart';
import '../../providers/survey_provider.dart';

enum MapLayerType {
  esriSatellite,
  openStreetMap,
}

/// Layar Peta Spasial GIS Interaktif Lembeyan dengan Multi-Layer, Reset Patok & Real Neon Polygons
class FieldMapScreen extends ConsumerStatefulWidget {
  const FieldMapScreen({super.key});

  @override
  ConsumerState<FieldMapScreen> createState() => _FieldMapScreenState();
}

class _FieldMapScreenState extends ConsumerState<FieldMapScreen> {
  final MapController _mapController = MapController();
  final GpsService _gpsService = GpsService();
  LatLng? _currentGpsPos;
  double _gpsAccuracy = 0.0;
  MapLayerType _currentLayer = MapLayerType.esriSatellite;
  bool _showNeighborLahan = true;
  List<Map<String, dynamic>> _neighborPolygons = [];

  // Titik tengah resmi Kecamatan Lembeyan, Magetan (sinkron web)
  static const LatLng _centerLembeyan = LatLng(-7.737, 111.416);

  @override
  void initState() {
    super.initState();
    _initGps();
    _loadNeighborLahan();
  }

  Future<void> _initGps() async {
    final pos = await _gpsService.getCurrentLocation();
    if (pos != null && mounted) {
      setState(() {
        _currentGpsPos = pos.position;
        _gpsAccuracy = pos.accuracyMeters;
      });
      _mapController.move(pos.position, 17.0);
    }
  }

  Future<void> _loadNeighborLahan() async {
    final db = await AppDatabase.instance.database;

    // 1. Coba tarik poligon lahan real-time dari Neon PostgreSQL (/api/lahan)
    try {
      final res = await ApiClient.instance.get('/lahan');
      if (res.statusCode == 200) {
        final raw = res.data;
        final List items = raw is List ? raw : (raw is Map && raw['data'] is List ? raw['data'] : []);
        if (items.isNotEmpty) {
          final batch = db.batch();
          batch.delete('cached_lahan');
          for (final l in items) {
            final petaniObj = l['petani'] as Map<String, dynamic>?;
            String coordsJson = '[]';
            if (l['coordinates'] is String) {
              coordsJson = l['coordinates'];
            } else if (l['coordinates'] is List) {
              coordsJson = jsonEncode(l['coordinates']);
            }
            batch.insert('cached_lahan', {
              'id': l['id']?.toString() ?? '',
              'kode_lahan': l['kodeLahan']?.toString() ?? '',
              'nama_lahan': l['namaLahan']?.toString() ?? 'Lahan',
              'petani_nama': petaniObj?['nama']?.toString() ?? l['petaniNama']?.toString() ?? 'Petani',
              'desa': l['desa']?.toString() ?? petaniObj?['desa']?.toString() ?? 'Kediren',
              'komoditas': l['komoditas']?.toString() ?? 'Padi',
              'luas_ha': (l['luasHa'] as num?)?.toDouble() ?? 0.0,
              'coordinates_json': coordsJson,
            });
          }
          await batch.commit(noResult: true);
        }
      }
    } catch (_) {}

    // 2. Render seluruh poligon lahan tersimpan di SQLite (hasil sync Neon)
    try {
      final rows = await db.query('cached_lahan');
      final List<Map<String, dynamic>> list = [];
      for (final r in rows) {
        final rawCoords = r['coordinates_json'] as String? ?? '[]';
        final decoded = jsonDecode(rawCoords) as List<dynamic>;
        final points = decoded.map((c) {
          final lat = (c[0] as num).toDouble();
          final lng = (c[1] as num).toDouble();
          return LatLng(lat, lng);
        }).toList();

        if (points.length >= 3) {
          list.add({
            'nama': r['nama_lahan'] ?? 'Lahan',
            'petani': r['petani_nama'] ?? 'Petani',
            'luas': r['luas_ha'] ?? 0.0,
            'komoditas': r['komoditas'] ?? 'Padi',
            'points': points,
          });
        }
      }
      if (mounted) {
        setState(() => _neighborPolygons = list);
      }
    } catch (_) {}
  }

  void _confirmResetSurvey(SurveyNotifier notifier) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.danger),
            SizedBox(width: 8),
            Text('Reset Poligon Peta', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: const Text(
          'Apakah Anda yakin ingin menghapus seluruh titik patok yang sudah diukur? Tindakan ini akan mengosongkan gambar sawah saat ini.',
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
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Titik patok berhasil direset bersih.'),
                  backgroundColor: AppColors.primaryDark,
                ),
              );
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white),
            child: const Text('Hapus & Reset'),
          ),
        ],
      ),
    );
  }

  void _showFertilizerCalculator(double luasHa) {
    // Standar Rekomendasi Pemupukan Padi BPP Lembeyan per 1 Hektar:
    // Urea: 250 kg/Ha
    // NPK Phonska: 300 kg/Ha
    // Pupuk Organik: 500 kg/Ha
    // Kebutuhan Benih: 25 kg/Ha
    final double urea = luasHa * 250;
    final double npk = luasHa * 300;
    final double organik = luasHa * 500;
    final double benih = luasHa * 25;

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
                  decoration: BoxDecoration(color: AppColors.primarySurface, shape: BoxShape.circle),
                  child: const Icon(Icons.calculate, color: AppColors.primary, size: 22),
                ),
                const SizedBox(width: 10),
                const Text(
                  'Kalkulator Dosis Pupuk Otomatis',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textMain),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Rekomendasi Berimbang BPP Lembeyan untuk Luas Sawah: ${luasHa.toStringAsFixed(2)} Ha (${(luasHa * 10000).toStringAsFixed(0)} m²)',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const Divider(height: 24),

            _buildCalcRow('🌾 Kebutuhan Benih', '${benih.toStringAsFixed(1)} kg', 'Standar Rekomendasi MT Lembeyan'),
            _buildCalcRow('🌿 Pupuk Urea (Subsidi)', '${urea.toStringAsFixed(0)} kg', 'Aplikasi 2 tahap (fase vegetatif)'),
            _buildCalcRow('🌾 Pupuk NPK Phonska', '${npk.toStringAsFixed(0)} kg', 'Formula 15-10-12'),
            _buildCalcRow('🍂 Pupuk Organik / Kompos', '${organik.toStringAsFixed(0)} kg', 'Sebagai pembenah struktur tanah sawah'),

            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                child: const Text('Tutup Kalkulator', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalcRow(String label, String value, String sub) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textMain)),
                Text(sub, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primarySurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.primaryBorder),
            ),
            child: Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
          ),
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
            const Text('Pilih Lapisan Peta GIS', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.satellite_alt, color: AppColors.primary),
              title: const Text('Satelit Resolusi Tinggi (Esri World Imagery)'),
              subtitle: const Text('Detail pematang dan batas sawah riil'),
              trailing: _currentLayer == MapLayerType.esriSatellite ? const Icon(Icons.check, color: AppColors.primary) : null,
              onTap: () {
                setState(() => _currentLayer = MapLayerType.esriSatellite);
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: const Icon(Icons.map, color: AppColors.primary),
              title: const Text('Peta Jalan & Batas Desa (OpenStreetMap)'),
              subtitle: const Text('Tampilan peta vektor nama jalan dan desa'),
              trailing: _currentLayer == MapLayerType.openStreetMap ? const Icon(Icons.check, color: AppColors.primary) : null,
              onTap: () {
                setState(() => _currentLayer = MapLayerType.openStreetMap);
                Navigator.pop(ctx);
              },
            ),
            const Divider(),
            SwitchListTile(
              title: const Text('Tampilkan Lahan Sawah Terdaftar'),
              subtitle: const Text('Menampilkan batas poligon tetangga di sekitar'),
              value: _showNeighborLahan,
              activeColor: AppColors.primary,
              onChanged: (val) {
                setState(() => _showNeighborLahan = val);
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final survey = ref.watch(surveyProvider);
    final surveyNotifier = ref.read(surveyProvider.notifier);

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pemetaan Sawah (GIS Satelit)',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              'BPP Kec. Lembeyan • Esri World Imagery',
              style: TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          // Tombol Reset Patok
          IconButton(
            icon: const Icon(Icons.delete_sweep, color: Colors.white),
            tooltip: 'Reset / Hapus Semua Titik Patok',
            onPressed: survey.points.isEmpty ? null : () => _confirmResetSurvey(surveyNotifier),
          ),
          // Tombol Layer
          IconButton(
            icon: const Icon(Icons.layers_outlined, color: Colors.white),
            tooltip: 'Pilih Layer Peta',
            onPressed: _showLayerSelector,
          ),
          // Tombol GPS
          IconButton(
            icon: const Icon(Icons.my_location, color: Colors.white),
            tooltip: 'Pusatkan GPS Saya',
            onPressed: _initGps,
          ),
        ],
      ),
      body: Stack(
        children: [
          // 1. Peta GIS (Esri Satelit atau OSM)
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _centerLembeyan,
              initialZoom: 16.0,
              onTap: (tapPosition, point) {
                if (survey.isTapMode) {
                  surveyNotifier.addPoint(point);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: _currentLayer == MapLayerType.esriSatellite
                    ? ApiEndpoints.esriSatelliteUrl
                    : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.bpplembeyan.pertanian_mobile',
                maxZoom: 19,
              ),

              // Poligon Lahan Tetangga yang sudah terdaftar
              if (_showNeighborLahan && _neighborPolygons.isNotEmpty)
                PolygonLayer(
                  polygons: _neighborPolygons.map((n) {
                    return Polygon(
                      points: n['points'] as List<LatLng>,
                      color: const Color(0xFF0284C7).withOpacity(0.25),
                      borderColor: const Color(0xFF0284C7),
                      borderStrokeWidth: 2.0,
                      isFilled: true,
                    );
                  }).toList(),
                ),

              // Poligon Sawah Hasil Ukur Aktif
              if (survey.points.length >= 3)
                PolygonLayer(
                  polygons: [
                    Polygon(
                      points: survey.points,
                      color: AppColors.primary.withOpacity(0.38),
                      borderColor: AppColors.primaryLight,
                      borderStrokeWidth: 3.5,
                      isFilled: true,
                    ),
                  ],
                ),

              // Garis batas antar patok
              if (survey.points.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: survey.points,
                      color: AppColors.primaryLight,
                      strokeWidth: 3.0,
                    ),
                  ],
                ),

              // Marker titik patok
              MarkerLayer(
                markers: [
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
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),

                  // Marker posisi GPS pengguna
                  if (_currentGpsPos != null)
                    Marker(
                      point: _currentGpsPos!,
                      width: 32,
                      height: 32,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.accentBlue.withOpacity(0.9),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [
                            BoxShadow(color: Colors.black26, blurRadius: 4),
                          ],
                        ),
                        child: const Icon(Icons.person, color: Colors.white, size: 18),
                      ),
                    ),
                ],
              ),
            ],
          ),

          // 2. Info Card Luas Sawah & Tombol Kalkulator Pupuk
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.96),
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [
                  BoxShadow(color: Colors.black12, blurRadius: 8, offset: Offset(0, 3)),
                ],
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${survey.liveLuasHa} Ha (${survey.liveLuasM2.toStringAsFixed(0)} m²)',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${survey.points.length} Titik Patok • Keliling: ${survey.livePerimeterMeters} m${_gpsAccuracy > 0 ? " • Akurasi: ±${_gpsAccuracy.toStringAsFixed(0)}m" : ""}',
                          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  if (survey.points.length >= 3)
                    InkWell(
                      onTap: () => _showFertilizerCalculator(survey.liveLuasHa),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.primarySurface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.primaryBorder),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.calculate_outlined, size: 16, color: AppColors.primaryDark),
                            SizedBox(width: 4),
                            Text('Dosis Pupuk', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 3. Tombol Aksi Bawah (Undo, Rekam GPS, Simpan Petak, Reset Cepat)
          Positioned(
            bottom: 16,
            left: 16,
            right: 16,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Tombol Reset Poligon Cepat
                    if (survey.points.isNotEmpty)
                      FloatingActionButton.extended(
                        heroTag: 'clear_all',
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.danger,
                        onPressed: () => _confirmResetSurvey(surveyNotifier),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Reset', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      )
                    else
                      const SizedBox(),

                    Row(
                      children: [
                        if (survey.points.isNotEmpty)
                          FloatingActionButton.small(
                            heroTag: 'undo',
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.danger,
                            onPressed: () => surveyNotifier.undoLastPoint(),
                            child: const Icon(Icons.undo),
                          ),
                        const SizedBox(width: 8),
                        FloatingActionButton.small(
                          heroTag: 'gps_add',
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          onPressed: () {
                            if (_currentGpsPos != null) {
                              surveyNotifier.addPoint(_currentGpsPos!);
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Menunggu sinyal GPS lokasi...')),
                              );
                            }
                          },
                          child: const Icon(Icons.add_location_alt),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: survey.points.length < 3
                        ? null
                        : () => _showSaveBottomSheet(context, survey),
                    icon: const Icon(Icons.save),
                    label: Text(
                      survey.points.length < 3
                          ? 'Tambah ${3 - survey.points.length} Patok Lagi'
                          : 'Simpan Petak & Batas Sempadan',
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

    String? selectedPetaniId = farmers.isNotEmpty ? farmers.first['id']?.toString() : null;
    bool isSaving = false;

    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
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
                const Text(
                  'Simpan Petak Sawah Hasil Ukur',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                Text(
                  'Hasil: ${survey.liveLuasHa} Ha (${survey.liveLuasM2.toStringAsFixed(0)} m²)',
                  style: const TextStyle(fontSize: 12, color: AppColors.primaryDark, fontWeight: FontWeight.bold),
                ),
                const Divider(height: 24),

                if (farmers.isNotEmpty) ...[
                  DropdownButtonFormField<String>(
                    value: selectedPetaniId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pemilik Lahan (Data Real Neon) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: farmers
                        .take(200)
                        .map((f) => DropdownMenuItem(
                              value: f['id']?.toString(),
                              child: Text(
                                '${f['nama']} (${f['nik']})',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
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
                  value: selectedKomoditas,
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

                const Text(
                  'Batas Sempadan Fisik Lahan (Surat Ukur / Pipil):',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textMain),
                ),
                const SizedBox(height: 8),

                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: utaraController,
                        decoration: const InputDecoration(
                          labelText: 'Batas Utara',
                          hintText: 'Contoh: Jalan / Irigasi',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: timurController,
                        decoration: const InputDecoration(
                          labelText: 'Batas Timur',
                          hintText: 'Nama pemilik/batas',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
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
                        decoration: const InputDecoration(
                          labelText: 'Batas Selatan',
                          hintText: 'Nama pemilik/batas',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: baratController,
                        decoration: const InputDecoration(
                          labelText: 'Batas Barat',
                          hintText: 'Nama pemilik/batas',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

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
                            if (namaLahan.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Nama petak / blok hamparan wajib diisi!'),
                                  backgroundColor: AppColors.danger,
                                ),
                              );
                              return;
                            }
                            if (selectedPetaniId == null || selectedPetaniId!.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Pilih pemilik lahan terlebih dahulu (sinkronkan data petani).'),
                                  backgroundColor: AppColors.danger,
                                ),
                              );
                              return;
                            }

                            setSheetState(() => isSaving = true);

                            final selectedFarmer = farmers.firstWhere(
                              (f) => f['id']?.toString() == selectedPetaniId,
                              orElse: () => {'id': selectedPetaniId, 'nama': 'Petani', 'poktan_nama': '-'},
                            );
                            final coords = survey.points.map((p) => [p.latitude, p.longitude]).toList();
                            final clientSubId = 'mob-${DateTime.now().millisecondsSinceEpoch}';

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
                              'client_submission_id': clientSubId,
                              'sync_status': 'PENDING',
                              'recorded_at': DateTime.now().toIso8601String(),
                            });

                            // Coba langsung kirim ke Neon jika sinyal internet tersedia
                            final syncRes = await SyncService.instance.syncAll();
                            await _loadNeighborLahan();

                            if (context.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    syncRes.uploadedSurveys > 0
                                        ? 'Petak sawah berhasil disimpan & langsung tersinkron ke Neon PostgreSQL!'
                                        : 'Petak sawah tersimpan aman di antrean offline. Akan terkirim otomatis saat sinyal stabil.',
                                  ),
                                  backgroundColor: AppColors.primary,
                                ),
                              );
                              ref.read(surveyProvider.notifier).resetSurvey();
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
