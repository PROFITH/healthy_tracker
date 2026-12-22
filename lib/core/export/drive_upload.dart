// lib/core/export/drive_upload.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/ema/ema_repository.dart';
import '../network/sync_lock.dart';
import 'records_export.dart';

/// Dirección del script de Google que guarda los archivos en la carpeta de
/// Drive del estudio, y la clave del estudio. Se configuran en la app
/// («Envío a Google Drive»); sin ellas no se envía nada a Drive.
class DriveUploadSettings {
  static const _urlKey = 'drive_upload_url';
  static const _keyKey = 'drive_upload_key';
  static const _lastSentKey = 'drive_upload_last_sent';

  /// La que usa la app. Las pruebas pueden sustituirla.
  static DriveUploadSettings instance = DriveUploadSettings();

  String _url = '';
  String _key = '';
  DateTime? _lastSent;

  String get url => _url;
  String get key => _key;

  /// Último envío que guardó el script.
  DateTime? get lastSent => _lastSent;

  bool get isConfigured => _url.isNotEmpty && _key.isNotEmpty;

  /// Lee lo guardado en el teléfono. Se llama en `main` antes de `runApp`.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _url = prefs.getString(_urlKey) ?? '';
      _key = prefs.getString(_keyKey) ?? '';
      _lastSent = DateTime.tryParse(prefs.getString(_lastSentKey) ?? '');
    } catch (e) {
      debugPrint('No se pudo leer el envío a Google Drive: $e');
    }
  }

  Future<void> save({required String url, required String key}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlKey, url.trim());
    await prefs.setString(_keyKey, key.trim());
    _url = url.trim();
    _key = key.trim();
  }

  /// «Quitar»: el móvil deja de enviar a Drive.
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_urlKey);
    await prefs.remove(_keyKey);
    _url = '';
    _key = '';
  }

  Future<void> markSent(DateTime when) async {
    _lastSent = when;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSentKey, when.toIso8601String());
    } catch (_) {}
  }

  /// La dirección del script tal como se pegó, o null si no es una dirección
  /// https.
  static String? normalizeUrl(String text) {
    final trimmed = text.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null || !uri.isScheme('https') || uri.host.isEmpty) return null;
    return trimmed;
  }

  /// El enlace del estudio, `https://script.google.com/macros/s/…/exec?key=…`
  /// (pegado o leído de un código QR), en dirección y clave. Null si no es una
  /// dirección https o no lleva la clave.
  static ({String url, String key})? parseLink(String text) {
    final uri = Uri.tryParse(text.trim());
    final key = uri?.queryParameters['key']?.trim() ?? '';
    if (uri == null || key.isEmpty || normalizeUrl(uri.toString()) == null) return null;
    final rest = {...uri.queryParameters}..remove('key');
    final base = Uri(scheme: uri.scheme, host: uri.host, port: uri.hasPort ? uri.port : null, path: uri.path);
    return (url: (rest.isEmpty ? base : base.replace(queryParameters: rest)).toString(), key: key);
  }

}

/// Por qué no se pudo enviar a Drive, en español, y el detalle técnico.
class DriveUploadError implements Exception {
  final String message;
  final String? detail;

  const DriveUploadError(this.message, {this.detail});

  @override
  String toString() => detail == null ? message : '$message ($detail)';
}

/// Lo que ha llegado a la carpeta de Drive en un envío.
class DriveUploadResult {
  final int records;
  final int photos;
  final int videos;

  /// Archivos que ha guardado el script.
  final int files;

  /// Fotos o vídeos que ya no estaban en el móvil.
  final int missingFiles;

  /// Fotos o vídeos demasiado grandes para el script: se pasan con
  /// «Exportar registros a un archivo».
  final int skippedFiles;

  const DriveUploadResult({
    this.records = 0,
    this.photos = 0,
    this.videos = 0,
    this.files = 0,
    this.missingFiles = 0,
    this.skippedFiles = 0,
  });
}

/// Envío a una carpeta de Google Drive de los registros que no llegan a
/// REDCap directamente desde el móvil.
///
/// El móvil manda lo nuevo, como un archivo de [RecordsExport], al script de
/// `tools/drive_upload/Code.gs`, que solo sabe guardar archivos en la
/// carpeta: con la dirección y la clave no se puede leer nada. Lo enviado se
/// marca como exportado, y lab_protocol_timer lo pasa después a REDCap desde
/// el ordenador, sin repetir lo que REDCap ya tenga.
class DriveUpload {
  /// Para las pruebas: cliente HTTP simulado (`package:http/testing.dart`).
  @visibleForTesting
  static http.Client? client;

  /// Envíos automáticos (al abrir la app o volver a ella) como mucho cada
  /// [autoInterval].
  static const autoInterval = Duration(minutes: 5);

  /// Fotos y vídeos por archivo: el script no acepta archivos de más de
  /// 45 MB, y en base64 ocupan un tercio más. Las pruebas lo bajan.
  @visibleForTesting
  static int maxBytes = 15 * 1024 * 1024;

  /// Por qué falló el último envío; null si fue bien.
  static DriveUploadError? lastError;

  static DateTime? _lastAttempt;
  static Future<DriveUploadResult>? _running;

  @visibleForTesting
  static void reset() {
    _lastAttempt = null;
    _running = null;
    lastError = null;
  }

  /// Sube lo que aún no ha salido del móvil, en uno o varios archivos. Lanza
  /// [DriveUploadError] si falla; lo enviado antes del fallo queda marcado.
  static Future<DriveUploadResult> uploadNew(String participantId, {DateTime? now, EmaRepository? repository}) {
    return _running ??= SyncLock.run(() => _upload(participantId, now: now, repository: repository))
        .whenComplete(() => _running = null);
  }

