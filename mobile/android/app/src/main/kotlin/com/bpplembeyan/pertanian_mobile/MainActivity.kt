package com.bpplembeyan.pertanian_mobile

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.UUID

class MainActivity : FlutterFragmentActivity() {
    private val updaterChannel = "com.bpplembeyan.pertanian_mobile/updater"
    private val printerChannel = "com.bpplembeyan.pertanian_mobile/printer"
    private val notifChannel = "com.bpplembeyan.pertanian_mobile/notifications"
    private val btPermissionRequestCode = 7021
    private val notifPermissionRequestCode = 7022
    private val sppUuid: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

    private var pendingBtPermissionResult: MethodChannel.Result? = null
    private var pendingNotifPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Channel Pembaruan Otomatis (In-App OTA Updater)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppVersion" -> {
                        try {
                            val pInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                packageManager.getPackageInfo(
                                    packageName,
                                    PackageManager.PackageInfoFlags.of(0)
                                )
                            } else {
                                @Suppress("DEPRECATION")
                                packageManager.getPackageInfo(packageName, 0)
                            }
                            val versionName = pInfo.versionName ?: "1.0.0"
                            val buildNumber = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                pInfo.longVersionCode.toInt()
                            } else {
                                @Suppress("DEPRECATION")
                                pInfo.versionCode
                            }
                            result.success(
                                mapOf(
                                    "versionName" to versionName,
                                    "buildNumber" to buildNumber
                                )
                            )
                        } catch (e: Exception) {
                            result.error("VERSION_ERROR", e.message, null)
                        }
                    }

                    "installApk" -> {
                        val apkPath = call.argument<String>("path")
                        if (apkPath.isNullOrBlank()) {
                            result.error("INVALID_PATH", "Path APK kosong", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(apkPath)
                            if (!file.exists()) {
                                result.error("FILE_NOT_FOUND", "File APK tidak ditemukan", null)
                                return@setMethodCallHandler
                            }
                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // 2. Channel Printer Thermal Bluetooth (ESC/POS SPP 58mm / 80mm)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, printerChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermissions" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        if (hasBluetoothConnectPermission()) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        pendingBtPermissionResult?.success(false)
                        pendingBtPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(
                                Manifest.permission.BLUETOOTH_CONNECT,
                                Manifest.permission.BLUETOOTH_SCAN
                            ),
                            btPermissionRequestCode
                        )
                    }

                    "getBluetoothStatus" -> {
                        val adapter = getBluetoothAdapter()
                        result.success(
                            mapOf(
                                "supported" to (adapter != null),
                                "enabled" to (adapter?.isEnabled == true),
                                "hasPermission" to hasBluetoothConnectPermission()
                            )
                        )
                    }

                    "getBondedDevices" -> {
                        if (!hasBluetoothConnectPermission()) {
                            result.error(
                                "NO_PERMISSION",
                                "Izin Bluetooth belum diberikan. Ketuk tombol Berikan Izin terlebih dahulu.",
                                null
                            )
                            return@setMethodCallHandler
                        }
                        val adapter = getBluetoothAdapter()
                        if (adapter == null) {
                            result.error("NOT_SUPPORTED", "Perangkat ini tidak mendukung Bluetooth.", null)
                            return@setMethodCallHandler
                        }
                        if (!adapter.isEnabled) {
                            result.error("BT_DISABLED", "Bluetooth HP sedang nonaktif. Silakan aktifkan terlebih dahulu.", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val devices = getBondedDeviceList(adapter)
                            result.success(devices)
                        } catch (e: Exception) {
                            result.error("BT_LIST_ERROR", e.message, null)
                        }
                    }

                    "printBytes" -> {
                        val address = call.argument<String>("address")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (address.isNullOrBlank() || bytes == null || bytes.isEmpty()) {
                            result.error("INVALID_ARGS", "Alamat printer atau data cetak kosong.", null)
                            return@setMethodCallHandler
                        }
                        if (!hasBluetoothConnectPermission()) {
                            result.error("NO_PERMISSION", "Izin Bluetooth belum diberikan.", null)
                            return@setMethodCallHandler
                        }
                        val adapter = getBluetoothAdapter()
                        if (adapter == null || !adapter.isEnabled) {
                            result.error("BT_DISABLED", "Bluetooth belum aktif.", null)
                            return@setMethodCallHandler
                        }

                        // Jalankan koneksi RFCOMM SPP di thread latar belakang agar UI tetap 60fps
                        Thread {
                            try {
                                printOverBluetoothSpp(adapter, address, bytes)
                                runOnUiThread { result.success(true) }
                            } catch (e: Exception) {
                                runOnUiThread {
                                    result.error(
                                        "PRINT_FAILED",
                                        "Gagal terhubung ke printer ($address): ${e.message}",
                                        null
                                    )
                                }
                            }
                        }.start()
                    }

                    "openBluetoothSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("SETTINGS_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }

        // 3. Channel Notifikasi Sistem Android (Peringatan Dini Wabah OPT & Pengingat Jadwal)
        ensureNotificationChannels()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notifChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPermission" -> {
                        result.success(hasNotificationPermission())
                    }

                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        if (hasNotificationPermission()) {
                            result.success(true)
                            return@setMethodCallHandler
                        }
                        pendingNotifPermissionResult?.success(false)
                        pendingNotifPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            notifPermissionRequestCode
                        )
                    }

                    "showNotification" -> {
                        val id = call.argument<Int>("id") ?: (System.currentTimeMillis() % 100000).toInt()
                        val title = call.argument<String>("title") ?: "SGP Lembeyan"
                        val body = call.argument<String>("body") ?: ""
                        val urgent = call.argument<Boolean>("urgent") ?: false
                        try {
                            showAndroidNotification(id, title, body, urgent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("NOTIF_ERROR", e.message, null)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == btPermissionRequestCode) {
            val granted = hasBluetoothConnectPermission()
            pendingBtPermissionResult?.success(granted)
            pendingBtPermissionResult = null
        } else if (requestCode == notifPermissionRequestCode) {
            val granted = hasNotificationPermission()
            pendingNotifPermissionResult?.success(granted)
            pendingNotifPermissionResult = null
        }
    }

    private fun hasNotificationPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.POST_NOTIFICATIONS
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun ensureNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val emergencyChannel = NotificationChannel(
                "sgp_opt_emergency",
                "Peringatan Dini Wabah OPT (Darurat)",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifikasi prioritas tinggi untuk peringatan dini serangan hama/penyakit OPT di desa."
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 300, 150, 300)
            }
            val generalChannel = NotificationChannel(
                "sgp_general_alerts",
                "Pengingat Jadwal & Aktivitas BPP",
                NotificationManager.IMPORTANCE_DEFAULT
            ).apply {
                description = "Pengingat jadwal pemupukan/semprot H-1, verifikasi e-RDKK, dan stok kios."
            }
            manager.createNotificationChannel(emergencyChannel)
            manager.createNotificationChannel(generalChannel)
        }
    }

    @SuppressLint("MissingPermission")
    private fun showAndroidNotification(id: Int, title: String, body: String, urgent: Boolean) {
        if (!hasNotificationPermission()) return
        ensureNotificationChannels()
        val channelId = if (urgent) "sgp_opt_emergency" else "sgp_general_alerts"
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pendingIntent = if (launchIntent != null) {
            PendingIntent.getActivity(this, id, launchIntent, pendingFlags)
        } else null

        val builder = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(if (urgent) NotificationCompat.PRIORITY_HIGH else NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setDefaults(NotificationCompat.DEFAULT_ALL)

        if (pendingIntent != null) {
            builder.setContentIntent(pendingIntent)
        }

        NotificationManagerCompat.from(this).notify(id, builder.build())
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_CONNECT
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter
    }

    @SuppressLint("MissingPermission")
    private fun getBondedDeviceList(adapter: BluetoothAdapter): List<Map<String, Any>> {
        val bonded = adapter.bondedDevices ?: emptySet()
        return bonded
            .map { device ->
                mapOf(
                    "name" to (device.name ?: "Perangkat Bluetooth"),
                    "address" to (device.address ?: ""),
                    "type" to device.type
                )
            }
            .sortedBy { (it["name"] as? String)?.lowercase() ?: "" }
    }

    @SuppressLint("MissingPermission")
    private fun printOverBluetoothSpp(adapter: BluetoothAdapter, address: String, bytes: ByteArray) {
        try {
            if (adapter.isDiscovering) {
                adapter.cancelDiscovery()
            }
        } catch (_: Exception) {
        }

        val device = adapter.getRemoteDevice(address)
        var socket: BluetoothSocket? = null
        try {
            socket = try {
                val secureSocket = device.createRfcommSocketToServiceRecord(sppUuid)
                try {
                    secureSocket.connect()
                    secureSocket
                } catch (connectErr: Exception) {
                    try {
                        secureSocket.close()
                    } catch (_: Exception) {
                    }
                    throw connectErr
                }
            } catch (_: Exception) {
                // Fallback ke Insecure RFCOMM untuk printer thermal portable (RPP02N, Eppos, Panda, MTP-II)
                val insecureSocket = device.createInsecureRfcommSocketToServiceRecord(sppUuid)
                insecureSocket.connect()
                insecureSocket
            }

            val outputStream = socket.outputStream
            val chunkSize = 512
            var offset = 0
            while (offset < bytes.size) {
                val len = minOf(chunkSize, bytes.size - offset)
                outputStream.write(bytes, offset, len)
                outputStream.flush()
                offset += len
                if (offset < bytes.size) {
                    Thread.sleep(20)
                }
            }
            outputStream.flush()
            Thread.sleep(350)
        } finally {
            try {
                socket?.close()
            } catch (_: Exception) {
            }
        }
    }
}
