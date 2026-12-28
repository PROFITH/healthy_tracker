# Changelog

All notable changes to the **HealthyTracker** project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

## [1.1.1] - 2026-12-28

### Added (22/12/2026)
- The version in use (`v1.1.1`) is shown in small print in the bottom left corner of the set-up screen and of the home screen, in a strip of its own that covers nothing.
- **Records are sent to REDCap by themselves**, without ⟳: when the app opens or comes back to the screen (at most every 5 minutes), when a form or a prompt is closed and, on Android, about every 3 hours with the app closed and a connection (Android may delay it to save battery). An iPhone sends only while the app is in use. With Google Drive connected they go there, as before, now also with the app closed. The REDCap card in **Conexiones** shows when something was last sent.

### Fixed (22/12/2026)
- Sending again no longer duplicates rows in REDCap when an earlier answer was lost: a row that is already there keeps its instance.
- A meal photo that did not reach REDCap because the connection failed is sent again with the next upload (before, its record counted as sent). One that REDCap rejects is not repeated.
- Documentation: the UGR's REDCap also answers from outside its network, without VPN.

## [1.1.0] - 2026-12-01

### Changed (01/12/2026)
- **Non-wear devices**: the proposed list at set-up is now the RUN4HEALTH free-living set, `Muñeca, Muslo, Tobillo izquierdo, Tobillo derecho` (also when REDCap has none of `device_1`-`device_6`).
- **Ajustes del estudio → Dispositivos que lleva**: the study team changes the device list on the phone without setting the participant up again («Poner los del protocolo» fills in the four). Typed lists drop empty and repeated names.

### Added (12/11/2026)
- **Up to six non-wear devices** from `onboarding_config` (`device_5`, `device_6`, dictionary v10). lab_protocol_timer 1.5.0 fills `device_1`-`device_6` and their references at the end of the Day 0 visit, so they are no longer typed in REDCap.

### Build
- Android builds with Gradle 9.3.1 and Android Gradle plugin 9.1.1 (the minimum of the current Flutter stable); the unsigned iOS .ipa is also attached when a release is made by hand.

## [1.0.1] - 2026-11-11

### Fixed (10/11/2026)
- **The home screen had no form buttons** when the participant was set up from REDCap and the `enable_*` fields of `onboarding_config` were left empty: an empty field was read as «No». Now only an explicit «No» (0) turns a form off; empty counts as «Yes», as when starting without REDCap.
- **Ajustes del estudio → Formularios**: the study team turns Comida, Sueño, Actividad and Sin dispositivo on or off on the phone, without setting the participant up again.
- With no form turned on, the home screen says so and opens the settings.

### Changed (UX review, 06/11/2026)
- **Prompt calendar**: 6 a day by default, sleep (08:00 or the first unlock), meals at 15:30 and 21:30, the **Cierre del día** at 22:30 and 2 random prompts; 60 min to answer a random prompt (180 for the rest) and a proposed recall period of 15 min. Phones with the previous defaults saved are moved to the new ones (`EmaConfig.settingsVersion` 3) and prompts that have not fired yet are rebuilt (`EmaService.scheduleVersion` 5).
- **Random prompts ask about one moment**: «¿Qué estabas haciendo a las HH:MM?», the time the prompt fired. Then the activity, and when that activity started and ended (it must include the prompt time) or «Todavía la sigo haciendo» (`ema_ongoing`, end = time of the answer). The notification reads «¿Qué estás haciendo ahora?».
- **8 quick activity buttons** (lying, sitting, standing, walking, running, cycling, housework, weights) in random prompts and **Registrar actividad**, with «Otra actividad» for the full Compendium. They follow the participant's use: a Compendium activity takes the place of the least used button once it is used more, without moving the others.
- **Cierre del día** replaces the exercise prompt: exercise (as before), «¿Te has quitado hoy algún dispositivo?» (a «Sí» opens **Sin dispositivo** after saving) and, with a shoe sensor, how long the shoes were worn (`ema_nonwear_today`, `ema_shoes`).
- **No preselected answers**: effort, what was done and the reason in **Sin dispositivo**, the sleep quality and the exercise intensity start empty and must be tapped; the effort is not asked for «Sentado o tumbado».
- **Sleep**: the number of awakenings is no longer asked (`sleep_interruptions` empty); at night, «¿Llevas puestos todos los dispositivos?» (`sleep_devices_on`, `sleep_devices_missing`); untouched standard times ask «¿Son tus horas?».
- **Meals**: photo and foods optional; saving without a photo asks once.
- **Home screen**: «Día N de D · hoy X de Y avisos contestados», and thanks on the last day.
- **Sleep, usage access**: the card explains Android 13's «ajustes restringidos» (grey switch for apps installed from an APK) and opens the app's settings page to allow them.
- **Strap days**: a third reminder at 23:00 («Al acostarte, termina la banda») and a big «Buscar y conectar la banda» button the first time.
- New REDCap fields (RUN4HEALTH dictionary v9): `ema_ongoing`, `ema_nonwear_today`, `ema_shoes`, `sleep_devices_on`, `sleep_devices_missing`. A project without the two sleep fields still receives the records: the sync sends them again without those fields.

