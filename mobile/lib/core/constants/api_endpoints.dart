class ApiEndpoints {
  // URL Produksi Server Cloud BPP Lembeyan (Vercel & Neon PostgreSQL)
  static const String baseUrl = 'https://bpplembeyan.vercel.app/api';

  // GIS & Lahan
  static const String lahan = '$baseUrl/lahan';

  // Petani & Poktan
  static const String petani = '$baseUrl/petani';
  static const String poktan = '$baseUrl/poktan';

  // Pupuk Subsidi & e-RDKK
  static const String pupukAlokasi = '$baseUrl/pupuk/alokasi';
  static const String pupukPenyaluran = '$baseUrl/pupuk/penyaluran';
  static const String cekKuota = '$baseUrl/cek-kuota';

  // Kios & Kasir Penebusan
  static const String kasirPoktan = '$baseUrl/kasir-poktan';
  static const String distribusi = '$baseUrl/distribusi';

  // Tile Satelit Google Hybrid (Satelit + Nama Tempat, Toko, Jalan hingga Zoom 20)
  static const String googleSatelliteHybridUrl =
      'https://mt1.google.com/vt/lyrs=y&x={x}&y={y}&z={z}';
  // Tile Peta Google Maps Standar (Nama Toko, Masjid, Sekolah, Jalan ala Google Maps)
  static const String googleRoadmapUrl =
      'https://mt1.google.com/vt/lyrs=m&x={x}&y={y}&z={z}';
  // Tile Satelit Esri World Imagery
  static const String esriSatelliteUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
  static const String openStreetMapUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
}
