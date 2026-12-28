# Study setup (for the research team)

What the research team does on each phone, and where it is in the app. The participant only sees the home screen, the forms, the prompts and the tutorial; everything the team sets is on the first screen or under the home screen menu (⋮) → **Ajustes del estudio**, which the participant never needs to open.

## First screen («Empezar el estudio»)

1. **Código de participante**: the participant's code, which is the REDCap record ID: the prefix of the study and a number of three digits, with nothing between them (for example `R4H001`). It is the same code as in lab_protocol_timer, in the folders and in the file names. With REDCap connected the record must already exist: a code written another way (`R4H_001`, `1`) is another record, and the screen says it could not be found.
2. **Conexiones (opcional)**: two cards at the same level, **REDCap** and **Google Drive**, each with **Conectar** and its status (`Sin conectar`, or a summary once connected). Set one, both or none here; they can also be set later (see below).
3. With REDCap connected, **Descargar la configuración y empezar** reads the participant's `onboarding_config` (Day 0 event): which forms are on and the non-wear devices. If the download fails, the screen says why and **Empezar sin REDCap** lets you choose them on the phone.
4. Without REDCap, choose the forms, check the devices (proposed: `Muñeca, Muslo, Tobillo izquierdo, Tobillo derecho`, the RUN4HEALTH free-living set; separated by commas) and press **Empezar el estudio**. With REDCap and none of `device_1`-`device_6`, the same four are used.
   - To change the devices later without setting the participant up again: **Ajustes del estudio → Formularios → Dispositivos que lleva** (**Poner los del protocolo** fills in the four). Records already saved keep the device names they had. Shoe sensors (names with «zapato», «calzado», «shoe», «pie») are not listed in «Sin dispositivo»; they are asked about in the cierre del día.

The tutorial (**Cómo usar la app**) opens once after this screen. Go through it with the participant; they can reopen it from the menu → **Ver tutorial**.

## Automatic sending

The participant does not need to press ⟳. New records go through the connection that is set:

- when the app opens or comes back to the screen, at most every 5 minutes;
- when a form or a prompt is closed;
- on Android, about every 3 hours with the app closed and a connection. Android decides the exact moment and spaces it out when the phone is idle or saving battery. A phone where the app was force-stopped in Settings sends nothing until it is opened again.

An iPhone sends only while the app is in use: iOS does not guarantee any background time. The daily prompts already open the app several times a day.

If a sending fails, nobody is told: the records wait on the phone for the next one. **Conexiones** shows when something was last sent.

## Connections (Ajustes del estudio → Conexiones)

Both routes get the records to REDCap. They are two options at the same level: set the one the study uses, or both.

| | REDCap | Google Drive |
|---|---|---|
| For | Phones that send straight to REDCap (the UGR's answers from any network) | Studies that keep the REDCap token off the phones |
| What you need | The API URL (`https://minerva.ugr.es/api/` by default) and the project's API token | The study link (script address + key), pasted or read as a QR code; see [drive_upload.md](drive_upload.md) for the script |
| Where | **Conectar** on the REDCap card → **Conexión con REDCap**: paste the token, **Probar conexión** (it reads the project and its events), choose the configuration and records events, **Guardar** | **Conectar** on the Google Drive card → **Conexión con Google Drive**: **Escanear el código QR del estudio** or paste the link, **Probar envío** (it must answer with the folder's name), **Guardar** |
| Who sends | The phone, by itself and with ⟳ | The phone, by itself and with ⟳; then lab_protocol_timer sends the Drive folder to REDCap from a computer |
| Turn off | **Quitar token** | **Quitar la conexión con Google Drive** |

What ⟳ does with each combination (the line under the two cards says it):

- **Google Drive connected** (with or without REDCap): ⟳ sends to Google Drive. Records never go to REDCap straight from the phone; lab_protocol_timer takes them there.
- **Only REDCap connected**: ⟳ sends to REDCap.
- **Neither**: everything stays on the phone. ⟳ says how many records are waiting and offers **Ajustes del estudio** to connect; they are sent as soon as a connection exists. **Exportar registros a un archivo** gets them out by cable meanwhile.

The REDCap screens are for the team: tokens are shown masked and are never written in the code. The Google Drive screen has no explanation text on purpose (the app is for the participant); this page and [drive_upload.md](drive_upload.md) are the reference.

## Prompts (Ajustes del estudio → Avisos)

- **Ajustes de avisos**: prompts on or off, total per day, times of the fixed prompts, days, minimum gap, time to answer (2 h for «¿Qué estabas haciendo?», 3 h for sleep, meal and exercise, by default) and the proposed recall period. Saving rebuilds the prompts that have not fired yet. Details in [ema.md](ema.md).
- **Comprobar avisos**: whether notifications and exact alarms are allowed, how many prompts are scheduled, a test notification, a real test prompt in one minute and the unlock test. Do this at the Day 0 visit with the participant.

## Bed test (Ajustes del estudio → Prueba de la cama)

For studies with an accelerometer under the mattress: turn on **Prueba de la cama** and the home screen asks the participant to do it the first night at home (empty bed, then lying still; optionally both sides and the bed partner). **Hacer la prueba ahora** shows it at the Day 0 visit. Details and REDCap fields in [bed_calibration.md](bed_calibration.md).


## Cooper test (Ajustes del estudio → Prueba de Cooper)

For a 12-min run on the track with the participant's phone in the pocket, connected to their chest strap (Polar H10 or any strap with the standard heart rate service). The evaluator opens it at the visit. Details and REDCap fields in [cooper_test.md](cooper_test.md).
## Data (Ajustes del estudio → Datos)

- **Exportar registros a un archivo**: everything not yet in REDCap, with its photos, in `Download/healthy_tracker`, to copy by cable and send with lab_protocol_timer. Format in [export_format.md](export_format.md).

## Theme

Menu → **Tema claro u oscuro**: **Como el teléfono** (default), **Claro** or **Oscuro**. It is the participant's choice and is stored on the phone (`theme_mode`).

## Day 0 visit, step by step

1. Install the APK and open the app.
2. Type the participant code. Connect Google Drive (scan the study QR code) and/or REDCap, and start.
3. Go through the tutorial with the participant: the prompts, each form, and that they can register anything at any time from the home screen.
4. Menu → **Ajustes del estudio** → **Comprobar avisos**: allow notifications and exact alarms, run the test prompt. On Android, open the sleep form once and allow **Acceso a datos de uso**, so bed and wake times are proposed from the phone ([forms.md](forms.md#sleep)).
   - On Android 13 or later, with the app installed from an APK, the switch is grey («Controlado por ajustes restringidos»). Tap it once, then **Ajustes → Aplicaciones → healthy_tracker → ⋮ → Permitir ajustes restringidos** (the card's **Abrir la ficha de la app** goes there; the phone asks for its PIN or fingerprint), and go back to **Dar permiso**. Installing with `adb install` or from a store avoids the restriction.
5. Register something with them (a meal, for example) and check that ⟳ sends it, or that the file appears in the Drive folder.
