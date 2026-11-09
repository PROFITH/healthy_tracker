package es.ugr.healthytracker.healthy_tracker

import android.app.AppOpsManager
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Process
import android.provider.Settings

/**
 * Bloqueos y desbloqueos del móvil, leídos del registro de uso de Android.
 *
 * El formulario de sueño los usa para proponer la hora del último bloqueo de
 * la noche y la del primer desbloqueo de la mañana. Hace falta que el
 * participante permita el «Acceso a datos de uso» de la app en Ajustes; sin
 * él no hay eventos y el formulario propone sus horas habituales.
 */
object PhoneUse {
    fun hasAccess(context: Context): Boolean {
        val appOps = context.getSystemService(AppOpsManager::class.java) ?: return false
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(AppOpsManager.OPSTR_GET_USAGE_STATS, Process.myUid(), context.packageName)
        }
        return mode == AppOpsManager.MODE_ALLOWED
    }

    /** Abre los ajustes de «Acceso a datos de uso» (en la ficha de la app si el móvil lo permite). */
    fun openSettings(context: Context) {
        val direct = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
            .setData(Uri.fromParts("package", context.packageName, null))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        try {
            context.startActivity(direct)
        } catch (e: Exception) {
            context.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
    }

    /**
     * Abre la ficha de la app en Ajustes. En Android 13 o posterior, con la app
     * instalada desde un APK, «Acceso a datos de uso» sale gris («ajustes
     * restringidos») hasta que se elige ⋮ → «Permitir ajustes restringidos» aquí.
     */
    fun openAppDetails(context: Context) {
        context.startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", context.packageName, null))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
    }

    /**
     * Eventos entre [from] y [to] (ms) como pares [hora en ms, tipo], con tipo
     * "on" (pantalla encendida), "off" (apagada), "unlock" (desbloqueo) o
     * "lock" (bloqueo). Vacío sin permiso o antes de Android 9.
     */
    fun events(context: Context, from: Long, to: Long): List<List<Any>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P || !hasAccess(context)) return emptyList()
        val manager = context.getSystemService(UsageStatsManager::class.java) ?: return emptyList()
        val events = manager.queryEvents(from, to) ?: return emptyList()
        val out = mutableListOf<List<Any>>()
        val event = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            val kind = when (event.eventType) {
                UsageEvents.Event.SCREEN_INTERACTIVE -> "on"
                UsageEvents.Event.SCREEN_NON_INTERACTIVE -> "off"
                UsageEvents.Event.KEYGUARD_HIDDEN -> "unlock"
                UsageEvents.Event.KEYGUARD_SHOWN -> "lock"
                else -> null
            } ?: continue
            out.add(listOf(event.timeStamp, kind))
        }
        return out
    }
}
