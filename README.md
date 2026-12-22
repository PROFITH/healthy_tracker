# HealthyTracker

**HealthyTracker** is an offline-first mobile application developed in Flutter/Dart for research protocols focused on physical activity, sedentary behavior, sleep monitoring, and nutritional assessment.

The app can connect to **REDCap (Research Electronic Data Capture)**, by default at the University of Granada (UGR), to retrieve study-specific participant configurations dynamically and sync multi-modal logs (structured survey data, food composition records, plate images, and video recordings). The connection is optional and set inside the app, so the same app serves other projects; without it every record stays on the phone.

---

## Key Features

### 1. Dynamic Onboarding & Study Configuration
- **Persistent Session Binding:** Participants are onboarded via REDCap Record ID or QR code. Once configured, sessions persist across app restarts to prevent accidental data reassignment.
- **Dynamic Module Provisioning:** Automatically enables or disables research modules (`Eating`, `Sleeping`, `Non-Wear`, `Generic Physical Activity`) and configures assigned device lists and shortcuts based on the Day 0 onboarding JSON from REDCap. Without REDCap, the modules and devices are chosen on the first screen.
- **First-Run Tutorial:** After the first screen, a short tutorial explains the prompts, shows each of the participant's forms filled in with an example, and ends by saying they can register anything at any time (see [docs/forms.md](docs/forms.md#tutorial)).
- **Made for the participant:** The home screen shows what they registered today and four big buttons (**Comida**, **Sueño**, **Actividad**, **Sin dispositivo**); the forms are short questions with one-tap options and a perceived-effort scale; the theme can be light, dark or the phone's. Everything the research team sets lives under menu → **Ajustes del estudio** (see [docs/study_setup.md](docs/study_setup.md)).

### 2. Offline-First Architecture & Local Databases (SQLite)
- **Compendium of Physical Activities:** Embedded local database mapping activities to standard 5-digit codes, categories, descriptions in Spanish, and MET values.
- **BEDCA Food Database:** Spanish Food Composition Database (*Base de Datos Española de Composición de Alimentos*) embedded locally for instant offline item search and dietary intake estimation.

### 3. Comprehensive Logging Modules
- **Eating (Dietary Intake):** Log meals (breakfast, lunch, snacks, etc.), search BEDCA foods with gram weights, scan barcodes via Open Food Facts Spain, and capture plate photos via camera (photo and foods optional: the time and the meal type come first).
- **Sleeping (Rest & Recovery):** Record nocturnal sleep and daytime naps, timestamps (onset/wake), subjective quality ratings, and whether all devices are on at night.
- **Generic Physical Activity:** Filter authorized study activities, set Borg Rating of Perceived Exertion (RPE 0–10), and optionally record/upload validation videos (up to 5 minutes) via camera or gallery.
- **Non-Wear Time (Code 00000):** Track sensor removal periods across assigned devices (e.g., wrist, thigh), removal rationale (mandatory vs. discomfort), and concurrent replacement activities; the end-of-day prompt also asks whether any device was taken off.
- **Chest-strap days (optional):** The app draws two free-living days (one weekday, one weekend day) on which the participant wears the Polar H10 all day; each day can be swapped once for another of the same type, with reminders only the evening before and that morning, and heart rate and RR intervals are recorded to a CSV per day. See [docs/strap_days.md](docs/strap_days.md).
- **Random Prompts (EMA, optional):** Stratified random notifications during the free-living days ask "What were you doing at HH:MM?" (the time the prompt fired), with 8 quick activity buttons that follow the participant's use, the full Compendium, and the start and end of that activity or "still doing it"; an end-of-day prompt at 22:30 asks about exercise and devices taken off. The notification stays in the tray until it is answered or its time runs out (1 hour by default). Set in the app; see [docs/ema.md](docs/ema.md).

