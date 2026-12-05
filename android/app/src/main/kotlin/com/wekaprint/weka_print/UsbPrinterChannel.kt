package com.wekaprint.weka_print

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
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * USB printing over an OTG cable.
 *
 * Talks to USB printer-class interfaces (class 7):
 *  - protocol 4 = IPP-over-USB (HTTP carried over bulk endpoints), used by modern printers
 *  - protocol 2/1 = classic unidirectional/bidirectional printers that take raw PDL bytes
 * The IEEE 1284 Device ID (manufacturer, model, command languages) is read with GET_DEVICE_ID.
 */
class UsbPrinterChannel(private val ctx: Context, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler {
    private val channel = MethodChannel(messenger, "weka/usb")
    private val manager = ctx.getSystemService(Context.USB_SERVICE) as UsbManager
    private val io = Executors.newCachedThreadPool()
    private val main = Handler(Looper.getMainLooper())
    private val handles = HashMap<Int, Open>()
    private val nextId = AtomicInteger(1)
    private val pending = HashMap<String, MethodChannel.Result>()

    private class Open(
        val device: UsbDevice,
        val conn: UsbDeviceConnection,
        val intf: UsbInterface,
        val outEp: UsbEndpoint,
        val inEp: UsbEndpoint?
    )

    private val action = "com.wekaprint.USB_PERMISSION"
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, intent: Intent) {
            if (intent.action == UsbManager.ACTION_USB_DEVICE_ATTACHED || intent.action == UsbManager.ACTION_USB_DEVICE_DETACHED) {
                channel.invokeMethod("changed", null)
                return
            }
            if (intent.action != action) return
            val dev: UsbDevice? = if (Build.VERSION.SDK_INT >= 33)
                intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
            else @Suppress("DEPRECATION") intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
            val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
            val key = dev?.deviceName ?: return
            pending.remove(key)?.success(granted || manager.hasPermission(dev))
        }
    }

    init {
        channel.setMethodCallHandler(this)
        val f = IntentFilter().apply {
            addAction(action)
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        ContextCompat.registerReceiver(ctx, receiver, f, ContextCompat.RECEIVER_NOT_EXPORTED)
    }

    fun dispose() {
        try { ctx.unregisterReceiver(receiver) } catch (_: Exception) {}
        handles.values.forEach { closeOpen(it) }
        handles.clear()
        io.shutdown()
    }

    private fun printerInterfaces(d: UsbDevice): List<UsbInterface> =
        (0 until d.interfaceCount).map { d.getInterface(it) }.filter { it.interfaceClass == UsbConstants.USB_CLASS_PRINTER }

    private fun describe(d: UsbDevice): Map<String, Any?> {
        val intfs = printerInterfaces(d)
        return mapOf(
            "key" to d.deviceName,
            "vid" to d.vendorId,
            "pid" to d.productId,
            "manufacturer" to safe { d.manufacturerName },
            "product" to safe { d.productName },
            "serial" to safe { if (manager.hasPermission(d)) d.serialNumber else null },
            "printer" to intfs.isNotEmpty(),
            "ippUsb" to intfs.any { it.interfaceProtocol == 4 },
            "permission" to manager.hasPermission(d)
        )
    }

    private fun <T> safe(f: () -> T?): T? = try { f() } catch (_: Exception) { null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "list" -> result.success(manager.deviceList.values.filter { printerInterfaces(it).isNotEmpty() }.map { describe(it) })
            "requestPermission" -> {
                val d = device(call.argument<String>("key")) ?: return result.success(false)
                if (manager.hasPermission(d)) return result.success(true)
                pending[d.deviceName]?.success(false)
                pending[d.deviceName] = result
                val flags = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
                val pi = PendingIntent.getBroadcast(ctx, 0, Intent(action).setPackage(ctx.packageName), flags)
                manager.requestPermission(d, pi)
            }
            "deviceId" -> bg(result) { readDeviceId(device(call.argument<String>("key"))) }
            "open" -> bg(result) { open(call.argument<String>("key")!!, call.argument<Boolean>("ippUsb") ?: false) }
            "write" -> {
                val h = call.argument<Int>("h")!!
                val data = call.argument<ByteArray>("data")!!
                bg(result) { write(h, data) }
            }
            "read" -> {
                val h = call.argument<Int>("h")!!
                val max = call.argument<Int>("max") ?: 16384
                val t = call.argument<Int>("timeout") ?: 5000
                bg(result) { read(h, max, t) }
            }
            "close" -> {
                handles.remove(call.argument<Int>("h"))?.let { closeOpen(it) }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun device(key: String?): UsbDevice? = manager.deviceList[key]

    private fun bg(result: MethodChannel.Result, f: () -> Any?) {
        io.execute {
            try {
                val v = f()
                main.post { result.success(v) }
            } catch (e: Exception) {
                main.post { result.error("usb", e.message ?: e.toString(), null) }
            }
        }
    }

    private fun pickInterface(d: UsbDevice, ippUsb: Boolean): UsbInterface? {
        val intfs = printerInterfaces(d)
        return if (ippUsb) intfs.firstOrNull { it.interfaceProtocol == 4 }
        else intfs.firstOrNull { it.interfaceProtocol == 2 } ?: intfs.firstOrNull { it.interfaceProtocol == 1 } ?: intfs.firstOrNull { it.interfaceProtocol != 4 } ?: intfs.firstOrNull()
    }

    private fun readDeviceId(d: UsbDevice?): String? {
        if (d == null || !manager.hasPermission(d)) return null
        val intf = pickInterface(d, false) ?: return null
        val conn = manager.openDevice(d) ?: return null
        try {
            conn.claimInterface(intf, true)
            val buf = ByteArray(1024)
            // GET_DEVICE_ID: class request, device-to-host, interface recipient
            val n = conn.controlTransfer(0xA1, 0, 0, (intf.id shl 8) or intf.alternateSetting, buf, buf.size, 3000)
            if (n < 2) return null
            val len = minOf(((buf[0].toInt() and 0xff) shl 8) or (buf[1].toInt() and 0xff), n)
            return String(buf, 2, maxOf(0, len - 2), Charsets.ISO_8859_1)
        } finally {
            try { conn.releaseInterface(intf) } catch (_: Exception) {}
            conn.close()
        }
    }

    private fun open(key: String, ippUsb: Boolean): Int {
        val d = device(key) ?: throw IllegalStateException("الطابعة اتفصلت")
        if (!manager.hasPermission(d)) throw IllegalStateException("محتاج إذن الوصول للطابعة")
        val intf = pickInterface(d, ippUsb) ?: throw IllegalStateException("مفيش واجهة طباعة")
        val conn = manager.openDevice(d) ?: throw IllegalStateException("مش قادر أفتح الطابعة")
        if (!conn.claimInterface(intf, true)) {
            conn.close()
            throw IllegalStateException("الطابعة مشغولة")
        }
        if (intf.alternateSetting != 0) conn.setInterface(intf)
        var outEp: UsbEndpoint? = null
        var inEp: UsbEndpoint? = null
        for (i in 0 until intf.endpointCount) {
            val e = intf.getEndpoint(i)
            if (e.type != UsbConstants.USB_ENDPOINT_XFER_BULK) continue
            if (e.direction == UsbConstants.USB_DIR_OUT) outEp = e else inEp = e
        }
        if (outEp == null) {
            conn.releaseInterface(intf); conn.close()
            throw IllegalStateException("مفيش منفذ إرسال")
        }
        val id = nextId.getAndIncrement()
        synchronized(handles) { handles[id] = Open(d, conn, intf, outEp, inEp) }
        return id
    }

    private fun write(h: Int, data: ByteArray): Int {
        val o = synchronized(handles) { handles[h] } ?: throw IllegalStateException("closed")
        var off = 0
        val chunk = 16384
        var stalls = 0
        while (off < data.size) {
            val n = minOf(chunk, data.size - off)
            val w = o.conn.bulkTransfer(o.outEp, data, off, n, 30000)
            if (w <= 0) {
                if (++stalls > 20) throw IllegalStateException("الطابعة مش بتستقبل")
                Thread.sleep(250)
                continue
            }
            stalls = 0
            off += w
        }
        return off
    }

    private fun read(h: Int, max: Int, timeout: Int): ByteArray {
        val o = synchronized(handles) { handles[h] } ?: throw IllegalStateException("closed")
        val ep = o.inEp ?: return ByteArray(0)
        val buf = ByteArray(maxOf(max, ep.maxPacketSize))
        val n = o.conn.bulkTransfer(ep, buf, buf.size, timeout)
        return if (n > 0) buf.copyOf(n) else ByteArray(0)
    }

    private fun closeOpen(o: Open) {
        try { o.conn.releaseInterface(o.intf) } catch (_: Exception) {}
        try { o.conn.close() } catch (_: Exception) {}
    }
}
