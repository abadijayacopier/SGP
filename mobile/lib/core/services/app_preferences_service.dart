import 'package:shared_preferences/shared_preferences.dart';

/// Preferensi Pengaturan Aplikasi (Layer Peta GIS, Label Pemilik, Notifikasi Peringatan Dini, dsb.)
class AppPreferencesService {
  static final AppPreferencesService instance = AppPreferencesService._();
  AppPreferencesService._();

  static const String _keyDefaultMapLayer = 'pref_default_map_layer';
  static const String _keyShowOwnerLabels = 'pref_show_owner_labels';
  static const String _keyNotificationsEnabled = 'pref_notifications_enabled';

  String _defaultMapLayer = 'google_hybrid'; // google_hybrid | esri_satellite | osm
  bool _showOwnerLabels = true;
  bool _notificationsEnabled = true;

  String get defaultMapLayer => _defaultMapLayer;
  bool get showOwnerLabels => _showOwnerLabels;
  bool get notificationsEnabled => _notificationsEnabled;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _defaultMapLayer = prefs.getString(_keyDefaultMapLayer) ?? 'google_hybrid';
    _showOwnerLabels = prefs.getBool(_keyShowOwnerLabels) ?? true;
    _notificationsEnabled = prefs.getBool(_keyNotificationsEnabled) ?? true;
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

  Future<void> setNotificationsEnabled(bool enabled) async {
    _notificationsEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyNotificationsEnabled, enabled);
  }
}
