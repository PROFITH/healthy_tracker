# Records file (`healthy_tracker_export`)

The UGR's REDCap only accepts connections from the UGR network or its VPN, so a participant's phone cannot send from home. The phone can instead write its records to a file, which reaches a computer either through the study's Google Drive folder ([drive_upload.md](drive_upload.md)) or by cable (home screen menu → **Ajustes del estudio** → **Exportar registros a un archivo**). lab_protocol_timer then sends the file to REDCap with **Enviar a REDCap los registros del móvil (healthy_tracker)…**.

## What goes in a file

- Records that have not reached REDCap from the phone (`is_synced = 0`): the four forms and the answered or expired prompts (test prompts never go).
- **Exportar registros a un archivo** includes all of them, also those already sent to Drive, so a cable copy always has everything still on the phone. The upload to Drive sends only what has not left the phone yet (`exported_at IS NULL`), at most 15 MB of photos and videos per file; the rest goes in the next file of the same upload.
- Once a file is safe (saved in Downloads or accepted by the Drive script), its records get `exported_at` and ⟳ no longer sends them to REDCap, so nothing reaches REDCap twice from the phone. lab_protocol_timer skips the rows REDCap already has, so sending a file twice, or the same rows in two files, adds nothing.

## File name

`healthy_tracker_<participant>_<yyyyMMdd>_<HHmmss>.json`, in the phone's local time; characters other than letters, digits, `_` and `-` in the participant code become `_`. The Drive script adds `_2`, `_3`… when the name already exists in the participant's folder. lab_protocol_timer renames a file it has fully sent to `…_enviado_<yyyyMMdd>_<HHmmss>.json`.

## Contents

```json
{
  "format": "healthy_tracker_export",
  "version": 1,
  "participant_id": "R4H_001",
  "created": "2026-10-28T10:15:03.000+01:00",
  "instrument": "healthy_tracker",
  "type_field": "entry_type",
  "match_fields": {"1": ["non_wear_start", "non_wear_end"], "...": []},
  "counts": {"non_wear": 0, "generic": 0, "sleeping": 1, "eating": 1, "ema": 1, "bed": 0, "cooper": 0},
  "rows": [{"record_id": "R4H_001", "redcap_event_name": "da_8__visita_final_arm_1",
            "redcap_repeat_instrument": "healthy_tracker", "entry_type": "4", "meal_time": "2026-10-27 14:05:00", "...": "..."}],
  "files": [{"row": 0, "field": "meal_photo", "name": "comida_20261027_140512.jpg", "size": 482113, "data": "<base64>"}],
  "missing_files": [{"row": 3, "field": "meal_photo", "path": "/data/user/0/…/scaled_1234.jpg"}],
  "skipped_files": [{"row": 5, "field": "act_video", "path": "…", "size": 31457280}]
}
```

| Key | Meaning |
|---|---|
| `format`, `version` | Always `healthy_tracker_export` and `1`. A reader must refuse a version it does not know. |
| `created` | When the file was written, local time with its UTC offset. |
| `rows` | REDCap rows exactly as ⟳ would send them (`RedCapService.logRecord` and `buildEmaRecord`), with the records event (none in a classic project) and **without** `redcap_repeat_instance`: the instance numbers are given when the rows reach REDCap. Prompts first, then non-wear, activities, sleep, meals, bed-test phases and Cooper tests, each by start time. |
| `match_fields` | Per `entry_type`, the fields that identify a row (`RedCapService.matchFields`): 1 non-wear start and end; 2 activity start, end and code; 3 sleep onset and wake; 4 meal start and end; 5 prompt type and scheduled time; 6 bed-test phase and start ([bed_calibration.md](bed_calibration.md)); 7 Cooper test start ([cooper_test.md](cooper_test.md)). |
| `files` | Photos (`meal_photo`) and videos (`act_video`) of the rows, by row index (0-based) and field, in base64. |
| `missing_files` | Photos or videos the phone no longer had. Their rows are in `rows`. |
| `skipped_files` | Only in Drive uploads: photos or videos bigger than 15 MB. Their rows are in `rows`; the files come with **Exportar registros a un archivo**, which has no size limit, and lab_protocol_timer adds them to the rows REDCap already has. |

## How lab_protocol_timer sends a file

1. Checks the format and that the participant exists in REDCap (it never creates a record).
2. Reads the participant's `healthy_tracker` instances in the row's event: their match fields and file fields.
3. Skips each row whose type and match fields (times compared to the minute) are already there, and gives the others the next free instances, in file order.
4. Imports the new rows in batches of 100, then uploads each photo or video to its instance unless REDCap already has a file there.
5. Renames the file `…_enviado_<date>.json` when everything is in REDCap. On any error the file stays as it was and can be sent again.
