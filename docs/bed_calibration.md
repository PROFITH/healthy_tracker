# Bed test («Prueba de la cama»)

A guided calibration for an accelerometer placed under the participant's mattress (Parmay Matrix or Axivity), used to detect time in bed during the free-living week. The participant does it the first night at home, with the sensor already in place: a few minutes with the bed empty and a few lying in their usual position. The start and end of each phase tell the analysis what the signal looks like with the bed empty and with the person on it, so the detection does not depend on one mattress or one body weight.

## Turning it on (Ajustes del estudio → Prueba de la cama)

| Setting | Default | What it does |
|---|---|---|
| **Prueba de la cama** | off | When on, the home screen shows a «Prueba de la cama» card until a complete test (empty and lying phases done) is saved. |
| **Cama vacía** | 10 min | Time with nobody touching the bed. |
| **Tumbado** | 10 min | Time lying still in the usual position. |
| **Tumbado de los dos lados** | off | Splits the lying time: half on the left side, half on the right (for side sleepers). |
| **Paso de la pareja** | on | 5 min with the bed partner alone on their side, to see how much reaches the sensor. The participant can skip it («No duermo acompañado»). |
| **Hacer la prueba ahora** | | Opens the test (to show it at the Day 0 visit or to repeat it). |

The settings are stored on the phone (`bed_calibration_settings` in shared preferences), not in REDCap.

## The test

1. Intro: check the sensor is under the mattress, on the participant's side, at chest height; keep the phone's sound on.
2. Each step starts when the participant presses **Empezar** (for the lying steps, once they are in position), shows a countdown and ends with a sound, a vibration and a notification (so it works with the screen off). A phase ends at its planned time even if the app notices later.
3. **Dejar** (or back) asks for confirmation; finished phases are kept and the running one is saved as `cancelled`.

## Data

Table `bed_calibrations`, one row per phase: `run_start` (groups the phases of one test), `phase`, `start_time`, `end_time`, `status`.

REDCap: repeating instrument `healthy_tracker`, `entry_type = 6`, sent in its own request (like the prompts) so a project without these fields still receives everything else. Add the choice `6, Prueba de la cama` to `entry_type` and these fields to the data dictionary:

| Field | Type | Values |
|---|---|---|
| `bedcal_phase` | text | `vacia`, `tumbado`, `tumbado_izq`, `tumbado_der`, `pareja` |
| `bedcal_start` | datetime_seconds_ymd | Phase start |
| `bedcal_end` | datetime_seconds_ymd | Phase end |
| `bedcal_status` | text | `done`, `skipped`, `cancelled` |
| `bedcal_run` | datetime_seconds_ymd | Start of the test the phase belongs to |

Match fields for lab_protocol_timer: `bedcal_phase` and `bedcal_start`. The rows also go in the records file and the Drive upload (`docs/export_format.md`).

## Analysis

`tiempo_en_cama.R` (project folder `2026_mineco/software/sueno_cama/`) reads the export file, takes the `done` phases and fixes the empty-bed tilt and noise and the lying tilt for each sensor; the empty state is then re-estimated every day from the longest still period between 10:00 and 20:00.
