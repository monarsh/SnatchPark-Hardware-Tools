package com.snatchpark.flasher

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * USB host access for the ST-LINK/V2. The ST-LINK protocol is in Dart
 * (snatchpark_core stlink.dart). This class only opens the device and moves bytes.
 *
 * Channel "snatchpark/usb":
 *   open(vid, pid)        -> null, or an error ("not_found", "no_permission", "open_failed")
 *   write(bytes)          -> number of bytes written
 *   read(length, timeout) -> bytes (loops until all [length] bytes have come)
 *   close()
 *   filesDir()            -> app files folder for sector 1 backups
 */
class MainActivity : FlutterActivity() {
    private val channelName = "snatchpark/usb"
    private val permissionAction = "com.snatchpark.flasher.USB_PERMISSION"
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var connection: UsbDeviceConnection? = null
    private var usbInterface: UsbInterface? = null
    private var epOut: UsbEndpoint? = null
    private var epIn: UsbEndpoint? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result -> handle(call, result) }
        updateChannel(flutterEngine)
    }

    /**
     * Channel "snatchpark/update" (app self-update, see lib/self_update.dart):
     *   cacheDir()         -> the app cache folder (the APK is downloaded to cache/updates)
     *   installApk(path)   -> opens the APK with the Android package installer
     */
    private fun updateChannel(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "snatchpark/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "cacheDir" -> result.success(cacheDir.absolutePath)
                    "installApk" -> try {
                        val file = java.io.File(call.argument<String>("path")!!)
                        val uri = androidx.core.content.FileProvider.getUriForFile(
                            this, "$packageName.update", file)
                        val intent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(uri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("install_failed", e.message, null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "open" -> open(call.argument<Int>("vid")!!, call.argument<Int>("pid")!!, result)
            "write" -> transfer(result) {
                val data = call.argument<ByteArray>("data")!!
                val n = connection!!.bulkTransfer(epOut, data, data.size, 2000)
                if (n != data.size) throw IllegalStateException("USB write failed ($n of ${data.size} bytes)")
                n
            }
            "read" -> transfer(result) {
                val length = call.argument<Int>("length")!!
                val timeout = call.argument<Int>("timeout") ?: 2000
                // Memory reads (1 KB) can come in more than one bulk transfer.
                val out = ByteArray(length)
                var got = 0
                val end = System.currentTimeMillis() + timeout
                while (got < length) {
                    val buf = ByteArray(maxOf(length - got, 64))
                    val n = connection!!.bulkTransfer(epIn, buf, buf.size, timeout)
                    if (n < 0) throw IllegalStateException("USB read failed (no answer from the ST-LINK)")
                    if (n == 0) {
                        if (System.currentTimeMillis() > end) {
                            throw IllegalStateException("USB read failed (no answer from the ST-LINK)")
                        }
                        continue
                    }
                    val take = minOf(n, length - got)
                    System.arraycopy(buf, 0, out, got, take)
                    got += take
                }
                out
            }
            "filesDir" -> result.success((getExternalFilesDir(null) ?: filesDir).absolutePath)
            // ID of this phone (for the key of the encrypted firmware store, as the PC ID).
            "deviceId" -> result.success(
                Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""
            )
            "close" -> {
                close()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** Run a blocking USB transfer off the UI thread. */
    private fun transfer(result: MethodChannel.Result, block: () -> Any) {
        if (connection == null) {
            result.error("not_open", "The ST-LINK is not open.", null)
            return
        }
        io.execute {
            try {
                val value = block()
                main.post { result.success(value) }
            } catch (e: Exception) {
                // Cable out: the ST-LINK is not in the device list any more. Android can
                // need some time to remove it from the list: check for up to 1 s.
                var gone = !attached()
                for (i in 0 until 10) {
                    if (gone) break
                    Thread.sleep(100)
                    gone = !attached()
                }
                val code = if (gone) "usb_gone" else "usb_error"
                main.post { result.error(code, e.message, null) }
            }
        }
    }

    private var openDevice: UsbDevice? = null

    private fun attached(): Boolean {
        val d = openDevice ?: return false
        val manager = getSystemService(Context.USB_SERVICE) as UsbManager
        return manager.deviceList.values.any { it.deviceName == d.deviceName }
    }

    private fun open(vid: Int, pid: Int, result: MethodChannel.Result) {
        close()
        val manager = getSystemService(Context.USB_SERVICE) as UsbManager
        val device = manager.deviceList.values.firstOrNull { it.vendorId == vid && it.productId == pid }
        if (device == null) {
            result.error("not_found", "No ST-LINK/V2 found. Connect it with a USB OTG cable.", null)
            return
        }
        if (manager.hasPermission(device)) {
            finishOpen(manager, device, result)
            return
        }
        // Ask the user once. The answer comes as a broadcast.
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action != permissionAction) return
                unregisterReceiver(this)
                if (intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)) {
                    finishOpen(manager, device, result)
                } else {
                    result.error("no_permission", "USB permission for the ST-LINK was not given.", null)
                }
            }
        }
        val filter = IntentFilter(permissionAction)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
        }
        val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
        val intent = Intent(permissionAction).setPackage(packageName)
        manager.requestPermission(device, PendingIntent.getBroadcast(this, 0, intent, flags))
    }

    private fun finishOpen(manager: UsbManager, device: UsbDevice, result: MethodChannel.Result) {
        val conn = manager.openDevice(device)
        if (conn == null) {
            result.error("open_failed", "Android could not open the ST-LINK.", null)
            return
        }
        // ST-LINK/V2: interface 0, bulk OUT 0x02 and bulk IN 0x81.
        val intf = device.getInterface(0)
        var outEp: UsbEndpoint? = null
        var inEp: UsbEndpoint? = null
        for (i in 0 until intf.endpointCount) {
            val ep = intf.getEndpoint(i)
            if (ep.type != UsbConstants.USB_ENDPOINT_XFER_BULK) continue
            if (ep.direction == UsbConstants.USB_DIR_OUT && outEp == null) outEp = ep
            if (ep.direction == UsbConstants.USB_DIR_IN && ep.address == 0x81) inEp = ep
        }
        if (outEp == null || inEp == null || !conn.claimInterface(intf, true)) {
            conn.close()
            result.error("open_failed", "The ST-LINK USB interface is not as expected.", null)
            return
        }
        connection = conn
        usbInterface = intf
        epOut = outEp
        epIn = inEp
        openDevice = device
        // A stopped run (cable out, power off) can leave an old answer in the ST-LINK: drop it.
        val junk = ByteArray(64)
        for (i in 0 until 8) {
            if (conn.bulkTransfer(inEp, junk, junk.size, 20) <= 0) break
        }
        result.success(null)
    }

    private fun close() {
        val conn = connection ?: return
        usbInterface?.let { conn.releaseInterface(it) }
        conn.close()
        connection = null
        openDevice = null
        usbInterface = null
        epOut = null
        epIn = null
    }

    override fun onDestroy() {
        close()
        io.shutdown()
        super.onDestroy()
    }
}
