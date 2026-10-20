package es.ugr.healthytracker.healthy_tracker

import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Servicio en primer plano que espera al primer desbloqueo de la mañana.
 *
 * Android no entrega `ACTION_USER_PRESENT` a receptores declarados en el
 * manifiesto (desde Android 8), así que hace falta un receptor registrado por
 * un proceso vivo. El servicio muestra una notificación discreta mientras
 * espera y se detiene al publicar el aviso, o cuando salta la alarma de
 * reserva ([MorningWatcher.fire] llama a [forget]).
 */
class MorningWatchService : Service() {
    private val waiting = mutableSetOf<Int>()
    private var receiver: BroadcastReceiver? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        goForeground()
        if (intent != null && intent.hasExtra(MorningWatcher.EXTRA_ID)) {
            waiting.add(intent.getIntExtra(MorningWatcher.EXTRA_ID, -1))
        } else {
            // Reiniciado por el sistema sin intent: recupera los que estaban en vigilancia.
            val now = System.currentTimeMillis()
            MorningWatcher.pending(this).filter { now >= it.watchFrom }.forEach { waiting.add(it.id) }
        }
        listen()
        // Si el participante ya está usando el móvil, el aviso sale ahora.
        if (userIsPresent()) fireAll()
        if (waiting.isEmpty()) stopSelf()
        return START_STICKY
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        receiver?.let { unregisterReceiver(it) }
        receiver = null
        if (instance === this) instance = null
        super.onDestroy()
    }

    private fun listen() {
        if (receiver != null) return
        receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                // Sin bloqueo de pantalla no siempre llega USER_PRESENT: también vale
                // encender la pantalla si el teléfono no está bloqueado.
                if (intent.action == Intent.ACTION_USER_PRESENT || userIsPresent()) fireAll()
            }
        }
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        registerReceiver(receiver, filter)
    }

    private fun userIsPresent(): Boolean {
        val power = getSystemService(PowerManager::class.java)
        val keyguard = getSystemService(KeyguardManager::class.java)
        return power.isInteractive && !keyguard.isKeyguardLocked
    }

    private fun fireAll() {
        for (id in waiting.toList()) MorningWatcher.fire(this, id)
        waiting.clear()
        stopSelf()
    }

    private fun goForeground() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Espera del primer aviso", NotificationManager.IMPORTANCE_MIN).apply {
                    description = "Activa por la mañana hasta que miras el móvil por primera vez"
                    setShowBadge(false)
                },
            )
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
        }
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("RUN4HEALTH")
            .setContentText("El primer aviso del día saldrá cuando mires el móvil.")
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    companion object {
        private const val CHANNEL_ID = "ema_morning_watch"
        private const val NOTIFICATION_ID = 999

        /** Servicio en marcha, si lo hay (todo ocurre en el hilo principal). */
        private var instance: MorningWatchService? = null

        /** Arranca la vigilancia del aviso [id]. Si Android no lo permite, queda la alarma de reserva. */
        fun start(context: Context, id: Int) {
            val intent = Intent(context, MorningWatchService::class.java).putExtra(MorningWatcher.EXTRA_ID, id)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (e: Exception) {
                android.util.Log.w("MorningWatcher", "No se pudo vigilar el desbloqueo: $e")
            }
        }

        /** Deja de vigilar el aviso [id] (ya saltó o se canceló). */
        fun forget(id: Int) {
            val service = instance ?: return
            service.waiting.remove(id)
            if (service.waiting.isEmpty()) service.stopSelf()
        }
    }
}
