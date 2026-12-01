# Prompts (EMA)

During the free-living days the app sends four kinds of notifications. They give time-stamped labels (sleep, meals, exercise sessions and what the participant was doing) to compare against the wearable signals.

| Kind | When (defaults) | Opens | Answer |
|---|---|---|---|
| Sleep | First unlock of the phone in the morning, at the latest 08:00 (first prompt of the day) | The sleep form | Bed and wake times, quality, whether all devices are on |
| Meal | 15:30 and 21:30 | The meal form | Meal type, start and end; photo and foods optional |
| Cierre del día | 22:30 (last prompt of the day) | "Cierre del día" | Exercise yes/no, and for each session: activity, start and end, perceived intensity (0-10), notes; whether any device was taken off today; with a shoe sensor, how long the shoes were worn |
| Random | The rest of the daily total (2 with the defaults), at random between the first and the last prompt | "¿Qué estabas haciendo a las HH:MM?" (the time the prompt fired) | Activity (8 quick buttons or the full Compendium), start and end of that activity or «Todavía la sigo haciendo», context |

## Settings (in the app, not in REDCap)

The research team sets the prompts on the phone at the Day 0 visit: home screen menu → **Ajustes del estudio** → **Ajustes de avisos**. They are stored on the phone (`EmaConfig.save`, SharedPreferences key `ema_settings`). Saving rebuilds the prompts that have not fired yet. REDCap no longer configures prompts; it still sends the non-wear devices (`device_1`-`device_6` or `assigned_devices_json`; lab_protocol_timer 1.5.0 fills them at the Day 0 visit), which are typed on the first screen when the app runs without REDCap.

| Setting | Default | Notes |
|---|---|---|
| Prompts on | Yes | |
| Prompts per day | 6 | Total, counting the fixed ones (sleep, meals, cierre del día). With the defaults: 4 fixed + 2 random |
| First prompt (sleep) | 08:00 | Latest time; on Android it fires earlier at the first unlock |
| First prompt at unlock | Yes | Android only |
| Unlocks count from | 05:00 | Earlier unlocks (e.g. at night) do not count |
| Last prompt | 22:30 | End of the random window |
| Cierre del día | 22:30 | Exercise and devices of the day. When it shares the minute with the last prompt, only the cierre is sent |
| Meal prompts | 15:30, 21:30 | Add or remove times; each change also changes the daily total by one |
| Days with prompts | 7 | Starting the day after Day 0 |
| Minimum gap | 45 min | Between consecutive prompts |
| Minutes to answer (random) | 60 | 15 to 240, in steps of 15 |
| Minutes to answer (sleep, meal, cierre) | 180 | From the time the prompt actually fired |
| Proposed recall period | 15 min | The proposed start of the activity; the participant can adjust it |

Phones that still have an earlier default saved (`EmaConfig.settingsVersion` below 3) are moved to the new defaults (last prompt, meals, exercise, minutes to answer, recall period); a value chosen by the team is kept.

## Schedule

