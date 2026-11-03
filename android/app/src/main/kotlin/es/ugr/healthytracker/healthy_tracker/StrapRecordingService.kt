package es.ugr.healthytracker.healthy_tracker

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Servicio en primer plano mientras se graba la banda de pecho un día de
 * banda. No hace nada por sí mismo: mantiene vivo el proceso de la app para
 * que la conexión Bluetooth con la banda (en Dart, flutter_reactive_ble) siga
 * todo el día con la pantalla apagada, y muestra una notificación fija que lo
 * dice. Se arranca y se para desde Dart (canal `healthy_tracker/strap`).
 */
class StrapRecordingService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        goForeground()
        return START_STICKY
    }

    private fun goForeground() {
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Banda de pecho", NotificationManager.IMPORTANCE_LOW).apply {
                    description = "Activa los días de banda mientras se graba el pulso"
                    setShowBadge(false)
                },
            )
        }
        val open = PendingIntent.getActivity(
            this, 0,
            Intent(this, MainActivity::class.java).putExtra(MorningWatcher.EXTRA_PAYLOAD, "strap"),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
        }
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Grabando la banda de pecho")
            .setContentText("Lleva el móvil contigo. Toca para ver la banda.")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    companion object {
        private const val CHANNEL_ID = "strap_recording"
        private const val NOTIFICATION_ID = 998

        fun start(context: Context): Boolean = try {
            val intent = Intent(context, StrapRecordingService::class.java)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
            true
        } catch (e: Exception) {
            android.util.Log.w("StrapRecording", "No se pudo arrancar el servicio: $e")
            false
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, StrapRecordingService::class.java))
        }
    }
}
