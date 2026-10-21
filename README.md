# HealthyTracker

**HealthyTracker** is an offline-first mobile application developed in Flutter/Dart for research protocols focused on physical activity, sedentary behavior, sleep monitoring, and nutritional assessment.

The app interfaces directly with **REDCap (Research Electronic Data Capture)** at the University of Granada (UGR) to retrieve study-specific participant configurations dynamically and sync multi-modal logs (structured survey data, food composition records, plate images, and video recordings).

---

## Key Features

### 1. Dynamic Onboarding & Study Configuration
- **Persistent Session Binding:** Participants are onboarded via REDCap Record ID or QR code. Once configured, sessions persist across app restarts to prevent accidental data reassignment.
- **Dynamic Module Provisioning:** Automatically enables or disables research modules (`Eating`, `Sleeping`, `Non-Wear`, `Generic Physical Activity`) and configures assigned device lists and shortcuts based on the Day 0 onboarding JSON from REDCap.

### 2. Offline-First Architecture & Local Databases (SQLite)
- **Compendium of Physical Activities:** Embedded local database mapping activities to standard 5-digit codes, categories, descriptions in Spanish, and MET values.
- **BEDCA Food Database:** Spanish Food Composition Database (*Base de Datos Española de Composición de Alimentos*) embedded locally for instant offline item search and dietary intake estimation.

### 3. Comprehensive Logging Modules
- **Eating (Dietary Intake):** Log meals (breakfast, lunch, snacks, etc.), search BEDCA foods with gram weights, scan barcodes via Open Food Facts Spain, and capture plate photos via camera.
- **Sleeping (Rest & Recovery):** Record nocturnal sleep and daytime naps, timestamps (onset/wake), subjective quality ratings, and nocturnal awakenings.
- **Generic Physical Activity:** Filter authorized study activities, set Borg Rating of Perceived Exertion (RPE 0–10), and optionally record/upload validation videos (up to 5 minutes) via camera or gallery.
- **Non-Wear Time (Code 00000):** Track sensor removal periods across assigned devices (e.g., wrist, thigh), removal rationale (mandatory vs. discomfort), and concurrent replacement activities.
- **Random Prompts (EMA, optional):** Stratified random notifications during the free-living days ask "What are you doing right now?" (one tap) and an optional effort rating (0–10). Enabled per participant from REDCap; see [docs/ema.md](docs/ema.md).

### 4. Robust Two-Phase REDCap Synchronization
- **Tabular Data Payload:** Batches all pending SQLite records into repeated instrument instances (`healthy_tracker`) under the Day 8 study event.
- **Multipart Media Uploads:** Uploads captured plate photos (`meal_photo`) and activity videos (`act_video`) with extended network timeouts and transaction safety (`is_synced` flag).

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

The REDCap API token is never written in the code: pass it when building (the URL defaults to `https://redcap.ugr.es/api/`; another one with `--dart-define=REDCAP_URL=...`).

```bash
flutter run --dart-define=REDCAP_TOKEN=<project token>
# APK for a participant's phone:
flutter build apk --release --dart-define=REDCAP_TOKEN=<project token>
```

The participant's record needs the `onboarding_config` form of Day 0 filled in REDCap (forms enabled and the devices for the non-wear log) before the app's first start. On Android, sleep times come from the phone once the participant allows **Acceso a datos de uso** (see [docs/forms.md](docs/forms.md)); prompts are set in the app (see [docs/ema.md](docs/ema.md)).

---

## License

This project is licensed under the [Apache License 2.0](LICENSE).

```text
Copyright 2026 Universidad de Granada (UGR) - RUN4HEALTH Project
```

---

## Funding & Research

Developed as part of the RUN4HEALTH project, funded by the Universidad de Granada (UGR).