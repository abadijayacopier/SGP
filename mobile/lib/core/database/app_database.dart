import 'dart:async';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// Database SQLite Lokal untuk Penyimpanan Offline di Sawah
class AppDatabase {
  static final AppDatabase instance = AppDatabase._init();
  static Database? _database;

  AppDatabase._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('pertanian_lembeyan.db');
    await _seedIfEmpty(_database!);
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 2,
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
              coordinates_json TEXT NOT NULL
            )
          ''');
        }
      },
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // Tabel 1: Antrean Survei Lapangan Offline (Petak Sawah & Batas Sempadan)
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

    // Tabel 2: Cache Petani & Poktan agar bisa dipilih saat offline di sawah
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

    // Tabel 3: Poligon Lahan Terdaftar di Sekitar Sawah
    await db.execute('''
      CREATE TABLE cached_lahan (
        id TEXT PRIMARY KEY,
        kode_lahan TEXT,
        nama_lahan TEXT NOT NULL,
        petani_nama TEXT NOT NULL,
        desa TEXT NOT NULL,
        komoditas TEXT NOT NULL,
        luas_ha REAL NOT NULL,
        coordinates_json TEXT NOT NULL
      )
    ''');
  }

  Future<void> _seedIfEmpty(Database db) async {
    try {
      final petaniCount = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM cached_petani')
      ) ?? 0;

      if (petaniCount == 0) {
        final batch = db.batch();
        final seedPetani = [
          {
            'id': 'petani-supriyanto',
            'nik': '3520033010900002',
            'nama': 'SUPRIYANTO',
            'desa': 'Kediren',
            'poktan_id': 'poktan-1',
            'poktan_nama': 'Poktan Sri Mulyo',
            'luas_lahan': 1.85,
          },
          {
            'id': 'petani-1',
            'nik': '3509012304750001',
            'nama': 'Sukirno',
            'desa': 'Kediren',
            'poktan_id': 'poktan-1',
            'poktan_nama': 'Poktan Tani Makmur I',
            'luas_lahan': 2.30,
          },
          {
            'id': 'petani-2',
            'nik': '3509011208720002',
            'nama': 'Kasdi Mulyono',
            'desa': 'Kediren',
            'poktan_id': 'poktan-1',
            'poktan_nama': 'Poktan Tani Makmur I',
            'luas_lahan': 1.20,
          },
          {
            'id': 'petani-3',
            'nik': '3509011905810003',
            'nama': 'Slamet Raharjo',
            'desa': 'Tapen',
            'poktan_id': 'poktan-3',
            'poktan_nama': 'Poktan Karya Bersama',
            'luas_lahan': 1.75,
          },
          {
            'id': 'petani-4',
            'nik': '3520031405820004',
            'nama': 'Kusmanto',
            'desa': 'Pupus',
            'poktan_id': 'poktan-4',
            'poktan_nama': 'Poktan Margo Rukun',
            'luas_lahan': 1.50,
          },
          {
            'id': 'petani-5',
            'nik': '3520032208850005',
            'nama': 'Sugeng Hariyadi',
            'desa': 'Lembeyan Kulon',
            'poktan_id': 'poktan-5',
            'poktan_nama': 'Poktan Tani Subur',
            'luas_lahan': 1.90,
          },
          {
            'id': 'petani-6',
            'nik': '3520030501780006',
            'nama': 'Bambang Sudarsono',
            'desa': 'Lembeyan Wetan',
            'poktan_id': 'poktan-6',
            'poktan_nama': 'Poktan Makmur Sentosa',
            'luas_lahan': 2.10,
          },
          {
            'id': 'petani-7',
            'nik': '3520031809800007',
            'nama': 'Mohammad Toha',
            'desa': 'Tapen',
            'poktan_id': 'poktan-3',
            'poktan_nama': 'Poktan Karya Bersama',
            'luas_lahan': 2.00,
          },
          {
            'id': 'petani-8',
            'nik': '3520031011680008',
            'nama': 'Drs. Suwandi',
            'desa': 'Tunggur',
            'poktan_id': 'poktan-2',
            'poktan_nama': 'Poktan Sumber Rejeki II',
            'luas_lahan': 2.40,
          },
          {
            'id': 'petani-9',
            'nik': '3520030206650009',
            'nama': 'H. Suparman',
            'desa': 'Kediren',
            'poktan_id': 'poktan-1',
            'poktan_nama': 'Poktan Tani Makmur I',
            'luas_lahan': 3.10,
          },
        ];

        for (final p in seedPetani) {
          batch.insert('cached_petani', p, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        // Seed Lahan Tetangga di Lembeyan untuk ditampilkan di Peta Satelit
        final seedLahan = [
          {
            'id': 'lahan-1',
            'kode_lahan': 'LMB-KDR-001',
            'nama_lahan': 'Sawah Blok Krajan 1',
            'petani_nama': 'Sukirno',
            'desa': 'Kediren',
            'komoditas': 'Padi Ciherang',
            'luas_ha': 0.85,
            'coordinates_json': '[[-7.7210, 111.3695], [-7.7208, 111.3710], [-7.7225, 111.3712], [-7.7223, 111.3698]]',
          },
          {
            'id': 'lahan-2',
            'kode_lahan': 'LMB-KDR-002',
            'nama_lahan': 'Petak Sawah Sri Mulyo',
            'petani_nama': 'SUPRIYANTO',
            'desa': 'Kediren',
            'komoditas': 'Padi Inpari 32',
            'luas_ha': 1.12,
            'coordinates_json': '[[-7.7230, 111.3700], [-7.7228, 111.3720], [-7.7245, 111.3722], [-7.7243, 111.3702]]',
          },
          {
            'id': 'lahan-3',
            'kode_lahan': 'LMB-TPN-003',
            'nama_lahan': 'Sawah Irigasi Tapen Timur',
            'petani_nama': 'Slamet Raharjo',
            'desa': 'Tapen',
            'komoditas': 'Jagung Hibrida',
            'luas_ha': 0.95,
            'coordinates_json': '[[-7.7250, 111.3730], [-7.7248, 111.3745], [-7.7262, 111.3748], [-7.7260, 111.3732]]',
          },
        ];

        for (final l in seedLahan) {
          batch.insert('cached_lahan', l, conflictAlgorithm: ConflictAlgorithm.replace);
        }

        await batch.commit(noResult: true);
      }
    } catch (e) {
      // Ignore seeding errors
    }
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
    }
  }
}
