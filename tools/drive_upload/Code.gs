/**
 * healthy_tracker → Google Drive.
 *
 * Recibe los archivos de registros que envían los móviles (healthy_tracker,
 * «Envío a Google Drive») y los guarda en una carpeta de Drive, con una
 * subcarpeta por participante. lab_protocol_timer los pasa después a REDCap
 * desde el ordenador.
 *
 * Solo sabe guardar: no lista ni devuelve los archivos de la carpeta, así que con la
 * dirección y la clave que lleva el móvil no se pueden leer los datos.
 *
 * Cómo ponerlo en marcha (docs/drive_upload.md):
 * 1. Pega en FOLDER_ID el identificador de la carpeta (lo que va detrás de
 *    /folders/ en su dirección) y ejecuta generarClave: copia en KEY la clave
 *    que sale en el registro de ejecución.
 * 2. Ejecuta comprobarCarpeta y acepta los permisos que pide.
 * 3. Implementar → Nueva implementación → Aplicación web, con «Ejecutar
 *    como: yo» y «Quién tiene acceso: Cualquier usuario». En el móvil se
 *    pone el enlace del estudio, la dirección que termina en /exec seguida de
 *    ?key= y la clave (pegado o como código QR).
 */

// Carpeta de Drive donde se guardan los archivos.
const FOLDER_ID = 'PEGA_AQUI_EL_ID_DE_LA_CARPETA';

// Clave del estudio: la misma que en «Envío a Google Drive» del móvil.
const KEY = 'PEGA_AQUI_LA_CLAVE';

// healthy_tracker_<participante>_<fecha>_<hora>.json
const NAME = /^healthy_tracker_[A-Za-z0-9_-]+_\d{8}_\d{6}\.json$/;

// Drive no acepta archivos de más de 50 MB desde un script.
const MAX_CHARS = 45 * 1024 * 1024;

function doPost(e) {
  try {
    const params = (e && e.parameter) || {};
    if (KEY.indexOf('PEGA_AQUI') === 0 || FOLDER_ID.indexOf('PEGA_AQUI') === 0) {
      return reply_(false, 'sin_configurar', 'Falta poner FOLDER_ID y KEY en el script.');
    }
    if (params.key !== KEY) return reply_(false, 'clave', 'La clave no es la de este estudio.');
    const root = DriveApp.getFolderById(FOLDER_ID);
    if (params.test === '1') return reply_(true, 'prueba', 'Conexión correcta con la carpeta «' + root.getName() + '».');

    const name = String(params.name || '');
    if (!NAME.test(name)) return reply_(false, 'nombre', 'El nombre del archivo no es de healthy_tracker.');
    const body = e.postData && e.postData.contents;
    if (!body) return reply_(false, 'vacio', 'No ha llegado el archivo.');
    if (body.length > MAX_CHARS) return reply_(false, 'grande', 'El archivo es demasiado grande.');
    if (body.slice(0, 200).indexOf('"format":"healthy_tracker_export"') < 0) {
      return reply_(false, 'formato', 'No es un archivo de registros de healthy_tracker.');
    }

    const participant = String(params.participant || 'sin_codigo').replace(/[^A-Za-z0-9_-]/g, '_');
    return reply_(true, 'guardado', save_(root, participant, name, body));
  } catch (err) {
    return reply_(false, 'error', String(err));
  }
}

/**
 * Guarda el archivo en la subcarpeta del participante (creada si falta) y
 * devuelve su nombre. Nunca pisa otro: si ya hay uno con ese nombre, este
 * lleva _2, _3... (lab_protocol_timer no repite en REDCap lo que ya tiene).
 */
function save_(root, participant, name, body) {
  const lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try {
    const found = root.getFoldersByName(participant);
    const folder = found.hasNext() ? found.next() : root.createFolder(participant);
    let free = name;
    for (let n = 2; folder.getFilesByName(free).hasNext(); n++) {
      free = name.replace(/\.json$/, '_' + n + '.json');
    }
    folder.createFile(Utilities.newBlob(body, 'application/json', free));
    return free;
  } finally {
    lock.releaseLock();
  }
}

function reply_(ok, code, message) {
  return ContentService.createTextOutput(JSON.stringify({ ok: ok, code: code, message: message }))
    .setMimeType(ContentService.MimeType.JSON);
}

/** Escribe en el registro de ejecución una clave nueva para KEY. */
function generarClave() {
  Logger.log((Utilities.getUuid() + Utilities.getUuid()).replace(/-/g, ''));
}

/** Comprueba que la carpeta existe y pide los permisos de Drive. */
function comprobarCarpeta() {
  Logger.log('Carpeta: ' + DriveApp.getFolderById(FOLDER_ID).getName());
}