### Added
- **Días de banda** (Ajustes del estudio): the app draws two of the seven free-living days, one weekday and one weekend day, on which the participant wears the chest strap (Polar H10) from waking to bedtime, instead of a random hour every day. Each day can be swapped once for another of the same type (reason and original day kept); reminders only the evening before (21:00) and the morning (08:00). On the day, a home card opens the strap screen: connect the strap, see the pulse, and stop at bedtime. Heart rate and RR intervals go to `banda_<participant>_<YYYYMMDD>.csv` in the app folder, written every 30 s, with reconnection every 30 s if the strap drops, and a foreground service (`connectedDevice`) on Android keeps it running with the screen off. See `docs/strap_days.md`.
- **Prueba de Cooper** (Ajustes del estudio): 12 min guided from the participant's pocket, with the phone connected to the chest strap over Bluetooth (Polar H10 or any standard heart rate strap). Countdown, a beep and vibration every minute, a long beep and a notification at 12 min; the screen stays on and ignores taps, and the test stops early only with a long press. At the end the evaluator types laps and extra metres; the heart rate keeps recording 2 min of recovery. Saved in `cooper_tests` and sent as `entry_type = 7` in its own REDCap request (distance, effort, incident, mean, maximum and final heart rate, and the full series with RR intervals), and in the records file and the Drive upload. See `docs/cooper_test.md`.
- **Prueba de la cama** (Ajustes del estudio): a guided calibration for an accelerometer under the mattress, done the first night at home: minutes with the bed empty, minutes lying still (optionally on each side) and, if the participant wants, the bed partner alone. Each step has a countdown and ends with a sound, a vibration and a notification; the start and end of every phase are saved and sent as `entry_type = 6` in their own REDCap request, and go in the records file and the Drive upload. The home screen offers it until it is done. See `docs/bed_calibration.md`.
- Random prompts (EMA): stratified random schedule per participant from optional Day 0 REDCap fields, local notifications that open a one-tap question with optional effort rating, a home card for an open prompt, and synchronization as `entry_type = 5` in a separate REDCap request. See `docs/ema.md`.
- Upload to Google Drive (first screen, or home screen menu → **Ajustes del estudio** → **Conexiones**, beside REDCap): for phones that cannot reach REDCap, what has not left the phone goes, with its photos, to the study's Drive folder through the Apps Script in `tools/drive_upload/Code.gs`, when the app opens, after each form or prompt and with ⟳; lab_protocol_timer sends the folder to REDCap. The study link (address and key) is pasted or read as a QR code. See `docs/drive_upload.md`.
- **Exportar registros a un archivo** (home screen menu → **Ajustes del estudio**): everything not yet in REDCap, with its photos, in `Download/healthy_tracker`, to copy by cable and send with lab_protocol_timer. Exported records get `exported_at` and ⟳ no longer sends them. Format in `docs/export_format.md`.
- Home screen for the participant: a card with what they registered today, four big buttons (**Comida**, **Sueño**, **Actividad**, **Sin dispositivo**) and a reminder that nothing has to wait for a prompt. The menu keeps only **Ver tutorial**, **Tema claro u oscuro** and **Ajustes del estudio**.
- **Ajustes del estudio** gathers what the research team sets: the two connections (REDCap and Google Drive, side by side with their status, also on the first screen), **Ajustes de avisos**, **Comprobar avisos** and **Exportar registros a un archivo**. `docs/study_setup.md` explains each step for study administrators.
- Light or dark theme (**Tema claro u oscuro**: as the phone, light or dark), stored on the phone; every screen reads well in both.
- Open prompts appear on the home screen as «Por contestar» cards with the prompt time and the time left.

