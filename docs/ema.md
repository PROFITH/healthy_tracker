# Prompts (EMA)

During the free-living days the app sends four kinds of notifications. They give time-stamped labels (sleep, meals, exercise sessions and what the participant was doing) to compare against the wearable signals.

| Kind | When (defaults) | Opens | Answer |
|---|---|---|---|
| Sleep | First unlock of the phone in the morning, at the latest 08:00 (first prompt of the day) | The sleep form | Bed and wake times, quality, awakenings |
| Meal | 13:00 and 21:00 | The meal form | Meal type, start and end, photo, foods and amounts (BEDCA, Open Food Facts search or barcode) |
| Exercise | 20:00 | "¿Has hecho ejercicio físico hoy?" | Yes/no; for each session: activity from the full Compendium, start and end, perceived intensity (0-10), notes |
| Last | 23:00 | "¿Qué estabas haciendo justo antes de este aviso?" | Same as a random prompt |
| Random | The rest of the daily total, at random between the first and the last prompt | "¿Qué estabas haciendo justo antes de este aviso?" | Activity from the full Compendium, start and end (proposed: the 30 minutes before the prompt fired), context |

## Settings (in the app, not in REDCap)

The research team sets the prompts on the phone at the Day 0 visit: home screen menu → **Ajustes del estudio** → **Ajustes de avisos**. They are stored on the phone (`EmaConfig.save`, SharedPreferences key `ema_settings`). Saving rebuilds the prompts that have not fired yet. REDCap no longer configures prompts; it still sends the non-wear devices (`device_1`-`device_4` or `assigned_devices_json`), which are typed on the first screen when the app runs without REDCap.

| Setting | Default | Notes |
|---|---|---|
| Prompts on | Yes | |
| Prompts per day | 6 | Total, counting the fixed ones (sleep, meals, exercise, last). With the defaults: 5 fixed + 1 random |
| First prompt (sleep) | 08:00 | Latest time; on Android it fires earlier at the first unlock |
| First prompt at unlock | Yes | Android only |
| Unlocks count from | 05:00 | Earlier unlocks (e.g. at night) do not count |
| Last prompt | 23:00 | A "what were you doing" prompt; end of the random window |
| Exercise prompt | 20:00 | |
| Meal prompts | 13:00, 21:00 | Add or remove times; each change also changes the daily total by one |
| Days with prompts | 7 | Starting the day after Day 0 |
| Minimum gap | 45 min | Between consecutive prompts |
| Minutes to answer (random and last) | 120 | 15 to 240, in steps of 15. Phones that still had the old default of 30 saved are moved to 120 (`EmaConfig.settingsVersion` 2); a value chosen by the team is kept |
| Minutes to answer (sleep, meal, exercise) | 180 | From the time the prompt actually fired |
| Proposed recall period | 30 min | The participant can adjust it |

## Schedule

- The schedule is created when the participant is onboarded (and checked at every app start). It starts the day after onboarding (the Day 0 visit) and lasts the configured number of days. Changing the settings later keeps the original first day.
- The fixed prompts split the window from the first to the last prompt into segments. Random prompts are shared among the segments in proportion to their length, and inside each segment one prompt is drawn at random in each of equal blocks. Random prompts stay at least the minimum gap away from fixed prompts and half of it from the edges of their block, so no two prompts are closer than the minimum gap (the margin shrinks only if the blocks are too short).
- The notification stays in the tray until the prompt is answered or its time to answer runs out: it is not dismissed by tapping it (`autoCancel` off, also for the sleep prompt posted by `MorningWatcher`), and Android removes it at the deadline (`timeoutAfter`). Answering it, or saving the matching sleep or meal form, cancels it (`EmaService.dismissNotification`). After the time to answer, prompts are marked as missed. Open prompts also appear as «Por contestar» cards on the home screen, with the prompt time and the time left.
- The proposed recall period counts back from the time the prompt fired, not from when the screen is opened; when the prompt is opened more than 10 minutes later the screen says when it arrived («El aviso llegó a las 10:45.»).
- Saving a sleep or meal form from the home screen also closes that day's open sleep or meal prompt.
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
| `ema_type` | Radio | `1, Sueño` · `2, Comida` · `3, Ejercicio` · `4, Aleatorio` (also the last prompt of the day) |
| `ema_scheduled` | Datetime | When the prompt fired (for sleep prompts on Android, the unlock time) |
| `ema_opened` | Datetime | When the participant opened it (empty if never) |
| `ema_answered` | Datetime | When it was answered (empty if missed) |
| `ema_status` | Radio | `1, Contestado` · `2, Perdido` |
| `ema_recall_start`, `ema_recall_end` | Datetime | Random prompts: period of the activity |
| `ema_act_code`, `ema_act_description`, `ema_act_mets` | Text | Random prompts: Compendium activity |
| `ema_context` | Radio | Random prompts: `1, Trabajar` · `2, Estudiar` · `3, Ocio` · `4, Desplazarme` · `5, Comer` · `6, Higiene o cuidado personal` · `7, Tareas de casa` · `8, Ejercicio o deporte` · `9, Descansar` · `10, Otro` |
| `ema_exercise_done` | Yes/No | Exercise prompts: whether the participant exercised that day |

Activity entries (`entry_type = 2`) also carry `act_source` (`1` home screen, `2` exercise prompt); `act_video` is no longer filled. Meal entries use `meal_type` from the form; `meal_replicated` is no longer filled.

Prompts are sent in their own request before the other records, so a REDCap project without these fields still receives the rest of the data; the prompts stay pending on the phone until the fields exist.
