# Forms

## Times first, the day by default

Every form asks for the times directly (`TimeRangeField`): the day is today, or the day before when the period crosses midnight (going to bed at 23:30 and waking at 07:00). A line under the times shows the days and has **Cambiar día** for an entry made later. Days are calendar days, so the clock change of 25 October 2026 does not move any time by an hour.

## Sleep

The times are proposed, in this order:

1. **The phone (Android, with permission).** The last lock of the night and the first unlock of the morning, from Android's usage log (`UsageStatsManager`, screen and keyguard events, Android 9 or later). The participant grants **Acceso a datos de uso** once (a card in the form opens the setting; Day 0 is the moment to do it with them). The app only reads when the phone is locked and unlocked. The night is the longest period without use that covers part of 00:00-06:00 and lasts at least an hour; uses shorter than 10 minutes before 06:00 (checking the time at 3) do not split it, and turning the screen on without unlocking is not a use. A nap is the longest period without use between 12:00 and 21:00 in the last 8 hours (15 min to 4 h).
2. **The last record of the same type** (habitual times), moved to last night.
3. **23:00 to 07:00** (night) or the last 45 minutes (nap).

A note under the times says where they came from. Nights shorter than 2 h or longer than 14 h, and naps longer than 4 h, ask for confirmation before saving. iOS cannot read locks and unlocks.

## Meal

1. **Photo**: camera or gallery. A photo from the gallery (taken before opening the app) sets the start time from its EXIF time and the meal type from its hour, unless the participant already changed them.
2. **Meal type** (chips, guessed from the hour) and **start and end**.
3. **Foods**: search without accents and by words in BEDCA (`plátano` = `platano`), branded products in Open Food Facts, barcode, or **Añadir «...» tal cual** for anything not listed. Recent foods and **Repetir una comida** (copy a previous meal) are one tap away. Each food opens a sheet with the amount, the unit (g, ml, unidad, ración, plato, rebanada, loncha, cucharada, cucharadita, taza, vaso, puñado, chorrito, pizca), the size (pequeño, mediano, grande) when the unit has one, and **Lo he pesado en báscula** only for g and ml. A new food starts with the participant's last unit and amount for it, or their last unit overall. Tap an added food to change it or remove it.
4. **Notes** (optional), sent as `meal_description`.

Each food in `foods_json` (`meal_json_data` in REDCap):

| Key | Meaning |
|---|---|
| `id`, `name`, `source` | BEDCA id or barcode; `source` is `bedca`, `off` or `texto` (free text, no id) |
| `amount`, `unit`, `size` | As reported: 2, `unidad`, `mediano` |
| `grams` | Known for g and ml; estimated for household measures of fixed size (cucharada 15, cucharadita 5, taza and vaso 200, puñado 30, chorrito 10, pizca 0.5) with `grams_estimated: true`; null for units that depend on the food (unidad, ración, plato, rebanada, loncha) |
| `is_weighed_scale` | Weighed on a scale (only possible for g and ml) |
| `kcal_100g`, `energy_kcal` | Energy per 100 g and of the amount, when the grams are known |

`meal_total_kcal` adds the foods with known energy, so it is a lower bound when the meal has units without grams; the household measures are kept for the dietary analysis. Records saved by earlier versions (grams only) are read as g.

## Tutorial

After the first screen (with or without REDCap) the participant sees **Cómo usar la app** (`TutorialScreen`), built from their configuration: it shows only their forms and, with prompts on, their prompt times. Each form page shows the real form filled in with an example, which cannot be touched, and under each section how to fill it in.

| Page | Shown when | Content |
|---|---|---|
| Bienvenida | Always | The participant code, the forms they will use, and that everything is saved on the phone without internet |
| Los avisos del móvil | Prompts on | Days and prompts per day, a model notification, each fixed prompt with its time (the sleep prompt at the first unlock on Android), the random prompts and their window, how long each kind can be answered, and the yellow «Por contestar» cards |
| Me he quitado el dispositivo | Non-wear on | The form with the participant's devices |
| Registrar Actividad | Activity on | The form with a Compendium activity, times and effort |
| Registrar Sueño / Descanso | Sleep on | The form with times proposed from the phone, quality and awakenings |
| Registrar Comida | Meal on | The form with the photo, meal type and times, two foods in household measures and a note |
| El aviso de ejercicio | Exercise prompt | The prompt answered «Sí» with one session; with Activity on, above it the jogging from the Activity page as already registered that day |
| «¿Qué estabas haciendo?» | Random prompts or the last prompt | The prompt with an activity, the recall period and a context |
| ¡Ya está! | Always | Tips, and how to open the tutorial again |

Leaving it in any way (**Empezar**, **Saltar** or back) stores `tutorial_seen = true` (SharedPreferences), so it is shown once; if the app is closed in the middle, it comes back at the next start. A phone that already had a participant when this version was installed also shows it once at the next start that is not opened from a notification. Home screen menu → **Ver tutorial** opens it again at any time.
