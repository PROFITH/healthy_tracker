# Upload to Google Drive

The UGR's REDCap only accepts connections from the UGR network or its VPN, so the phones cannot send their records from home. With the **Google Drive** connection set up, each phone sends what has not left it yet, with its photos, to a Google Drive folder of the study; lab_protocol_timer sends that folder to REDCap from a computer with the VPN.

```
phone ──HTTPS──▶ Apps Script web app (study account) ──▶ Drive folder / <participant> / healthy_tracker_….json
                                                                │ Drive for desktop
                                                                ▼
                                    lab_protocol_timer «Enviar a REDCap los registros del móvil…» ──VPN──▶ REDCap
```

## What the phone does

- It sends when the app opens or comes back to the foreground (at most every 5 minutes), when a form or a prompt is closed (unless it tried less than 30 seconds before), and with ⟳, which then sends to Drive instead of REDCap and says what went. With nothing new it contacts no one.
- Each upload is one or more files in the [records format](export_format.md), with up to 15 MB of photos and videos each. A record is marked as exported only after the script answers that it saved its file; without internet, or with any error, the records stay on the phone for the next upload and nothing is lost. Photos or videos over 15 MB are left out (their rows go) and come with **Exportar registros a un archivo**.
- The phone only knows the script's address and a key. The script can only save files in its folder: it cannot list or return them, so the address and the key do not give access to the data. The phone does not need the REDCap token.

## Setting up the script (once per study)

With the study's Google account (for the UGR, the `@go.ugr.es` account; ask the UGR's data protection officer whether the study's data may be kept there):

1. In Google Drive, create the folder for the files (for example `RUN4HEALTH_healthy_tracker`) and copy its ID: what follows `/folders/` in its address.
2. Go to [script.google.com](https://script.google.com) → **Nuevo proyecto**, and paste the whole of [`tools/drive_upload/Code.gs`](../tools/drive_upload/Code.gs) in place of the sample code.
3. Paste the folder ID in `FOLDER_ID`. Choose `generarClave` next to **Ejecutar**, run it and copy the key shown in the execution log into `KEY`. Save.
4. Run `comprobarCarpeta` and accept the permissions it asks for (Drive). The log shows the folder's name.
5. **Implementar** → **Nueva implementación** → type **Aplicación web**: **Ejecutar como**: *Yo*; **Quién tiene acceso**: *Cualquier usuario*. Copy the web app address (it ends in `/exec`). If *Cualquier usuario* is not offered, the university's Google administrators do not allow it, and the phones cannot upload; until it is allowed, use **Exportar registros a un archivo**.
6. The study link is that address followed by `?key=` and the key: `https://script.google.com/macros/s/…/exec?key=…`. Treat it like a password: it lets anyone save files in the folder (not read them). To make a QR code of it without sending it anywhere, in Chrome on the computer: right-click on any page → **Crear código QR para esta página**, replace the text with the link and download the image.

After a change to the script, **Implementar** → **Gestionar implementaciones** → edit the same deployment → **Versión: nueva**, so the address stays the same. A new key means setting the phones again.

## Setting up a phone

On the first screen, or from the home screen menu → **Ajustes del estudio** → **Conexiones**, the Google Drive card sits beside the REDCap one: **Conectar** → **Conexión con Google Drive** → **Escanear el código QR del estudio** (or paste the study link; the address and the key fill in) → **Probar envío**, which must answer with the folder's name → **Guardar**. The card then shows `Conectado` and the last upload. **Quitar la conexión con Google Drive** turns it off; ⟳ then sends to REDCap again (if connected). The screen carries no explanation text, because the app is for the participant; this page and [study_setup.md](study_setup.md) are the reference for the team.

## On the computer

1. Install [Google Drive for desktop](https://www.google.com/drive/download/) and sign in with the study account. The folder appears in the Drive unit (on Windows, `G:\Mi unidad\RUN4HEALTH_healthy_tracker`), with one subfolder per participant.
2. With the VPN on, lab_protocol_timer → **Enviar a REDCap los registros del móvil (healthy_tracker)…** → choose the folder. Every `healthy_tracker_*.json` not yet sent, in any subfolder, goes to REDCap: rows REDCap already has are skipped, photos go to their instance, and each file fully sent is renamed `…_enviado_<date>.json` (also in Drive). A file with an error stays as it was; pressing the button again sends what is missing and repeats nothing.

Files copied from a phone by cable (**Exportar registros a un archivo**, in `Download/healthy_tracker`) are sent the same way: copy them to any folder and choose it.

## Testing the script

The script's logic was tested with a local harness simulating `DriveApp` (key, test mode, file name and format checks, one subfolder per participant, `_2` for a repeated name). The phone side is covered by `test/unit/drive_upload_test.dart` and `test/widget/drive_export_screens_test.dart` with a simulated script that answers as Google does (a redirect to the answer, fetched with GET).
