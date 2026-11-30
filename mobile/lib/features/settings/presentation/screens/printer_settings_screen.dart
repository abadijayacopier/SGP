import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/services/bluetooth_printer_service.dart';

/// Halaman Pengaturan Printer Thermal Bluetooth (ESC/POS 58mm & 80mm)
/// Mendukung printer portable seperti RPP02N, Eppos, Panda, BellaV, MTP-II, VSC, dll.
class PrinterSettingsScreen extends StatefulWidget {
  const PrinterSettingsScreen({super.key});

  @override
  State<PrinterSettingsScreen> createState() => _PrinterSettingsScreenState();
}

class _PrinterSettingsScreenState extends State<PrinterSettingsScreen> with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isPrinting = false;
  BluetoothStatusInfo _status = const BluetoothStatusInfo(
    supported: true,
    enabled: false,
    hasPermission: false,
  );
  List<BluetoothPrinterDevice> _devices = [];
  String? _errorMsg;
  int _paperWidth = 58;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initAndLoad();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Segarkan daftar perangkat otomatis ketika kembali dari Pengaturan Bluetooth HP
    if (state == AppLifecycleState.resumed) {
      _loadDevices(requestPermissionIfNeeded: false);
    }
  }

  Future<void> _initAndLoad() async {
    await BluetoothPrinterService.instance.ensureLoaded();
    if (mounted) {
      setState(() {
        _paperWidth = BluetoothPrinterService.instance.paperWidthMm;
      });
    }
    await _loadDevices(requestPermissionIfNeeded: true);
  }

  Future<void> _loadDevices({required bool requestPermissionIfNeeded}) async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      if (requestPermissionIfNeeded) {
        await BluetoothPrinterService.instance.requestPermissions();
      }
      final st = await BluetoothPrinterService.instance.getStatus();
      List<BluetoothPrinterDevice> bonded = [];
      String? err;

      if (!st.supported) {
        err = 'Perangkat ini tidak memiliki modul Bluetooth.';
      } else if (!st.hasPermission) {
        err = 'Izin Bluetooth belum diaktifkan. Ketuk tombol "Berikan Izin Bluetooth" di bawah.';
      } else if (!st.enabled) {
        err = 'Bluetooth HP masih mati. Aktifkan Bluetooth terlebih dahulu lalu tekan Muat Ulang.';
      } else {
        try {
          bonded = await BluetoothPrinterService.instance.getBondedDevices();
        } on PlatformException catch (e) {
          err = e.message ?? 'Gagal membaca daftar perangkat Bluetooth terpasang.';
        }
      }

      if (mounted) {
        setState(() {
          _status = st;
          _devices = bonded;
          _errorMsg = err;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMsg = 'Gagal memeriksa status Bluetooth: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _selectDevice(BluetoothPrinterDevice device) async {
    await BluetoothPrinterService.instance.savePrinter(device);
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Printer utama diatur ke "${device.name}" (${_paperWidth}mm)'),
        backgroundColor: AppColors.primary,
      ),
    );
  }

  Future<void> _runTestPrint({BluetoothPrinterDevice? device}) async {
    setState(() => _isPrinting = true);
    final res = await BluetoothPrinterService.instance.printTestReceipt(device: device);
    if (!mounted) return;
    setState(() => _isPrinting = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res['message']?.toString() ?? 'Selesai'),
        backgroundColor: res['success'] == true ? AppColors.primary : AppColors.danger,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final svc = BluetoothPrinterService.instance;
    final savedAddr = svc.savedAddress;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Printer Bluetooth Thermal', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Muat Ulang Perangkat',
            onPressed: () => _loadDevices(requestPermissionIfNeeded: true),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadDevices(requestPermissionIfNeeded: true),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 1. Kartu Status Printer Aktif
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: svc.hasSavedPrinter
                      ? const [Color(0xFF047857), Color(0xFF0F766E)]
                      : const [Color(0xFF334155), Color(0xFF1E293B)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(35),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.print_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              svc.hasSavedPrinter ? (svc.savedName ?? 'Printer Thermal') : 'Belum Ada Printer Dipilih',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15.5),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              svc.hasSavedPrinter
                                  ? 'MAC: ${svc.savedAddress} • Kertas ${_paperWidth}mm'
                                  : 'Pilih printer thermal dari daftar Bluetooth di bawah',
                              style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                            ),
                          ],
                        ),
                      ),
                      if (svc.hasSavedPrinter)
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.white70),
                          tooltip: 'Hapus Pilihan Printer',
                          onPressed: () async {
                            await svc.clearSavedPrinter();
                            if (mounted) setState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: (!svc.hasSavedPrinter || _isPrinting) ? null : () => _runTestPrint(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppColors.primaryDark,
                            disabledBackgroundColor: Colors.white30,
                            disabledForegroundColor: Colors.white70,
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          icon: _isPrinting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primaryDark),
                                )
                              : const Icon(Icons.receipt_long_rounded, size: 18),
                          label: Text(_isPrinting ? 'Mencetak...' : 'Tes Cetak Struk', style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: () => svc.openBluetoothSettings(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white60),
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.bluetooth_searching, size: 18),
                        label: const Text('Pairing HP'),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 18),

            // 2. Pengaturan Ukuran Kertas Thermal
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'UKURAN KERTAS THERMAL (ESC/POS)',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.7),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _buildPaperOption(
                    width: 58,
                    title: '58 mm (Standar)',
                    subtitle: '32 kolom • Printer mini portable',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _buildPaperOption(
                    width: 80,
                    title: '80 mm (Lebar)',
                    subtitle: '48 kolom • Printer kasir meja',
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // 3. Daftar Perangkat Bluetooth Terpasang (Paired)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'PERANGKAT BLUETOOTH TERPASANG',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.textMuted, letterSpacing: 0.7),
                ),
                TextButton.icon(
                  onPressed: () => _loadDevices(requestPermissionIfNeeded: true),
                  icon: const Icon(Icons.sync, size: 16),
                  label: const Text('Muat Ulang', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),

            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 36),
                child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
              )
            else if (_errorMsg != null)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.accentAmberBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.accentAmber.withAlpha(110)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.bluetooth_disabled, color: AppColors.accentAmber),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMsg!,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.textMain),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (!_status.hasPermission)
                          ElevatedButton.icon(
                            onPressed: () => _loadDevices(requestPermissionIfNeeded: true),
                            style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                            icon: const Icon(Icons.security, size: 16),
                            label: const Text('Berikan Izin Bluetooth'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => svc.openBluetoothSettings(),
                          icon: const Icon(Icons.settings_bluetooth, size: 16),
                          label: const Text('Buka Pengaturan Bluetooth'),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else if (_devices.isEmpty)
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  children: [
                    const Icon(Icons.bluetooth_searching, size: 42, color: AppColors.textMuted),
                    const SizedBox(height: 10),
                    const Text(
                      'Belum Ada Perangkat Bluetooth Terpasang',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Nyalakan printer thermal Anda, lakukan Pairing lewat Pengaturan Bluetooth HP (PIN umum: 0000 atau 1234), lalu kembali ke halaman ini.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      onPressed: () => svc.openBluetoothSettings(),
                      style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white),
                      icon: const Icon(Icons.bluetooth, size: 18),
                      label: const Text('Buka Pengaturan Bluetooth HP'),
                    ),
                  ],
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.border),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _devices.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, indent: 64),
                  itemBuilder: (ctx, i) {
                    final d = _devices[i];
                    final isSelected = savedAddr == d.address;
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                      leading: CircleAvatar(
                        backgroundColor: isSelected ? AppColors.primarySurface : AppColors.background,
                        child: Icon(
                          isSelected ? Icons.print_rounded : Icons.bluetooth,
                          color: isSelected ? AppColors.primaryDark : AppColors.accentBlue,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        d.name,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: isSelected ? AppColors.primaryDark : AppColors.textMain,
                        ),
                      ),
                      subtitle: Text(
                        d.address,
                        style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.print_outlined, size: 20, color: AppColors.primaryDark),
                            tooltip: 'Tes Cetak ke Perangkat Ini',
                            onPressed: _isPrinting
                                ? null
                                : () async {
                                    await _selectDevice(d);
                                    await _runTestPrint(device: d);
                                  },
                          ),
                          Icon(
                            isSelected ? Icons.check_circle : Icons.radio_button_unchecked,
                            color: isSelected ? AppColors.primary : AppColors.textMuted,
                          ),
                        ],
                      ),
                      onTap: () => _selectDevice(d),
                    );
                  },
                ),
              ),

            const SizedBox(height: 18),

            // 4. Panduan Singkat
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.primarySurface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.primaryBorder),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.lightbulb_outline, color: AppColors.primaryDark, size: 18),
                      SizedBox(width: 6),
                      Text(
                        'Tips Printer Thermal Bluetooth',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: AppColors.primaryDark),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  Text(
                    '1. Pastikan printer thermal (Eppos, Panda, RPP02N, BellaV, MTP-II, VSC, dll) menyala dan sudah terpasang kertas.\n'
                    '2. Ketuk "Pairing HP" jika printer belum muncul, pasangkan lewat Bluetooth HP (PIN biasa: 0000 atau 1234).\n'
                    '3. Pilih printer di daftar atas lalu klik "Tes Cetak Struk". Setelah berhasil, nota penebusan pupuk dapat dicetak langsung dalam 1 ketukan!',
                    style: TextStyle(fontSize: 11.5, color: AppColors.textMain, height: 1.45),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildPaperOption({required int width, required String title, required String subtitle}) {
    final active = _paperWidth == width;
    return InkWell(
      onTap: () async {
        await BluetoothPrinterService.instance.setPaperWidth(width);
        if (mounted) setState(() => _paperWidth = width);
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: active ? AppColors.primarySurface : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: active ? AppColors.primary : AppColors.border, width: active ? 1.8 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  active ? Icons.radio_button_checked : Icons.radio_button_off,
                  size: 18,
                  color: active ? AppColors.primaryDark : AppColors.textMuted,
                ),
                const SizedBox(width: 6),
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: active ? AppColors.primaryDark : AppColors.textMain,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          ],
        ),
      ),
    );
  }
}
