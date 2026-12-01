import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class BluetoothPrinterDevice {
  final String name;
  final String address;
  final int type;

  const BluetoothPrinterDevice({
    required this.name,
    required this.address,
    this.type = 0,
  });

  factory BluetoothPrinterDevice.fromMap(Map<dynamic, dynamic> map) {
    return BluetoothPrinterDevice(
      name: (map['name']?.toString().trim().isNotEmpty == true)
          ? map['name'].toString().trim()
          : 'Perangkat Bluetooth',
      address: map['address']?.toString().trim() ?? '',
      type: (map['type'] as num?)?.toInt() ?? 0,
    );
  }
}

class BluetoothStatusInfo {
  final bool supported;
  final bool enabled;
  final bool hasPermission;

  const BluetoothStatusInfo({
    required this.supported,
    required this.enabled,
    required this.hasPermission,
  });
}

/// Layanan Printer Thermal Bluetooth (ESC/POS 58mm & 80mm) via Native Android SPP MethodChannel
class BluetoothPrinterService {
  static final BluetoothPrinterService instance = BluetoothPrinterService._();
  BluetoothPrinterService._();

  static const MethodChannel _channel = MethodChannel('com.bpplembeyan.pertanian_mobile/printer');

  static const String _keyPrinterName = 'bt_printer_name';
  static const String _keyPrinterAddress = 'bt_printer_address';
  static const String _keyPaperWidth = 'bt_printer_paper_width';

  bool _loaded = false;
  String? _savedName;
  String? _savedAddress;
  int _paperWidthMm = 58; // 58mm (32 kolom) atau 80mm (48 kolom)

  String? get savedName => _savedName;
  String? get savedAddress => _savedAddress;
  int get paperWidthMm => _paperWidthMm;
  int get charsPerLine => _paperWidthMm == 80 ? 48 : 32;
  bool get hasSavedPrinter => _savedAddress != null && _savedAddress!.isNotEmpty;

  String get savedSummary {
    if (!hasSavedPrinter) return 'Belum diatur — Ketuk untuk menghubungkan';
    return '${_savedName ?? _savedAddress} (${_paperWidthMm}mm)';
  }

