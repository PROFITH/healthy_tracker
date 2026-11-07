# Forms

## Layout

The four forms of the home screen (**Comida**, **Sueño**, **Actividad**, **Sin dispositivo**) share the same pieces, so the participant learns them once: a list of short questions (`FormSection`: a title such as «¿Desde cuándo hasta cuándo?», an optional one-line hint, and what is tapped), one-tap options as chips, the times as `TimeRangeField`, the perceived effort as `EffortSlider` (0 «Reposo, nada de esfuerzo» to 10 «Máximo», with the label of the chosen value) and one full-width **Guardar** (`SaveButton`). Saving shows «… guardado. ¡Gracias!» and returns to the home screen, whose summary of the day («2 comidas», «1 registro de sueño»…) is refreshed.

Chips show plain labels, but the values stored and sent to REDCap are unchanged. Non-wear form:

| Question | Label shown | Stored value |
|---|---|---|
| ¿Qué hiciste mientras tanto? | Sentado o tumbado · Caminar · Correr · Deporte · Otra cosa | `Sentado / Tumbado` · `Caminar` · `Correr` · `Deporte` · `Otros` |
| ¿Por qué te lo quitaste? | La actividad lo exigía (ducha, piscina...) · Me molestaba · Se me olvidó volver a ponérmelo · Otro motivo | `Obligado por la actividad` · `Molestia` · `Olvido al volver a colocarlo` · `Otro motivo` |

With a single device configured it comes preselected. Nothing else is preselected: what was done, the reason and the effort start empty and must be tapped (the effort is not asked for «Sentado o tumbado», saved as 0). Shoes are not listed here; they are asked about in the cierre del día. The activity form shows the 8 quick activity buttons and «Otra actividad» for the Compendium (see `docs/ema.md`).

The effort scale (`EffortSlider`) starts without a value («Toca la barra para elegir»); the first touch counts, also on the middle.

## Times first, the day by default

Every form asks for the times directly (`TimeRangeField`): the day is today, or the day before when the period crosses midnight (going to bed at 23:30 and waking at 07:00). A line under the times shows the days and has **Cambiar día** for an entry made later. Days are calendar days, so the clock change of 25 October 2026 does not move any time by an hour.

## Sleep

The times are proposed, in this order:

1. **The phone (Android, with permission).** The last lock of the night and the first unlock of the morning, from Android's usage log (`UsageStatsManager`, screen and keyguard events, Android 9 or later). The participant grants **Acceso a datos de uso** once (a card in the form opens the setting; Day 0 is the moment to do it with them). On Android 13+ with an APK installed by hand the switch is grey until **Permitir ajustes restringidos** is chosen in the app's settings page (⋮ menu), which the card also opens; see `docs/study_setup.md`. The app only reads when the phone is locked and unlocked. The night is the longest period without use that covers part of 00:00-06:00 and lasts at least an hour; uses shorter than 10 minutes before 06:00 (checking the time at 3) do not split it, and turning the screen on without unlocking is not a use. A nap is the longest period without use between 12:00 and 21:00 in the last 8 hours (15 min to 4 h).
2. **The last record of the same type** (habitual times), moved to last night.
3. **23:00 to 07:00** (night) or the last 45 minutes (nap).

A note under the times says where they came from. Nights shorter than 2 h or longer than 14 h, and naps longer than 4 h, ask for confirmation before saving; when the times are still the standard 23:00 to 07:00 and were not touched, the app asks «¿Son tus horas?». iOS cannot read locks and unlocks.

Quality (1 to 5 stars) starts empty and must be tapped. The number of awakenings is no longer asked (`awakenings = -1`, `sleep_interruptions` sent empty). After a night the form asks «¿Llevas puestos todos los dispositivos?»; «No, me falta alguno» lists the devices to tap. Sent as `sleep_devices_on` (1/0) and `sleep_devices_missing` (devices separated by commas), both new in dictionary v9. If the REDCap project does not have them yet, the app sends the records again without them, so the rest still arrives (the answer stays only on the phone and in the records file).

## Meal

What matters most is when the participant ate and which meal it was: the photo and the foods are optional. Saving without a photo asks once («¿Guardar sin foto?»: **Hacer la foto** or **Guardar sin foto**); `image_path` is then empty.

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

After the first screen (with or without REDCap) the participant sees **Cómo usar la app** (`TutorialScreen`), built from their configuration. It is short on purpose: it explains the prompts, shows each of the participant's forms filled in with an example (the same screen they will see, which cannot be touched, with no explanations under the sections) and ends by saying they can register anything without waiting for a prompt. The models live in `form_models.dart`; when a form changes, its model changes with it.

| Page | Shown when | Content |
|---|---|---|
| Los avisos del móvil | Prompts on | Days and prompts per day, a model notification, each fixed prompt with its time (the sleep prompt at the first unlock on Android), the random prompts and their window, how long each kind can be answered (the notification stays until then), that missing one is fine, and the «Por contestar» card of the home screen |
| Contestar «¿Qué estabas haciendo?» | Random prompts | That it asks about the time the prompt arrived, the quick buttons and «Otra actividad», the start and end and «Todavía la sigo haciendo», and the prompt with a context |
| Contestar el cierre del día | Cierre del día | Its time, and the prompt answered «Sí» with one session and the devices question; with Activity on, above it the jogging from the Activity page as already registered that day |
| Me he quitado el dispositivo | Non-wear on | When to use it, and the form with the participant's devices |
| Registrar actividad | Activity on | When to use it, and the form with a Compendium activity, times and effort |
| Registrar sueño | Sleep on | When to use it, and the form with times proposed from the phone, quality and the devices question |
| Registrar comida | Meal on | When to use it, and the form with the photo, meal type and times, three foods in household measures and a note |
| No hace falta esperar al aviso (¡Ya está! without prompts) | Always | The home screen buttons the participant has, tips, and how to open the tutorial again |

Leaving it in any way (**Empezar**, **Saltar** or back) stores `tutorial_seen = true` (SharedPreferences), so it is shown once; if the app is closed in the middle, it comes back at the next start. A phone that already had a participant when this version was installed also shows it once at the next start that is not opened from a notification. Home screen menu → **Ver tutorial** opens it again at any time.
