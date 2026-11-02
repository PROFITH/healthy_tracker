package es.ugr.healthytracker.healthy_tracker

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Alarmas del aviso de sueño (vigilancia y reserva) y reprogramación tras reiniciar. */
class MorningAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra(MorningWatcher.EXTRA_ID, -1)
        when (intent.action) {
            MorningWatcher.ACTION_WATCH -> if (MorningWatcher.find(context, id) != null) {
                MorningWatchService.start(context, id)
            }
            MorningWatcher.ACTION_FALLBACK -> MorningWatcher.fire(context, id)
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> MorningWatcher.rescheduleAll(context)
        }
    }
}
