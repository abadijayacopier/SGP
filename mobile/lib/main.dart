import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'core/database/app_database.dart';
import 'core/services/server_config_service.dart';
import 'core/services/auth_session_service.dart';
import 'core/services/app_preferences_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inisialisasi Konfigurasi Server, Preferensi, Database SQLite Lokal & Sesi Auth
  await ServerConfigService.instance.init();
  await AppPreferencesService.instance.init();
  await AppDatabase.instance.database;
  await AuthSessionService.instance.init();

  runApp(
    const ProviderScope(
      child: PertanianApp(),
    ),
  );
}