- The schedule is created when the participant is onboarded (and checked at every app start). It starts the day after onboarding (the Day 0 visit) and lasts the configured number of days. Changing the settings later keeps the original first day.
- The fixed prompts split the window from the first to the last prompt into segments. Random prompts are shared among the segments in proportion to their length, and inside each segment one prompt is drawn at random in each of equal blocks. Random prompts stay at least the minimum gap away from fixed prompts and half of it from the edges of their block, so no two prompts are closer than the minimum gap (the margin shrinks only if the blocks are too short).
- The notification stays in the tray until the prompt is answered or its time to answer runs out: it is not dismissed by tapping it (`autoCancel` off, also for the sleep prompt posted by `MorningWatcher`), and Android removes it at the deadline (`timeoutAfter`). Answering it, or saving the matching sleep or meal form, cancels it (`EmaService.dismissNotification`). After the time to answer, prompts are marked as missed. Open prompts also appear as «Por contestar» cards on the home screen, with the prompt time and the time left.
- A random prompt asks about one moment: «¿Qué estabas haciendo a las 17:30?», the time the prompt fired (rounded to the minute), not the time the screen is opened. The participant taps the activity and then marks when that activity started and ended; the period must include the prompt time. «Todavía la sigo haciendo» saves the end as the moment of the answer and `ema_ongoing = 1`. The same screen can later ask about any time chosen by the study (for example a mismatch between movement and heart rate on the wristband).
- **Quick buttons**: 8 Compendium activities one tap away (Tumbado 07011, Sentado 07021, De pie 07040, Caminando 17160, Corriendo 12020, En bici 01010, Tareas de casa 05010, Gimnasio (pesas) 02052), and «Otra actividad» for the full Compendium. Every saved activity (random prompts, cierre del día, Registrar actividad) adds one use on the phone (SharedPreferences `quick_activities`); a Compendium activity without a button takes the place of the least used button once it has more uses, without moving the others.
- Saving a sleep or meal form from the home screen also closes that day's open sleep or meal prompt.
- The **cierre del día** also asks «¿Te has quitado hoy algún dispositivo?» (shoes not counted; non-wear records already saved that day are listed). «Sí» saves the answer and opens **Sin dispositivo** to record it. With a shoe sensor among the devices it asks «¿Has llevado hoy las zapatillas con sensor?» (Casi todo el día · Solo un rato · No). «No» to exercise no longer saves at once: the screen has a single **Guardar** once every question is answered.
- Exercise sessions are stored as activity records (`generic_activity_logs`, `source = 'ema_exercise'`) and reach REDCap as Activity entries with `act_source = 2`. Activities already registered that day (any record of `generic_activity_logs` that overlaps the prompt's day) are listed at the top of the exercise prompt so they are not entered twice: with «Sí» no empty session opens, and the participant adds only what is missing or saves with none. `ema_exercise_done` still means whether they exercised that day. Activities registered from the home screen are chosen from the same full Compendium (`act_source = 1`); the activity form no longer has a video field.
- iOS keeps at most 64 pending notifications per app. The app keeps up to 60 prompts scheduled and schedules the rest at later app starts.
- When the schedule format changes (`EmaService.scheduleVersion`), prompts that have not fired yet are rebuilt.

## Sleep prompt at the first unlock (Android)

Android does not deliver "screen unlocked" (`ACTION_USER_PRESENT`) to receivers declared in the manifest, so the app needs a running process to hear it. For each sleep prompt, `MorningWatcher.kt` sets two exact alarms:

1. At the start of the watch (05:00) an alarm starts `MorningWatchService`, a foreground service that shows a silent notification ("El primer aviso del día saldrá cuando mires el móvil") and listens for the unlock. If the phone is already in use, the prompt fires at once.
2. At the first unlock it posts the sleep prompt and stops. If there is no unlock before 08:00, the second alarm posts the prompt at 08:00.

The time the prompt actually fired is stored on the phone; the app copies it into the prompt (`ema_scheduled` in REDCap) and counts the time to answer from it. Pending watches are restored after a reboot or an app update.

Limits: iOS cannot detect unlocks, so the sleep prompt fires at 08:00. If Android refuses to start the service (some battery savers do), the 08:00 prompt still fires. **Comprobar avisos** has a test ("Prueba del aviso al desbloquear"): lock the phone, wait 30 seconds and unlock it.

## Checking notifications on a phone

Home screen menu → **Ajustes del estudio** → **Comprobar avisos**: it shows whether notifications and exact alarms are allowed, how many prompts are scheduled, the last scheduling error, and two tests (a notification now, and a real random prompt in one minute that is not sent to REDCap). Use it with the participant at the Day 0 visit.

Android release builds need the R8 rules in `android/app/proguard-rules.pro` and `res/raw/keep.xml`. Without them, scheduled notifications never appear (the plugin stores them with Gson, and R8 strips the type information Gson needs), while immediate notifications still work.

## Compendium

`assets/compendium/compendium_2024.csv` holds the 2024 Adult Compendium of Physical Activities (columns `code,major_heading,major_heading_es,met,description_en,description_es`). It is loaded into the SQLite table `compendium` on first use and reloaded when the number of rows changes. The search ignores accents and case, matches all words in any order in Spanish or English, can be filtered by heading, and lists the participant's recent choices first.

## REDCap fields

The event names are the RUN4HEALTH defaults; another project chooses its own in **Conexión con REDCap**, and a classic project has none (see the [README](../README.md#3-run-the-application)).

### Day 0 event

Prompts are no longer configured in REDCap (see Settings above). The `enable_ema` and `ema_*` fields of `onboarding_config` are ignored by the app; dictionary v5 removes them.

### Day 8 event (`da_8__visita_final_arm_1`), repeating instrument `healthy_tracker`, `entry_type = 5`

| Variable | Type | Content |
|---|---|---|
| `ema_type` | Radio | `1, Sueño` · `2, Comida` · `3, Cierre del día` (formerly Ejercicio) · `4, Aleatorio` |
| `ema_scheduled` | Datetime | When the prompt fired (for sleep prompts on Android, the unlock time) |
| `ema_opened` | Datetime | When the participant opened it (empty if never) |
| `ema_answered` | Datetime | When it was answered (empty if missed) |
| `ema_status` | Radio | `1, Contestado` · `2, Perdido` |
| `ema_recall_start`, `ema_recall_end` | Datetime | Random prompts: period of the activity |
| `ema_act_code`, `ema_act_description`, `ema_act_mets` | Text | Random prompts: Compendium activity |
| `ema_context` | Radio | Random prompts: `1, Trabajar` · `2, Estudiar` · `3, Ocio` · `4, Desplazarme` · `5, Comer` · `6, Higiene o cuidado personal` · `7, Tareas de casa` · `8, Ejercicio o deporte` · `9, Descansar` · `10, Otro` |
| `ema_ongoing` | Yes/No | Random prompts: «Todavía la sigo haciendo» (the end is the time of the answer). New in dictionary v9 |
| `ema_exercise_done` | Yes/No | Cierre del día: whether the participant exercised that day |
| `ema_nonwear_today` | Yes/No | Cierre del día: whether a device (shoes not counted) was taken off that day. Empty when the study has no non-wear devices. New in dictionary v9 |
| `ema_shoes` | Radio | Cierre del día, with a shoe sensor: `1, Casi todo el día` · `2, Solo un rato` · `3, No`. New in dictionary v9 |

Activity entries (`entry_type = 2`) also carry `act_source` (`1` home screen, `2` exercise prompt); `act_video` is no longer filled. Meal entries use `meal_type` from the form; `meal_replicated` is no longer filled.

Prompts are sent in their own request before the other records, so a REDCap project without these fields still receives the rest of the data; the prompts stay pending on the phone until the fields exist.
