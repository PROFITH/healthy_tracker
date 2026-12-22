package es.ugr.healthytracker.healthy_tracker

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    /** Payload del aviso nativo que abrió la app, hasta que Dart lo pida. */
    private var launchPayload: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Con la app viva, el envío programado lo hace ella.
        BackgroundSync.appChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BackgroundSync.CHANNEL)
        BackgroundSync.schedule(this)
        launchPayload = intent?.getStringExtra(MorningWatcher.EXTRA_PAYLOAD)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "healthy_tracker/morning").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        MorningWatcher.schedule(
                            this@MainActivity,
                            MorningWatcher.Item(
                                id = call.argument<Int>("id")!!,
                                watchFrom = call.argument<Number>("watchFrom")!!.toLong(),
                                fallback = call.argument<Number>("fallback")!!.toLong(),
                                expiryMs = call.argument<Number>("expiryMs")!!.toLong(),
                                title = call.argument<String>("title")!!,
                                body = call.argument<String>("body")!!,
                            ),
                        )
                        result.success(true)
                    }
                    "cancel" -> {
                        MorningWatcher.cancel(this@MainActivity, call.argument<Int>("id")!!)
                        result.success(null)
                    }
                    "pending" -> result.success(MorningWatcher.pending(this@MainActivity).map { it.id })
                    "fired" -> result.success(MorningWatcher.fired(this@MainActivity))
                    "clearFired" -> {
                        MorningWatcher.clearFired(this@MainActivity, call.argument<List<Int>>("ids") ?: emptyList())
                        result.success(null)
                    }
                    "launchPayload" -> {
                        result.success(launchPayload)
                        launchPayload = null
                    }
                    "usageAccess" -> result.success(PhoneUse.hasAccess(this@MainActivity))
                    "openUsageAccess" -> {
                        PhoneUse.openSettings(this@MainActivity)
                        result.success(null)
                    }
                    "openAppDetails" -> {
                        PhoneUse.openAppDetails(this@MainActivity)
                        result.success(null)
                    }
                    "phoneEvents" -> {
                        val from = call.argument<Number>("from")!!.toLong()
                        val to = call.argument<Number>("to")!!.toLong()
                        val context = applicationContext
                        // Leer el registro de uso puede tardar: fuera del hilo principal.
                        Thread {
                            val events = try {
                                PhoneUse.events(context, from, to)
                            } catch (e: Exception) {
                                emptyList()
                            }
                            runOnUiThread { result.success(events) }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "healthy_tracker/strap").setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> result.success(StrapRecordingService.start(applicationContext))
                "stop" -> {
                    StrapRecordingService.stop(applicationContext)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "healthy_tracker/files").setMethodCallHandler { call, result ->
            when (call.method) {
                "saveToDownloads" -> {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val mime = call.argument<String>("mime") ?: "application/octet-stream"
                    if (path == null || name == null) {
                        result.error("args", "Faltan path y name", null)
                        return@setMethodCallHandler
                    }
                    val context = applicationContext
                    // Copiar fotos de una semana puede tardar: fuera del hilo principal.
                    Thread {
                        try {
                            val location = Downloads.save(context, File(path), name, mime)
                            runOnUiThread { result.success(location) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("save", e.message ?: e.toString(), null) }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        BackgroundSync.appChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra(MorningWatcher.EXTRA_PAYLOAD)?.let { channel?.invokeMethod("onPayload", it) }
    }
}
