package com.l2techlabs.spike.spike_a

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

// Throwaway spike: host call + event stream round trip, events produced off the main thread.
class MainActivity : FlutterActivity() {
  private val main = Handler(Looper.getMainLooper())
  private var sink: PigeonEventSink<Tick>? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    val messenger = flutterEngine.dartExecutor.binaryMessenger
    SpikeHostApi.setUp(messenger, object : SpikeHostApi {
      override fun echo(value: String): String = value
      override fun startTicks(count: Long, size: Long) {
        Thread {
          for (i in 0 until count) {
            val tick = Tick(i, ByteArray(size.toInt()) { (it + i).toByte() })
            main.post { sink?.success(tick) }
          }
          main.post { sink?.endOfStream() }
        }.start()
      }
    })
    TicksStreamHandler.register(messenger, object : TicksStreamHandler() {
      override fun onListen(p0: Any?, sink: PigeonEventSink<Tick>) { this@MainActivity.sink = sink }
      override fun onCancel(p0: Any?) { this@MainActivity.sink = null }
    })
  }
}
