# Cooper test («Prueba de Cooper»)

Run 12 minutes as far as possible. In RUN4HEALTH it is done on Day 8, on the track, never on the same day as the treadmill running. The participant's phone guides it from their pocket, connected to the chest strap, because the lab computer (lab_protocol_timer) loses the Bluetooth link as soon as the participant moves away. The evaluator counts the laps and, at the end, types the laps and the metres of the last one into the phone.

## Running it (Ajustes del estudio → Prueba de Cooper → Hacer la prueba de Cooper)

1. **Conecta la banda de pecho.** The app looks for any strap with the standard Bluetooth heart rate service (Polar H10 and most others). Disconnect it first from any other phone or computer: a strap only talks to one at a time. Tap it in the list; **Seguir** is enabled once a heart rate arrives. «Hacer la prueba sin pulsómetro» runs it without one.
2. **Prepara la salida.** Choose the lap length (200, 250, 300 or 400 m; remembered on the phone) and press **Empezar**. There is a 10-s countdown, with beeps at 3, 2 and 1, to put the phone in the pocket and go to the line. The screen stays on.
3. **Corre.** A long beep is the start. The phone beeps and vibrates every minute, and at 12 min gives a long beep plus a notification (which sounds even with the screen off). While running, taps do nothing and back does nothing; the test can only be stopped by holding «Mantén pulsado para detener» (saved as stopped, incident «No completado» by default).
4. **¡Tiempo!** Type the complete laps and the metres of the last lap; the distance appears. Then the effort (0-10), incidents and notes, and **Guardar**. The heart rate keeps being recorded for 2 min of recovery, or until **Guardar**.

## Data

Table `cooper_tests`, one row per test: start (the «go») and end, `status` (`done` at 12 min, `stopped` before), lap length, laps, extra metres, distance, effort, incident, notes, the strap's name and Bluetooth id, mean, maximum and final (last 10 s) heart rate during the test, and `hr_json`: every measurement from the countdown to the end of the recovery as `[seconds from the go, bpm, [RR intervals in ms]]` (negative seconds during the countdown).

REDCap: repeating instrument `healthy_tracker`, `entry_type = 7`, sent in its own request (like the bed test), so a project without these fields still receives everything else. Fields (data dictionary v8 of RUN4HEALTH):

| Field | Type | Values |
|---|---|---|
| `cooper_start`, `cooper_end` | datetime_seconds_ymd | The go and the end |
| `cooper_status` | radio | 1 completed (12 min), 2 stopped |
| `cooper_lap_m`, `cooper_laps`, `cooper_extra_m`, `cooper_distance_m` | number / integer | Lap length, complete laps, extra metres, total distance |
| `cooper_vo2max` | calc (REDCap) | (distance − 504.9) / 44.73, ml/kg/min |
| `cooper_rpe` | integer 0-10 | Effort at the end |
| `cooper_incident` | radio | 0 none, 1 stopped by fatigue, 2 pain, 3 not completed |
| `cooper_notes` | notes | |
| `cooper_hr_device` | text | Strap name and id; empty without strap |
| `cooper_hr_mean`, `cooper_hr_max`, `cooper_hr_end` | integer | During the test |
| `cooper_hr_json` | notes | The series above |

Match field for lab_protocol_timer: `cooper_start`. The row also goes in the records file and the Drive upload ([export_format.md](export_format.md)).

## Permissions

Android asks for «Dispositivos cercanos» (Bluetooth scan and connect; location on Android 11 and older) the first time it looks for a strap. iOS asks for Bluetooth. The scan uses `flutter_reactive_ble` (BSD) and reads the Heart Rate Measurement characteristic (0x2A37) directly.
