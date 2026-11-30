import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// Database SQLite Lokal untuk Cache Data Real Neon PostgreSQL & Antrean Survei Offline di Sawah
/// TANPA DATA DUMMY / SEED PALSU — 100% hanya berisi hasil sinkronisasi Neon & input lapangan nyata.
class AppDatabase {
  static final AppDatabase instance = AppDatabase._init();
  static Database? _database;

  AppDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('pertanian_lembeyan.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 5,
      onCreate: _createDB,
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS cached_lahan (
              id TEXT PRIMARY KEY,
              kode_lahan TEXT,
              nama_lahan TEXT NOT NULL,
              petani_nama TEXT NOT NULL,
              desa TEXT NOT NULL,
              komoditas TEXT NOT NULL,
              luas_ha REAL NOT NULL,
              coordinates_json TEXT NOT NULL,
              detail_json TEXT
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.delete('cached_petani', where: "id LIKE 'petani-%'");
          await db.delete('cached_lahan', where: "id IN ('lahan-1', 'lahan-2', 'lahan-3')");
        }
        if (oldVersion < 4) {
          try {
            await db.execute('ALTER TABLE cached_lahan ADD COLUMN detail_json TEXT');
          } catch (_) {
            // Kolom sudah ada
          }
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS cached_jadwal_tanam (
              petani_key TEXT PRIMARY KEY,
              payload_json TEXT NOT NULL,
              updated_at TEXT NOT NULL
            )
          ''');
        }
      },
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE offline_surveys (
        id TEXT PRIMARY KEY,
        nama_lahan TEXT NOT NULL,
        petani_id TEXT NOT NULL,
        petani_nama TEXT NOT NULL,
        poktan_nama TEXT,
        komoditas TEXT NOT NULL,
        coordinates_json TEXT NOT NULL,
        luas_ha REAL NOT NULL,
        luas_m2 REAL NOT NULL,
        nomor_pipil TEXT,
        status_kepemilikan TEXT,
        status_irigasi TEXT,
        batas_utara TEXT,
        batas_selatan TEXT,
        batas_timur TEXT,
        batas_barat TEXT,
        client_submission_id TEXT,
        foto_lahan_path TEXT,
        sync_status TEXT DEFAULT 'PENDING',
        sync_error TEXT,
        recorded_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_petani (
        id TEXT PRIMARY KEY,
        nik TEXT NOT NULL,
        nama TEXT NOT NULL,
        desa TEXT NOT NULL,
        poktan_id TEXT NOT NULL,
        poktan_nama TEXT NOT NULL,
        luas_lahan REAL DEFAULT 0.0
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_lahan (
        id TEXT PRIMARY KEY,
        kode_lahan TEXT,
        nama_lahan TEXT NOT NULL,
        petani_nama TEXT NOT NULL,
        desa TEXT NOT NULL,
        komoditas TEXT NOT NULL,
        luas_ha REAL NOT NULL,
        coordinates_json TEXT NOT NULL,
        detail_json TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE cached_jadwal_tanam (
        petani_key TEXT PRIMARY KEY,
        payload_json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
    }
  }
}
