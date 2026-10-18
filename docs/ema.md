# Random prompts (EMA)

During the free-living days the app can send random notifications that ask the participant what they are doing at that moment. Answers give time-stamped labels of activity type and perceived effort to compare against the wearable signals.

## How it works

- The schedule is created when the participant is onboarded (and checked at every app start). It starts the day after onboarding (the Day 0 visit) and lasts `ema_days` days.
- Each day, the window from `ema_start_hour` to `ema_end_hour` is split into `ema_prompts_per_day` equal blocks and one prompt is drawn at random inside each block. A margin of `ema_min_gap_min / 2` at both edges of every block keeps consecutive prompts at least `ema_min_gap_min` apart.
- A prompt can be answered from its notification or from the card on the home screen until `ema_expiry_min` minutes after it fires. Later it is marked as missed; on Android the notification also disappears at that time.
- The answer is one tap ("Tumbado", "Sentado", "De pie", "Caminando", "Corriendo", "En bicicleta", "Escaleras", "Otra cosa") plus an optional effort rating from 0 to 10.
- Prompts and answers are stored in the SQLite table `ema_prompts`. Times are phone local time.
- iOS keeps at most 64 pending notifications per app. The app keeps up to 60 prompts scheduled and schedules the rest at later app starts (7 prompts × 7 days = 49 fit at once).

## REDCap fields

### Day 0 event (`da_0__visita_inici_arm_1`), configuration

All optional. Without `enable_ema = 1` no prompts are created.

| Variable | Type | Default | Content |
|---|---|---|---|
| `enable_ema` | Yes/No | 0 | Turn random prompts on for this participant |
| `ema_prompts_per_day` | Integer | 7 | Prompts per day (1–20) |
| `ema_start_hour` | Integer | 8 | First hour of the daily window (0–23) |
| `ema_end_hour` | Integer | 22 | End of the daily window, exclusive (1–24) |
| `ema_min_gap_min` | Integer | 45 | Minimum minutes between consecutive prompts |
| `ema_days` | Integer | 7 | Number of days with prompts (1–14) |
| `ema_expiry_min` | Integer | 30 | Minutes a prompt stays answerable (5–120) |

### Day 8 event (`da_8__visita_final_arm_1`), repeating instrument `healthy_tracker`

Add choice `5, Aviso aleatorio (EMA)` to `entry_type` and these fields (branching logic `[entry_type] = '5'`):

| Variable | Type | Content |
|---|---|---|
| `ema_scheduled` | Datetime (Y-M-D H:M:S) | When the prompt fired |
| `ema_opened` | Datetime (Y-M-D H:M:S) | When the participant opened it (empty if never) |
| `ema_answered` | Datetime (Y-M-D H:M:S) | When it was answered (empty if missed) |
| `ema_status` | Radio | `1, Contestado` · `2, Perdido` |
| `ema_activity` | Radio | `1, Tumbado` · `2, Sentado` · `3, De pie` · `4, Caminando` · `5, Corriendo` · `6, En bicicleta` · `7, Subiendo o bajando escaleras` · `8, Otra cosa` |
| `ema_borg` | Integer 0–10 | Perceived effort (empty if skipped) |

Prompts are sent in their own request before the other records, so a REDCap project without these fields still receives the rest of the data; the prompts stay pending on the phone until the fields exist.