### 4. Robust Two-Phase REDCap Synchronization (optional)
- **Tabular Data Payload:** Batches all pending SQLite records into repeated instrument instances (`healthy_tracker`) under the records event (Day 8 by default; none in a classic project).
- **Multipart Media Uploads:** Uploads captured plate photos (`meal_photo`) and activity videos (`act_video`) with extended network timeouts and transaction safety (`is_synced` flag). A photo lost to the connection goes with the next upload.
- **By itself:** When the app opens, after each form or prompt and, on Android, about every 3 hours with the app closed. ⟳ sends at once. Sending the same record twice does not duplicate it. See [docs/study_setup.md](docs/study_setup.md#automatic-sending).

### 5. When the phone cannot reach REDCap
- **Upload to Google Drive (optional):** The phone sends what has not left it yet, with its photos, to the study's Google Drive folder through a small Apps Script that can only save files there; lab_protocol_timer sends the folder to REDCap from a computer, skipping what REDCap already has. The connection sits beside the REDCap one, on the first screen and in **Ajustes del estudio** → **Conexiones**. See [docs/drive_upload.md](docs/drive_upload.md).
- **Export to a file:** Home screen menu → **Ajustes del estudio** → **Exportar registros a un archivo** saves everything not yet in REDCap, with its photos, in `Download/healthy_tracker`, to copy by cable and send with lab_protocol_timer. Format: [docs/export_format.md](docs/export_format.md).
- **Photos kept by the app:** Meal photos are copied into the app's own storage when the form is saved (`fotos_comidas`), because the system may empty the cache where the camera leaves them before they reach REDCap. Photos of earlier versions still in the cache are copied at start-up.

---

## Prerequisites & Setup

### Environment Requirements
- **Flutter SDK:** `^3.12.0` or higher
- **Dart SDK:** Included with Flutter
- **Android Studio / VS Code** with Flutter & Dart extensions
- **Platform Target:** Android (API Level 21+) / iOS (12.0+)

### Dependencies
Key packages defined in `pubspec.yaml`:
- `sqflite` & `path`: Embedded SQLite database management.
- `http`: REST API communication with REDCap.
- `shared_preferences`: Persistent local session management.
- `image_picker`: Photo and video capture (meal plates and exercise recordings).
- `mobile_scanner`: Barcode scanning for food packaging.

---

## Getting Started

### 1. Clone the repository
```bash
git clone [https://github.com/PROFITH/healthy_tracker.git](https://github.com/PROFITH/healthy_tracker.git)
cd healthy_tracker
```

### 2. Install dependencies
```bash
flutter pub get
```

### 3. Run the application

```bash
flutter run
# APK for a participant's phone:
flutter build apk --release
```

REDCap is optional. Without a connection the app works offline and keeps every record on the phone; the sync button then says how many records are waiting and offers to set up the connection, and sends them all once it exists. What the research team sets on each phone, and where, is in [docs/study_setup.md](docs/study_setup.md).

The connection is set inside the app, on the first screen (**Conectar** on the REDCap card) or later from the home screen menu → **Ajustes del estudio** → **Conexiones**:

- **API URL**: `https://minerva.ugr.es/api/` by default, the address the UGR gives for its REDCap. It must be `https://`; `https://` and `api/` are added when missing. It also answers from outside the UGR network (`redcap.ugr.es` does not exist). When it cannot be reached, the records stay on the phone and the error says why; the [upload to Google Drive](docs/drive_upload.md) and the export to a file are the alternatives.
- **Token**: the project's API token (32 hexadecimal characters), pasted or typed. It is stored only on the phone (SharedPreferences, private to the app; Android backup is off), always shown masked (`••••` and the last 4 characters) and never written in the code. **Quitar token** removes it.
- **Probar conexión** reads the project title and, in a longitudinal project, its events, to choose from a list the event with the participant's configuration (Day 0 by default) and the event where the records are saved (Day 8 by default). A classic project (no events) leaves both empty.
- When a call fails, **Probar conexión**, the first screen and the sync button say why in plain Spanish (server not found from this network, no answer, certificate not recognised, request blocked before reaching REDCap, token rejected...) with the technical detail underneath. A sync that cannot read the last instance in REDCap sends nothing, so it never overwrites earlier instances; the records wait on the phone.
- REDCap calls trust the system's root certificates plus HARICA's two 2021 roots (`lib/core/network/redcap_client.dart`). European universities' certificates depend on them since 2025 (GÉANT TCS, including `minerva.ugr.es`), and Flutter on Android only reads `/system/etc/security/cacerts`, which changes only with system updates (Android 14 and later update their roots elsewhere), so many phones lack newer roots.

To use the app in another project, change these on the phone; nothing has to be rebuilt. `--dart-define=REDCAP_URL=...` and `--dart-define=REDCAP_TOKEN=...` remain as optional fallbacks for a build that already carries a project: anything saved in the app takes precedence, and **Quitar token** also stops a build-time token from being used.

With REDCap, the participant's record needs the `onboarding_config` form of the Day 0 event filled in (forms enabled and the devices for the non-wear log) before the app's first start. Without REDCap, or if that download fails (**Empezar sin REDCap**), the forms and devices are chosen on the first screen. On Android, sleep times come from the phone once the participant allows **Acceso a datos de uso** (see [docs/forms.md](docs/forms.md)); prompts are set in the app (see [docs/ema.md](docs/ema.md)).

---

## License

This project is licensed under the [Apache License 2.0](LICENSE).

```text
Copyright 2026 Universidad de Granada (UGR) - RUN4HEALTH Project
```

---

## Funding & Research

Developed as part of the RUN4HEALTH project, funded by the Universidad de Granada (UGR).