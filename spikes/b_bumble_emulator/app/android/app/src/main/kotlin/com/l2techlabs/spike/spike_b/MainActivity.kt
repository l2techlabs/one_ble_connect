package com.l2techlabs.spike.spike_b

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

// Throwaway spike b: scan by name, connect, discover, read one characteristic. Written from the
// Android developer docs (BluetoothLeScanner, BluetoothGatt). Permissions are pre-granted with adb.
@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
  private val main = Handler(Looper.getMainLooper())

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "spike_b").setMethodCallHandler { call, result ->
      if (call.method != "scanConnectRead") return@setMethodCallHandler result.notImplemented()
      scanConnectRead(
        call.argument<String>("name")!!,
        UUID.fromString(call.argument<String>("service")!!),
        UUID.fromString(call.argument<String>("characteristic")!!),
        result,
      )
    }
  }

  private fun scanConnectRead(name: String, service: UUID, char: UUID, result: MethodChannel.Result) {
    val adapter = getSystemService(BluetoothManager::class.java).adapter
    val scanner = adapter.bluetoothLeScanner ?: return result.error("off", "Bluetooth off", null)
    var done = false
    val t0 = System.currentTimeMillis()
    val timings = ConcurrentHashMap<String, Long>()
    var connecting = false
    fun finish(ok: Any?, err: String?) { main.post {
      if (done) return@post
      done = true
      if (err == null) result.success(mapOf("value" to ok, "timings" to HashMap(timings))) else result.error("fail", err, HashMap(timings))
    } }
    main.postDelayed({ finish(null, "timeout") }, 20_000)

    val gattCallback = object : BluetoothGattCallback() {
      override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
        if (newState == BluetoothProfile.STATE_CONNECTED) {
          timings["connected"] = System.currentTimeMillis() - t0
          gatt.discoverServices()
        } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
          gatt.close(); finish(null, "disconnected status=$status")
        }
      }
      override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
        timings["discovered"] = System.currentTimeMillis() - t0
        if (status != BluetoothGatt.GATT_SUCCESS) return finish(null, "discovery status=$status")
        val c = gatt.getService(service)?.getCharacteristic(char) ?: return finish(null, "no characteristic")
        gatt.readCharacteristic(c)
      }
      override fun onCharacteristicRead(gatt: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray, status: Int) {
        timings["read"] = System.currentTimeMillis() - t0
        finish(value.joinToString("") { "%02x".format(it) }, if (status == BluetoothGatt.GATT_SUCCESS) null else "read status=$status")
        gatt.disconnect()
      }
      @Deprecated("API < 33")
      override fun onCharacteristicRead(gatt: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
        @Suppress("DEPRECATION") onCharacteristicRead(gatt, c, c.value ?: ByteArray(0), status)
      }
    }

    val scanCallback = object : ScanCallback() {
      override fun onScanResult(callbackType: Int, r: ScanResult) {
        scanner.stopScan(this)
        if (connecting) return // stopScan does not drop already-queued results
        connecting = true
        timings["found"] = System.currentTimeMillis() - t0
        r.device.connectGatt(this@MainActivity, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
      }
      override fun onScanFailed(errorCode: Int) = finish(null, "scan failed $errorCode").let {}
    }
    val filter = ScanFilter.Builder().setDeviceName(name).build()
    val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
    scanner.startScan(listOf(filter), settings, scanCallback)
  }
}
