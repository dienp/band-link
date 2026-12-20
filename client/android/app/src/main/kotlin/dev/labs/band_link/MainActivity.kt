package dev.labs.band_link

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val timer = Executors.newSingleThreadScheduledExecutor()
    @Volatile private var socket: BluetoothSocket? = null
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val vault = AuthKeyStore(applicationContext)
        MethodChannel(engine.dartExecutor.binaryMessenger, "dev.labs.band_link/authkey")
            .setMethodCallHandler { call, reply ->
                io.execute {
                    try {
                        val value = vault.handle(call)
                        runOnUiThread { reply.success(value) }
                    } catch (_: Exception) {
                        runOnUiThread { reply.error("storage", "Secure storage unavailable.", null) }
                    }
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "dev.labs.band_link/spp")
            .setMethodCallHandler { call, reply ->
                if (call.method == "bluetoothSettings") {
                    runCatching {
                        startActivity(android.content.Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS))
                    }.onSuccess { reply.success(null) }
                     .onFailure { reply.error("settings", "Open Bluetooth settings.", null) }
                    return@setMethodCallHandler
                }
                if (call.method == "permission") {
                    if (Build.VERSION.SDK_INT < 31 ||
                        checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) {
                        reply.success(true)
                    } else if (pending == null) {
                        pending = reply
                        requestPermissions(arrayOf(Manifest.permission.BLUETOOTH_CONNECT), 1234)
                    } else reply.success(false)
                    return@setMethodCallHandler
                }
                io.execute {
                    try {
                        val adapter = getSystemService(BluetoothManager::class.java).adapter
                        val result: Any? = when (call.method) {
                            "paired" -> {
                                check(adapter.isEnabled)
                                adapter.bondedDevices
                                    .filter { it.type != BluetoothDevice.DEVICE_TYPE_LE }
                                    .associate { it.address to (it.name ?: it.address) }
                            }
                            "open" -> {
                                val target = adapter.getRemoteDevice(call.arguments as String)
                                val next = target.createRfcommSocketToServiceRecord(
                                    UUID.fromString("00001101-0000-1000-8000-00805f9b34fb"))
                                socket = next
                                val deadline = timer.schedule({ runCatching { next.close() } }, 20, TimeUnit.SECONDS)
                                try { next.connect() } finally { deadline.cancel(false) }
                                null
                            }
                            "write" -> {
                                val link = checkNotNull(socket)
                                val deadline = timer.schedule({ runCatching { link.close() } }, 20, TimeUnit.SECONDS)
                                try { link.outputStream.write(call.arguments as ByteArray) } finally { deadline.cancel(false) }
                                null
                            }
                            "read" -> {
                                val input = checkNotNull(socket).inputStream
                                val n = minOf(4096, input.available())
                                if (n == 0) ByteArray(0) else {
                                    val data = ByteArray(n)
                                    val read = input.read(data)
                                    check(read > 0)
                                    data.copyOf(read)
                                }
                            }
                            "close" -> { socket?.close(); socket = null; null }
                            else -> error("Unknown operation")
                        }
                        runOnUiThread { reply.success(result) }
                    } catch (_: Exception) {
                        runCatching { socket?.close() }
                        socket = null
                        runOnUiThread { reply.error("bluetooth", "Check Bluetooth, pairing and Nearby devices access.", null) }
                    }
                }
            }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 1234) {
            pending?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            pending = null
        }
    }

    override fun onDestroy() {
        runCatching { socket?.close() }
        io.shutdownNow()
        timer.shutdownNow()
        super.onDestroy()
    }
}
