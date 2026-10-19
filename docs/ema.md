# Prompts (EMA)

During the free-living days the app sends four kinds of notifications. They give time-stamped labels (sleep, meals, exercise sessions and what the participant was doing) to compare against the wearable signals.

| Kind | When | Opens | Answer |
|---|---|---|---|
| Sleep | Every day at `ema_start_hour` (first prompt of the day) | The sleep form | Bed and wake times, quality, awakenings |
| Meal | Every day at `ema_meal_time` (default 15:00) | The meal form | Meal type, start and end, photo, foods and amounts (BEDCA, Open Food Facts search or barcode) |
| Exercise | Every day at `ema_exercise_time` (default 20:00) | "¿Has hecho ejercicio físico hoy?" | Yes/no; for each session: activity from the full Compendium, start and end, perceived intensity (0-10), notes |
| Random | `ema_prompts_per_day` times a day, at random | "¿Qué estabas haciendo justo antes de este aviso?" | Activity from the full Compendium, start and end (proposed: the last `ema_recall_min` minutes), context |

## Schedule

- The schedule is created when the participant is onboarded (and checked at every app start). It starts the day after onboarding (the Day 0 visit) and lasts `ema_days` days.
- The three fixed prompts split the window from `ema_start_hour` to `ema_end_hour` into segments. Random prompts are shared among the segments in proportion to their length, and inside each segment one prompt is drawn at random in each of equal blocks. Random prompts stay at least `ema_min_gap_min` after a fixed prompt and `ema_min_gap_min / 2` from the edges of their block, so no two prompts are closer than `ema_min_gap_min`.
- Random prompts can be answered for `ema_expiry_min` minutes; fixed prompts for `ema_fixed_expiry_min` minutes. Later they are marked as missed; on Android the notification also disappears at that time. Open prompts also appear as cards on the home screen.
- Saving a sleep or meal form from the home screen also closes that day's open sleep or meal prompt.
- Exercise sessions are stored as activity records (`generic_activity_logs`, `source = 'ema_exercise'`) and reach REDCap as Activity entries with `act_source = 2`.
- iOS keeps at most 64 pending notifications per app. The app keeps up to 60 prompts scheduled and schedules the rest at later app starts.
- When the schedule format changes (`EmaService.scheduleVersion`), prompts that have not fired yet are rebuilt with the new format from the current day to the end of the original period.

## Checking notifications on a phone

The menu on the home screen has **Comprobar avisos**: it shows whether notifications and exact alarms are allowed, how many prompts are scheduled, the last scheduling error, and two tests (a notification now, and a real random prompt in one minute that is not sent to REDCap). Use it with the participant at the Day 0 visit.

Android release builds need the R8 rules in `android/app/proguard-rules.pro` and `res/raw/keep.xml`. Without them, scheduled notifications never appear (the plugin stores them with Gson, and R8 strips the type information Gson needs), while immediate notifications still work.

## Compendium

`assets/compendium/compendium_2024.csv` holds the 2024 Adult Compendium of Physical Activities (columns `code,major_heading,major_heading_es,met,description_en,description_es`). It is loaded into the SQLite table `compendium` on first use and reloaded when the number of rows changes. The search ignores accents and case, matches all words in any order in Spanish or English, can be filtered by heading, and lists the participant's recent choices first.

## REDCap fields

### Day 0 event (`da_0__visita_inici_arm_1`), configuration

All optional. Without `enable_ema = 1` no prompts are created.

| Variable | Type | Default | Content |
|---|---|---|---|
| `enable_ema` | Yes/No | 0 | Turn prompts on for this participant |
| `ema_prompts_per_day` | Integer | 6 | Random prompts per day (0–20), besides the three fixed ones |
| `ema_start_hour` | Integer | 8 | Hour of the sleep prompt and start of the random window (0–23) |
| `ema_end_hour` | Integer | 22 | End of the random window, exclusive (1–24) |
| `ema_meal_time` | Time (HH:MM) | 15:00 | Meal prompt |
| `ema_exercise_time` | Time (HH:MM) | 20:00 | Exercise prompt |
| `ema_min_gap_min` | Integer | 45 | Minimum minutes between consecutive prompts |
| `ema_days` | Integer | 7 | Number of days with prompts (1–14) |
| `ema_expiry_min` | Integer | 30 | Minutes a random prompt stays answerable (5–120) |
| `ema_fixed_expiry_min` | Integer | 180 | Minutes the sleep, meal and exercise prompts stay answerable (15–720) |
| `ema_recall_min` | Integer | 30 | Period before the prompt proposed in random prompts (5–240) |

### Day 8 event (`da_8__visita_final_arm_1`), repeating instrument `healthy_tracker`, `entry_type = 5`

| Variable | Type | Content |
|---|---|---|
| `ema_type` | Radio | `1, Sueño` · `2, Comida` · `3, Ejercicio` · `4, Aleatorio` |
| `ema_scheduled` | Datetime | When the prompt fired |
| `ema_opened` | Datetime | When the participant opened it (empty if never) |
| `ema_answered` | Datetime | When it was answered (empty if missed) |
| `ema_status` | Radio | `1, Contestado` · `2, Perdido` |
| `ema_recall_start`, `ema_recall_end` | Datetime | Random prompts: period of the activity |
| `ema_act_code`, `ema_act_description`, `ema_act_mets` | Text | Random prompts: Compendium activity |
| `ema_context` | Radio | Random prompts: `1, Trabajar` · `2, Estudiar` · `3, Ocio` · `4, Desplazarme` · `5, Comer` · `6, Higiene o cuidado personal` · `7, Tareas de casa` · `8, Ejercicio o deporte` · `9, Descansar` · `10, Otro` |
| `ema_exercise_done` | Yes/No | Exercise prompts: whether the participant exercised that day |

Activity entries (`entry_type = 2`) also carry `act_source` (`1` home screen, `2` exercise prompt). Meal entries use `meal_type` from the form; `meal_replicated` is no longer filled.

Prompts are sent in their own request before the other records, so a REDCap project without these fields still receives the rest of the data; the prompts stay pending on the phone until the fields exist.