  Future<void> ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _savedName = prefs.getString(_keyPrinterName);
    _savedAddress = prefs.getString(_keyPrinterAddress);
    _paperWidthMm = prefs.getInt(_keyPaperWidth) ?? 58;
    _loaded = true;
  }

  Future<void> savePrinter(BluetoothPrinterDevice device) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPrinterName, device.name);
    await prefs.setString(_keyPrinterAddress, device.address);
    _savedName = device.name;
    _savedAddress = device.address;
    _loaded = true;
  }

  Future<void> clearSavedPrinter() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyPrinterName);
    await prefs.remove(_keyPrinterAddress);
    _savedName = null;
    _savedAddress = null;
    _loaded = true;
  }

  Future<void> setPaperWidth(int widthMm) async {
    final valid = widthMm == 80 ? 80 : 58;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyPaperWidth, valid);
    _paperWidthMm = valid;
    _loaded = true;
  }

  Future<bool> requestPermissions() async {
    try {
      final res = await _channel.invokeMethod<bool>('requestPermissions');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<BluetoothStatusInfo> getStatus() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('getBluetoothStatus');
      return BluetoothStatusInfo(
        supported: raw?['supported'] == true,
        enabled: raw?['enabled'] == true,
        hasPermission: raw?['hasPermission'] == true,
      );
    } catch (_) {
      return const BluetoothStatusInfo(supported: false, enabled: false, hasPermission: false);
    }
  }

  Future<List<BluetoothPrinterDevice>> getBondedDevices() async {
    final raw = await _channel.invokeMethod<List<dynamic>>('getBondedDevices');
    if (raw == null) return [];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(BluetoothPrinterDevice.fromMap)
        .where((d) => d.address.isNotEmpty)
        .toList();
  }

  Future<void> openBluetoothSettings() async {
    try {
      await _channel.invokeMethod('openBluetoothSettings');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> printRawBytes(Uint8List bytes, {String? overrideAddress}) async {
    await ensureLoaded();
    final targetAddress = (overrideAddress != null && overrideAddress.isNotEmpty)
        ? overrideAddress
        : _savedAddress;

    if (targetAddress == null || targetAddress.isEmpty) {
      return {
        'success': false,
        'needsSetup': true,
        'message': 'Printer Bluetooth belum dipilih. Atur terlebih dahulu di Pengaturan > Printer Bluetooth.',
      };
    }

    try {
      final granted = await requestPermissions();
      if (!granted) {
        return {
          'success': false,
          'message': 'Izin Bluetooth ditolak. Izinkan akses Perangkat Terdekat (Bluetooth) pada aplikasi ini.',
        };
      }
      await _channel.invokeMethod('printBytes', {
        'address': targetAddress,
        'bytes': bytes,
      });
      return {'success': true, 'message': 'Struk berhasil dikirim ke printer thermal!'};
    } on PlatformException catch (e) {
      return {
        'success': false,
        'message': e.message ?? 'Gagal mencetak ke printer Bluetooth. Pastikan printer menyala & dekat HP.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': 'Gagal mencetak: $e',
      };
    }
  }

  /// Cetak struk uji coba untuk memastikan koneksi printer thermal lancar
  Future<Map<String, dynamic>> printTestReceipt({BluetoothPrinterDevice? device}) async {
    await ensureLoaded();
    final b = _EscPosBuilder(charsPerLine);
    final now = DateTime.now();
    final tgl =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    b
      ..init()
      ..alignCenter()
      ..bold(true)
      ..doubleHeight(true)
      ..line('BPP KEC. LEMBEYAN')
      ..doubleHeight(false)
      ..line('SISTEM INFORMASI PERTANIAN')
      ..bold(false)
      ..line('Kabupaten Magetan - Jawa Timur')
      ..divider('=')
      ..bold(true)
      ..line('TES CETAK PRINTER THERMAL')
      ..bold(false)
      ..divider('-')
      ..alignLeft()
      ..row('Printer', device?.name ?? _savedName ?? '-')
      ..row('Alamat MAC', device?.address ?? _savedAddress ?? '-')
      ..row('Kertas', '${_paperWidthMm}mm ($charsPerLine kolom)')
      ..row('Waktu Uji', tgl)
      ..divider('-')
      ..alignCenter()
      ..bold(true)
      ..line('KONEKSI BERHASIL!')
      ..bold(false)
      ..line('Printer siap mencetak Nota')
      ..line('Penebusan Pupuk Subsidi e-RDKK')
      ..divider('=')
      ..line('bpplembeyan.vercel.app')
      ..feed(4)
      ..cut();

    return printRawBytes(b.build(), overrideAddress: device?.address);
  }

  /// Cetak Nota Resmi Penebusan Pupuk Bersubsidi e-RDKK
  Future<Map<String, dynamic>> printNotaPenebusan({
    required String nomorNota,
    required String tanggal,
    required String namaKios,
    required String petugasKios,
    required String namaPetani,
    required String nikPetani,
    String? desaPoktan,
    String? pengurusPoktan,
    required double ureaKg,
    required double npkKg,
    required double organikKg,
    required double totalBiayaRp,
    String? catatan,
  }) async {
    await ensureLoaded();
    final b = _EscPosBuilder(charsPerLine);

    String fmtRp(double val) {
      final rounded = val.round().toString();
      final reg = RegExp(r'\B(?=(\d{3})+(?!\d))');
      return 'Rp ${rounded.replaceAll(reg, '.')}';
    }

    b
      ..init()
      ..alignCenter()
      ..bold(true)
      ..doubleHeight(true)
      ..line('BPP KEC. LEMBEYAN')
      ..doubleHeight(false)
      ..line('NOTA PENEBUSAN PUPUK SUBSIDI')
      ..bold(false)
      ..line('Dinas TPHP Kab. Magetan')
      ..divider('=')
      ..alignLeft()
      ..row('No. Nota', nomorNota)
      ..row('Tanggal', tanggal)
      ..row('Kios KPL', namaKios)
      ..row('Petugas', petugasKios)
      ..divider('-')
      ..bold(true)
      ..line('DATA PETANI PENERIMA')
      ..bold(false)
      ..row('Nama', namaPetani)
      ..row('NIK', nikPetani);

    if (desaPoktan != null && desaPoktan.trim().isNotEmpty) {
      b.row('Desa/Poktan', desaPoktan.trim());
    }

    b
      ..divider('-')
      ..bold(true)
      ..line('RINCIAN PUPUK DITEBUS (HET)')
      ..bold(false);

    if (ureaKg > 0) {
      b
        ..line('Pupuk Urea Bersubsidi')
        ..row('  ${ureaKg.toStringAsFixed(0)} kg x Rp 2.250', fmtRp(ureaKg * 2250));
    }
    if (npkKg > 0) {
      b
        ..line('NPK Phonska Bersubsidi')
        ..row('  ${npkKg.toStringAsFixed(0)} kg x Rp 2.300', fmtRp(npkKg * 2300));
    }
    if (organikKg > 0) {
      b
        ..line('Pupuk Organik Petroganik')
        ..row('  ${organikKg.toStringAsFixed(0)} kg x Rp 800', fmtRp(organikKg * 800));
    }

    b
      ..divider('=')
      ..bold(true)
      ..row('TOTAL BAYAR', fmtRp(totalBiayaRp))
      ..bold(false)
      ..row('Status', 'SELESAI / TERVERIFIKASI');

    if (pengurusPoktan != null && pengurusPoktan.trim().isNotEmpty) {
      b.row('Poktan', pengurusPoktan.trim());
    }
    if (catatan != null && catatan.trim().isNotEmpty) {
      b
        ..divider('-')
        ..line('Cat: ${catatan.trim()}');
    }

    b
      ..divider('-')
      ..alignCenter()
      ..line('Verifikasi Foto KTP & Penerima')
      ..line('Tercatat Real-Time di e-RDKK')
      ..line('')
      ..line('Terima Kasih - SGP Lembeyan')
      ..line('bpplembeyan.vercel.app')
      ..feed(4)
      ..cut();

    return printRawBytes(b.build());
  }

  /// Cetak kuitansi Pencairan atau Angsuran PUAP Gapoktan (58mm / 80mm)
  Future<Map<String, dynamic>> printKuitansiPuap({
    required String judul,
    required String namaGapoktan,
    required String desa,
    required List<MapEntry<String, String>> rincian,
    required String totalLabel,
    required String totalValue,
    String? catatan,
  }) async {
    await ensureLoaded();
    final b = _EscPosBuilder(charsPerLine);

    b
      ..init()
      ..alignCenter()
      ..bold(true)
      ..doubleHeight(true)
      ..line(namaGapoktan.toUpperCase())
      ..doubleHeight(false)
      ..line(judul.toUpperCase())
      ..bold(false)
      ..line('Desa $desa - Kec. Lembeyan')
      ..divider('=')
      ..alignLeft();

    for (final item in rincian) {
      b.row(item.key, item.value);
    }

    b
      ..divider('=')
      ..bold(true)
      ..row(totalLabel, totalValue)
      ..bold(false);

    if (catatan != null && catatan.trim().isNotEmpty) {
      b
        ..divider('-')
        ..line('Cat: ${catatan.trim()}');
    }

    b
      ..divider('-')
      ..alignCenter()
      ..line('Dana Bergulir PUAP / LKM-A')
      ..line('Tercatat Real-Time SGP Lembeyan')
      ..line('')
      ..line('Penerima          Bendahara')
      ..line('')
      ..line('(________)        (________)')
      ..feed(4)
      ..cut();

    return printRawBytes(b.build());
  }
}

class _EscPosBuilder {
  final int maxCols;
  final List<int> _buffer = [];

  _EscPosBuilder(this.maxCols);

  void init() {
    _buffer.addAll([0x1B, 0x40]); // ESC @
  }

  void alignLeft() => _buffer.addAll([0x1B, 0x61, 0x00]);
  void alignCenter() => _buffer.addAll([0x1B, 0x61, 0x01]);
  void alignRight() => _buffer.addAll([0x1B, 0x61, 0x02]);

  void bold(bool on) => _buffer.addAll([0x1B, 0x45, on ? 0x01 : 0x00]);
  void doubleHeight(bool on) => _buffer.addAll([0x1D, 0x21, on ? 0x01 : 0x00]);

  String _sanitize(String input) {
    return input
        .replaceAll('•', '-')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'[^\x20-\x7E]'), ' ');
  }

  void line(String text) {
    final clean = _sanitize(text);
    // Bungkus baris panjang agar rapi pada kertas 58mm / 80mm
    if (clean.length <= maxCols) {
      _buffer.addAll(latin1.encode('$clean\n'));
      return;
    }
    int start = 0;
    while (start < clean.length) {
      final end = (start + maxCols < clean.length) ? start + maxCols : clean.length;
      _buffer.addAll(latin1.encode('${clean.substring(start, end)}\n'));
      start = end;
    }
  }

  void row(String left, String right) {
    final l = _sanitize(left);
    final r = _sanitize(right);
    if (l.length + r.length + 1 <= maxCols) {
      final spaces = maxCols - l.length - r.length;
      _buffer.addAll(latin1.encode('$l${' ' * spaces}$r\n'));
    } else {
      final maxLeft = (maxCols - r.length - 1).clamp(6, maxCols);
      final trimmedLeft = l.length > maxLeft ? l.substring(0, maxLeft) : l;
      final spaces = (maxCols - trimmedLeft.length - r.length).clamp(1, maxCols);
      _buffer.addAll(latin1.encode('$trimmedLeft${' ' * spaces}$r\n'));
    }
  }

  void divider([String ch = '-']) {
    _buffer.addAll(latin1.encode('${ch * maxCols}\n'));
  }

  void feed(int lines) {
    _buffer.addAll([0x1B, 0x64, lines.clamp(1, 8)]);
  }

  void cut() {
    _buffer.addAll([0x1D, 0x56, 0x42, 0x00]);
  }

  Uint8List build() => Uint8List.fromList(_buffer);
}