  /// Envío automático: si está configurado y el último intento fue hace más
  /// de [minInterval]. Si falla no avisa (queda en [lastError]): los
  /// registros siguen en el móvil para el siguiente.
  static Future<void> maybeUpload(String participantId, {Duration minInterval = autoInterval}) async {
    if (!DriveUploadSettings.instance.isConfigured || _running != null) return;
    final last = _lastAttempt;
    if (last != null && DateTime.now().difference(last) < minInterval) return;
    try {
      await uploadNew(participantId);
    } catch (e) {
      debugPrint('Envío a Google Drive: $e');
    }
  }

  static Future<DriveUploadResult> _upload(String participantId, {DateTime? now, EmaRepository? repository}) async {
    final settings = DriveUploadSettings.instance;
    if (!settings.isConfigured) {
      throw const DriveUploadError('Falta configurar el envío a Google Drive (menú → «Envío a Google Drive»).');
    }
    _lastAttempt = DateTime.now();
    var records = 0, photos = 0, videos = 0, files = 0, missing = 0, skipped = 0;
    try {
      // Como mucho 50 archivos por envío; lo que quede va en el siguiente.
      for (var round = 0; round < 50; round++) {
        final export = await RecordsExport.write(
          participantId,
          onlyNew: true,
          maxBytes: maxBytes,
          now: now ?? DateTime.now(),
          repository: repository,
        );
        try {
          if (export.records == 0) break;
          await _post(settings, participantId, export.file);
          await RecordsExport.markExported(export, now: now);
          await settings.markSent(now ?? DateTime.now());
          records += export.records;
          photos += export.photos;
          videos += export.videos;
          missing += export.missingFiles;
          skipped += export.skippedFiles;
          files++;
          if (export.remaining == 0) break;
        } finally {
          try {
            await export.file.delete();
          } catch (_) {}
        }
      }
      lastError = null;
    } on DriveUploadError catch (e) {
      lastError = e;
      rethrow;
    }
    return DriveUploadResult(
      records: records,
      photos: photos,
      videos: videos,
      files: files,
      missingFiles: missing,
      skippedFiles: skipped,
    );
  }

  /// «Probar envío»: el script contesta sin guardar nada. Devuelve lo que
  /// dice (el nombre de la carpeta) o lanza [DriveUploadError].
  static Future<String> check({required String url, required String key}) async {
    final answer = await _call(_uri(url, {'key': key, 'test': '1'}), const []);
    return answer['message']?.toString() ?? 'Conexión correcta.';
  }

  static Future<void> _post(DriveUploadSettings settings, String participantId, File file) async {
    await _call(
      _uri(settings.url, {'key': settings.key, 'name': p.basename(file.path), 'participant': participantId}),
      await file.readAsBytes(),
    );
  }

  static Uri _uri(String url, Map<String, String> params) {
    final base = Uri.parse(url);
    return base.replace(queryParameters: {...base.queryParameters, ...params});
  }

  /// Envía [body] al script y devuelve su respuesta. Google contesta al POST
  /// con una redirección a la respuesta del script, que se pide con GET.
  static Future<Map<String, dynamic>> _call(Uri uri, List<int> body) async {
    final httpClient = client ?? http.Client();
    try {
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json; charset=utf-8'
        ..bodyBytes = body;
      var response = await http.Response.fromStream(await httpClient.send(request).timeout(const Duration(minutes: 3)));
      final location = response.headers['location'];
      if (response.statusCode >= 300 && response.statusCode < 400 && location != null) {
        final next = uri.resolve(location);
        if (next.host.startsWith('accounts.google.')) throw _notPublic();
        response = await httpClient.get(next).timeout(const Duration(minutes: 1));
      }
      return _answer(response);
    } on DriveUploadError {
      rethrow;
    } on TimeoutException catch (e) {
      throw DriveUploadError('Google Drive no responde. Los registros siguen en el móvil para el siguiente envío.',
          detail: '$e');
    } on SocketException catch (e) {
      throw DriveUploadError('No hay conexión a internet. Los registros siguen en el móvil para el siguiente envío.',
          detail: e.message);
    } on http.ClientException catch (e) {
      throw DriveUploadError('No hay conexión a internet. Los registros siguen en el móvil para el siguiente envío.',
          detail: e.message);
    } on HandshakeException catch (e) {
      throw DriveUploadError('No se pudo abrir una conexión segura con Google.', detail: e.message);
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static DriveUploadError _notPublic() => const DriveUploadError(
        'El script pide iniciar sesión: en su implementación, «Quién tiene acceso» tiene que ser «Cualquier usuario».',
      );

  static Map<String, dynamic> _answer(http.Response response) {
    Object? data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      data = null;
    }
    if (data is! Map) {
      final page = utf8.decode(response.bodyBytes, allowMalformed: true);
      if (page.contains('accounts.google.com') || page.contains('ServiceLogin')) throw _notPublic();
      throw DriveUploadError(
        'Esa dirección no es la del script de healthy_tracker (la de la implementación termina en /exec).',
        detail: 'Código ${response.statusCode}',
      );
    }
    final answer = Map<String, dynamic>.from(data);
    if (answer['ok'] == true) return answer;
    final message = answer['message']?.toString() ?? '';
    throw switch (answer['code']) {
      'clave' => const DriveUploadError('El script no acepta esta clave: comprueba que es la del estudio.'),
      'sin_configurar' => const DriveUploadError('Al script le faltan la carpeta y la clave (FOLDER_ID y KEY).'),
      _ => DriveUploadError('El script no ha guardado el archivo.', detail: message.isEmpty ? null : message),
    };
  }
}