### Changed
- Prompts can be answered for 2 hours («¿Qué estabas haciendo?» and the last prompt; 15 to 240 minutes in the settings, phones with the old default of 30 are moved to 120) and the notification stays in the tray until it is answered or its time runs out; the proposed recall period counts back from the time the prompt fired.
- The forms are short questions with one-tap options: devices, what was done and why as chips (the stored REDCap values are unchanged), a perceived-effort scale with the label of each value, recent activities one tap away, and one **Guardar** button. Titles: **Registrar comida**, **Registrar sueño**, **Registrar actividad**, **Me he quitado el dispositivo**.
- The tutorial is short: the prompts, each form filled in with an example (without explanations under every section) and, at the end, that the participant can register anything at any time. The welcome page is gone.
- The Google Drive screen («Conexión con Google Drive») no longer explains the route; that is in the docs for the team.

### Fixed
- The labels of every chip (devices, what was done, reasons, meal types, prompt answers) were drawn white in both themes, so they could not be read in the light theme: the theme's chip style only set a font size, and Flutter uses that style instead of its own defaults, colour included. The style now gives the label its colour in both themes.
- Opening the database from several places at once (the home screen's summary, prompts and Drive upload) no longer fails the migration with «duplicate column».
- Notifications are now initialized at start-up, and Android registers the receivers that deliver scheduled notifications and restore them after a reboot.
- The time zone for scheduled notifications is set to Europe/Madrid instead of the `timezone` package default (UTC).
- Android no longer backs up or restores app data, so reinstalling the app starts without a participant instead of restoring the previous participant ID and records.
- REDCap connection failures say why in plain Spanish (server not found from this network, no answer, certificate not recognised, request blocked before reaching REDCap, token rejected) with the technical detail, in **Probar conexión**, on the first screen and after the sync button, which no longer reports «Sincronización completada» when nothing could be sent.
- A sync that cannot read the last REDCap instance sends nothing; it used to start at instance 1 and could overwrite earlier records.
- REDCap calls also trust HARICA's 2021 root certificates, used by European university servers since 2025 and missing from the store Flutter reads on many Android phones.
- The default REDCap address is the one the UGR gives for its REDCap, `https://minerva.ugr.es/api/`, instead of `redcap.ugr.es`, which does not resolve outside the UGR network. Both only accept connections from the UGR network or its VPN.
- Meal photos are copied into the app's own storage when the form is saved; they used to stay in the cache, which the system may empty before the photo reaches REDCap. Unsent photos still in the cache are copied at start-up.

## [1.0.0] - 2026-08-22

### Initial Release

Initial public release of **HealthyTracker**, an offline-first mobile application for physical activity, sleep, and nutritional research protocols integrated with REDCap at the Universidad de Granada (RUN4HEALTH project).

- **Dynamic Study Provisioning & Session Persistence**:
  - Participant setup via REDCap Record ID.
  - Persistent local session storage using `SharedPreferences` to ensure seamless auto-login and prevent accidental ID switching.
  - Dynamic enabling/disabling of study modules (`Eating`, `Sleeping`, `Non-Wear`, `Generic Activity`) based on Day 0 REDCap JSON configuration.

- **Offline-First Storage & Embedded Databases**:
  - Local SQLite databases embedding the Spanish Food Composition Database (BEDCA) and the Compendium of Physical Activities.
  - Transaction-safe local logging queues (`is_synced` flag) allowing full offline data collection.

- **Research Logging Modules**:
  - **Eating Form**: Dietary intake logging with BEDCA search, portion weights, plate photo capture, and barcode scanner integration (Open Food Facts Spain).
  - **Sleeping Form**: Nocturnal sleep and daytime nap logs with timestamps, subjective quality ratings, and awakening counts.
  - **Generic Physical Activity Form**: Activity selection filtered by study configuration, Borg RPE scale (0–10), and optional exercise validation video recording (up to 5 minutes).
  - **Non-Wear Time Form**: Multi-device sensor removal tracking, reason classification, and replacement activity logging.

- **Two-Phase REDCap REST API Synchronization**:
  - Calculation of sequential repeated instances (`healthy_tracker` instrument).
  - Batch tabular JSON import followed by multipart uploads for plate photos (`meal_photo`) and exercise videos (`act_video`).

- **Project Metadata & Governance**:
  - Open-source release under the Apache 2.0 License.
  - Automated widget testing and repository documentation (`README.md`, `CHANGELOG.md`).