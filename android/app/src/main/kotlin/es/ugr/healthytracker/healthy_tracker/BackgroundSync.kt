package es.ugr.healthytracker.healthy_tracker

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.concurrent.futures.CallbackToFutureAdapter
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ListenableWorker
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.google.common.util.concurrent.ListenableFuture
import com.tekartik.sqflite.SqflitePlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin
import java.util.concurrent.TimeUnit

/**
 * Envío de lo pendiente varias veces al día, también con la app cerrada.
 *
 * WorkManager lanza [BackgroundSyncWorker] cada [PERIOD_HOURS] horas, cuando
 * hay conexión (Android puede retrasarlo para ahorrar batería). Lo que se
 * envía y adónde lo decide el código Dart (lib/core/network/auto_sync.dart).
 */
object BackgroundSync {
    const val CHANNEL = "healthy_tracker/sync"
    private const val WORK_NAME = "healthy_tracker_sync"
    private const val PERIOD_HOURS = 3L

    /** Canal de la app abierta; null si solo está vivo el proceso. */
    @Volatile
    var appChannel: MethodChannel? = null

    fun schedule(context: Context) {
        try {
            val request = PeriodicWorkRequest.Builder(BackgroundSyncWorker::class.java, PERIOD_HOURS, TimeUnit.HOURS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 10, TimeUnit.MINUTES)
                .build()
            WorkManager.getInstance(context.applicationContext)
                .enqueueUniquePeriodicWork(WORK_NAME, ExistingPeriodicWorkPolicy.UPDATE, request)
        } catch (e: Exception) {
            Log.w("BackgroundSync", "No se pudo programar el envío", e)
        }
    }
}

class BackgroundSyncWorker(context: Context, params: WorkerParameters) : ListenableWorker(context, params) {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var completer: CallbackToFutureAdapter.Completer<Result>? = null

    override fun startWork(): ListenableFuture<Result> = CallbackToFutureAdapter.getFuture { c ->
        completer = c
        main.post {
            if (isStopped) return@post
            // Tope propio: WorkManager corta a los 10 minutos.
            main.postDelayed({ finish(false) }, TimeUnit.MINUTES.toMillis(9))
            try {
                val app = BackgroundSync.appChannel
                if (app != null) runInApp(app) else runHeadless()
            } catch (e: Exception) {
                Log.w("BackgroundSync", "No se pudo enviar", e)
                finish(false)
            }
        }
        "healthy_tracker_sync"
    }

    /** Con la app viva, envía ella: un segundo motor no aporta nada. */
    private fun runInApp(channel: MethodChannel) {
        channel.invokeMethod("run", null, object : MethodChannel.Result {
            override fun success(result: Any?) = finish(result == true)
            override fun error(code: String, message: String?, details: Any?) = finish(false)
            override fun notImplemented() = finish(true)
        })
    }

    /**
     * Con la app cerrada, un motor de Flutter sin pantalla y solo con los
     * plugins que hacen falta. No se registran todos a propósito: el de
     * Bluetooth guarda su estado en una variable global, y un segundo motor
     * dejaría sin conexión la grabación de la banda de pecho.
     */
    private fun runHeadless() {
        val loader = FlutterInjector.instance().flutterLoader()
        loader.startInitialization(applicationContext)
        loader.ensureInitializationComplete(applicationContext, null)
        val created = FlutterEngine(applicationContext, null, false)
        engine = created
        created.plugins.add(SharedPreferencesPlugin())
        created.plugins.add(SqflitePlugin())
        val messenger = created.dartExecutor.binaryMessenger
        // La hora real del aviso de sueño, que guarda el código nativo.
        MethodChannel(messenger, "healthy_tracker/morning").setMethodCallHandler { call, result ->
            when (call.method) {
                "fired" -> result.success(MorningWatcher.fired(applicationContext))
                "clearFired" -> {
                    MorningWatcher.clearFired(applicationContext, call.argument<List<Int>>("ids") ?: emptyList())
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(messenger, BackgroundSync.CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "done") {
                result.success(null)
                finish(call.arguments == true)
            } else {
                result.notImplemented()
            }
        }
        created.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                "package:healthy_tracker/core/network/auto_sync.dart",
                "backgroundSyncMain",
            ),
        )
    }

    override fun onStopped() {
        main.post { finish(false) }
    }

    /** Siempre en el hilo principal. */
    private fun finish(ok: Boolean) {
        main.removeCallbacksAndMessages(null)
        val c = completer ?: return
        completer = null
        // Dos reintentos; si no, espera a la siguiente vez.
        c.set(if (ok || runAttemptCount >= 2) Result.success() else Result.retry())
        val finished = engine
        engine = null
        // Fuera de la llamada que llega del propio motor.
        if (finished != null) Handler(Looper.getMainLooper()).post { finished.destroy() }
    }
}
