package es.ugr.healthytracker.healthy_tracker

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * Aviso de sueño al primer desbloqueo de la mañana.
 *
 * Por cada aviso vigilado hay dos alarmas: una a `watchFrom` que arranca
 * [MorningWatchService] (espera al desbloqueo) y otra a `fallback` que publica
 * el aviso si el participante aún no ha mirado el móvil. Los avisos pendientes
 * se guardan para reprogramarlos tras reiniciar el teléfono, y la hora a la que
 * saltó cada uno se guarda para que Dart la copie en la base de datos.
 */
object MorningWatcher {
    const val ACTION_WATCH = "es.ugr.healthytracker.MORNING_WATCH"
    const val ACTION_FALLBACK = "es.ugr.healthytracker.MORNING_FALLBACK"
    const val EXTRA_ID = "id"
    const val EXTRA_PAYLOAD = "ema_payload"

    /** Mismo canal y mismos ids que flutter_local_notifications usa para los avisos. */
    private const val CHANNEL_ID = "ema_prompt_channel"
    private const val NOTIFICATION_ID_BASE = 1000
    private const val PREFS = "ema_morning"
    private const val KEY_PENDING = "pending"

    data class Item(
        val id: Int,
        val watchFrom: Long,
        val fallback: Long,
        val expiryMs: Long,
        val title: String,
        val body: String,
    ) {
        fun toJson(): JSONObject = JSONObject()
            .put("id", id).put("watchFrom", watchFrom).put("fallback", fallback)
            .put("expiryMs", expiryMs).put("title", title).put("body", body)

        companion object {
            fun fromJson(o: JSONObject) = Item(
                o.getInt("id"), o.getLong("watchFrom"), o.getLong("fallback"),
                o.getLong("expiryMs"), o.getString("title"), o.getString("body"),
            )
        }
    }

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    @Synchronized
    fun pending(context: Context): List<Item> {
        val raw = prefs(context).getString(KEY_PENDING, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { Item.fromJson(array.getJSONObject(it)) }
        } catch (e: Exception) {
            emptyList()
        }
    }

    @Synchronized
    private fun savePending(context: Context, items: List<Item>) {
        val array = JSONArray()
        items.forEach { array.put(it.toJson()) }
        prefs(context).edit().putString(KEY_PENDING, array.toString()).apply()
    }

    fun find(context: Context, id: Int): Item? = pending(context).firstOrNull { it.id == id }

    /** Guarda el aviso y pone sus dos alarmas. Sustituye al de mismo id. */
    fun schedule(context: Context, item: Item) {
        savePending(context, pending(context).filter { it.id != item.id } + item)
        setAlarms(context, item)
    }

    fun cancel(context: Context, id: Int) {
        savePending(context, pending(context).filter { it.id != id })
        val alarms = context.getSystemService(AlarmManager::class.java)
        alarms.cancel(alarmIntent(context, ACTION_WATCH, id))
        alarms.cancel(alarmIntent(context, ACTION_FALLBACK, id))
        MorningWatchService.forget(id)
    }

    /** Tras reiniciar o actualizar la app: vuelve a poner las alarmas. */
    fun rescheduleAll(context: Context) {
        val now = System.currentTimeMillis()
        for (item in pending(context)) {
            when {
                now >= item.fallback + item.expiryMs -> cancel(context, item.id) // Ya caducó.
                now >= item.fallback -> fire(context, item.id) // Se perdió la hora de reserva.
                else -> {
                    setAlarms(context, item)
                    if (now >= item.watchFrom) MorningWatchService.start(context, item.id)
                }
            }
        }
    }

    private fun setAlarms(context: Context, item: Item) {
        val now = System.currentTimeMillis()
        if (item.watchFrom > now) setAlarm(context, item.watchFrom, alarmIntent(context, ACTION_WATCH, item.id))
        setAlarm(context, item.fallback, alarmIntent(context, ACTION_FALLBACK, item.id))
    }

    private fun setAlarm(context: Context, at: Long, intent: PendingIntent) {
        val alarms = context.getSystemService(AlarmManager::class.java)
        val exact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarms.canScheduleExactAlarms()
        try {
            if (exact) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
            }
        } catch (e: SecurityException) {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
        }
    }

    private fun alarmIntent(context: Context, action: String, id: Int): PendingIntent {
        val intent = Intent(context, MorningAlarmReceiver::class.java).setAction(action).putExtra(EXTRA_ID, id)
        // Código distinto para cada alarma: 2·id (vigilancia) y 2·id + 1 (reserva).
        val code = 2 * id + if (action == ACTION_FALLBACK) 1 else 0
        return PendingIntent.getBroadcast(
            context, code, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Publica el aviso [id] si aún no ha saltado y guarda la hora. */
    fun fire(context: Context, id: Int) {
        val item = find(context, id) ?: return
        val now = System.currentTimeMillis()
        prefs(context).edit().putLong("fired_$id", now).apply()
        savePending(context, pending(context).filter { it.id != id })
        val alarms = context.getSystemService(AlarmManager::class.java)
        alarms.cancel(alarmIntent(context, ACTION_WATCH, id))
        alarms.cancel(alarmIntent(context, ACTION_FALLBACK, id))
        MorningWatchService.forget(id)

        // El plazo para contestar empieza al saltar (Dart mueve la caducidad igual).
        post(context, item, item.expiryMs)
    }

    /** Horas a las que saltaron los avisos (id → milisegundos). */
    fun fired(context: Context): Map<String, Long> =
        prefs(context).all.filterKeys { it.startsWith("fired_") }
            .mapNotNull { (k, v) -> (v as? Long)?.let { k.removePrefix("fired_") to it } }
            .toMap()

    fun clearFired(context: Context, ids: List<Int>) {
        val editor = prefs(context).edit()
        ids.forEach { editor.remove("fired_$it") }
        editor.apply()
    }

    private fun post(context: Context, item: Item, timeoutMs: Long) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel(CHANNEL_ID) == null) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Avisos RUN4HEALTH", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "Preguntas breves sobre tu sueño, comidas y actividad"
                },
            )
        }

        val open = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra(EXTRA_PAYLOAD, "ema:${item.id}")
        val content = PendingIntent.getActivity(
            context, item.id, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID).setTimeoutAfter(timeoutMs)
        } else {
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(Notification.DEFAULT_ALL)
        }
        val notification = builder
            .setSmallIcon(context.applicationInfo.icon)
            .setContentTitle(item.title)
            .setContentText(item.body)
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(content)
            .setAutoCancel(false) // Se queda hasta contestar (lo quita la app) o caducar.
            .build()
        manager.notify(NOTIFICATION_ID_BASE + item.id, notification)
    }
}
