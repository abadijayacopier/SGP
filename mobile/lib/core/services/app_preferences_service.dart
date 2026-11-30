import 'package:shared_preferences/shared_preferences.dart';

/// Preferensi Pengaturan Aplikasi (Layer Peta GIS, Label Pemilik, dsb.)
class AppPreferencesService {
  static final AppPreferencesService instance = AppPreferencesService._();
  AppPreferencesService._();

  static const String _keyDefaultMapLayer = 'pref_default_map_layer';
  static const String _keyShowOwnerLabels = 'pref_show_owner_labels';

  String _defaultMapLayer = 'google_hybrid'; // google_hybrid | esri_satellite | osm
  bool _showOwnerLabels = true;

  String get defaultMapLayer => _defaultMapLayer;
  bool get showOwnerLabels => _showOwnerLabels;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _defaultMapLayer = prefs.getString(_keyDefaultMapLayer) ?? 'google_hybrid';
    _showOwnerLabels = prefs.getBool(_keyShowOwnerLabels) ?? true;
  }

  Future<void> setDefaultMapLayer(String layer) async {
    _defaultMapLayer = layer;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDefaultMapLayer, layer);
  }

  Future<void> setShowOwnerLabels(bool show) async {
    _showOwnerLabels = show;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyShowOwnerLabels, show);
  }
}
