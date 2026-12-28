// lib/core/network/redcap_settings.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'redcap_client.dart';

/// Conexión con REDCap: dirección de la API, token y eventos.
///
/// Se configura en la propia app («Conexión con REDCap»), así la misma app
/// sirve para otros proyectos. `--dart-define=REDCAP_URL` y
/// `--dart-define=REDCAP_TOKEN` solo se usan mientras no se haya guardado
/// nada en la app. Es opcional: sin token no se llama a REDCap y todos los
/// registros se quedan en el móvil (`is_synced = 0`) hasta que haya uno.
///
/// Un evento vacío indica un proyecto clásico (sin eventos): las peticiones
/// van sin `events[0]`, sin `redcap_event_name` y sin el campo `event` al
/// subir archivos.
class RedcapSettings {
  RedcapSettings({String? fallbackUrl, String? fallbackToken})
      : fallbackUrl = fallbackUrl ?? _buildUrl,
        fallbackToken = fallbackToken ?? _buildToken;

  /// La que usa la app. Las pruebas pueden sustituirla.
  static RedcapSettings instance = RedcapSettings();

  static const String _buildUrl = String.fromEnvironment(
    'REDCAP_URL',
    // La dirección que da la UGR para su REDCap. Responde también
    // desde fuera de la red de la UGR.
    defaultValue: 'https://minerva.ugr.es/api/',
  );
  static const String _buildToken = String.fromEnvironment('REDCAP_TOKEN', defaultValue: '');

  /// Eventos de RUN4HEALTH: configuración del participante (Día 0) y
  /// registros de la app (Día 8).
  static const String defaultConfigEvent = 'da_0__visita_inici_arm_1';
  static const String defaultRecordsEvent = 'da_8__visita_final_arm_1';

  static const String _urlKey = 'redcap_url';
  static const String _tokenKey = 'redcap_token';
  static const String _configEventKey = 'redcap_config_event';
  static const String _recordsEventKey = 'redcap_records_event';
  static const String _projectTitleKey = 'redcap_project_title';
  static const String _lastSentKey = 'redcap_last_sent';

  /// Valores de la compilación, para cuando no hay nada guardado.
  final String fallbackUrl;
  final String fallbackToken;

  String? _url;
  String? _token;
  String? _configEvent;
  String? _recordsEvent;
  String? _projectTitle;
  DateTime? _lastSent;

  String get url => _url ?? fallbackUrl;

  /// Token en uso. Vacío si no hay ninguno o si se quitó en la app (aunque
  /// la compilación traiga uno).
  String get token => _token ?? fallbackToken;

  String get configEvent => _configEvent ?? defaultConfigEvent;
  String get recordsEvent => _recordsEvent ?? defaultRecordsEvent;

  /// Título del proyecto de la última prueba de conexión correcta.
  String get projectTitle => _projectTitle ?? '';

  bool get hasToken => token.isNotEmpty;

  /// Último envío de registros que REDCap confirmó.
  DateTime? get lastSent => _lastSent;

  /// El token viene de `--dart-define`, no se puso en la app.
  bool get tokenFromBuild => _token == null && fallbackToken.isNotEmpty;

  /// El token sin mostrarlo entero: ••••1234.
  String get maskedToken => mask(token);

  static String mask(String token) {
    if (token.isEmpty) return '';
    if (token.length <= 4) return '••••';
    return '••••${token.substring(token.length - 4)}';
  }

  /// «RUN4HEALTH · token ••••1234» o «minerva.ugr.es · token ••••1234».
  String get summary {
    final where = projectTitle.isNotEmpty ? projectTitle : (Uri.tryParse(url)?.host ?? url);
    return '$where · token $maskedToken';
  }

  /// Lee lo guardado en el teléfono. Se llama en `main` antes de `runApp`.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _url = prefs.getString(_urlKey);
      _token = prefs.getString(_tokenKey);
      _configEvent = prefs.getString(_configEventKey);
      _recordsEvent = prefs.getString(_recordsEventKey);
      _projectTitle = prefs.getString(_projectTitleKey);
      _lastSent = DateTime.tryParse(prefs.getString(_lastSentKey) ?? '');
    } catch (e) {
      debugPrint('No se pudo leer la conexión con REDCap: $e');
    }
  }

  /// Guarda la conexión. Con [token] nulo se conserva el actual; un evento
  /// vacío indica un proyecto clásico.
  Future<void> save({
    required String url,
    String? token,
    required String configEvent,
    required String recordsEvent,
    String? projectTitle,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final values = {
      _urlKey: normalizeUrl(url),
      if (token != null) _tokenKey: normalizeToken(token),
      _configEventKey: configEvent.trim(),
      _recordsEventKey: recordsEvent.trim(),
      _projectTitleKey: ?projectTitle,
    };
    for (final entry in values.entries) {
      await prefs.setString(entry.key, entry.value);
    }
    _url = values[_urlKey];
    _token = values[_tokenKey] ?? _token;
    _configEvent = values[_configEventKey];
    _recordsEvent = values[_recordsEventKey];
    _projectTitle = values[_projectTitleKey] ?? _projectTitle;
  }

  Future<void> markSent(DateTime when) async {
    _lastSent = when;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSentKey, when.toIso8601String());
    } catch (e) {
      debugPrint('No se pudo guardar la hora del envío a REDCap: $e');
    }
  }

  /// Lee la hora del último envío, que pudo hacerse en segundo plano.
  Future<void> reloadLastSent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _lastSent = DateTime.tryParse(prefs.getString(_lastSentKey) ?? '');
    } catch (e) {
      debugPrint('No se pudo leer la hora del envío a REDCap: $e');
    }
  }

  /// «Quitar token»: deja la app sin REDCap, también si la compilación
  /// traía un token. Los registros siguen guardándose en el móvil.
  Future<void> forgetToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = '';
    _projectTitle = '';
    await prefs.setString(_tokenKey, '');
    await prefs.setString(_projectTitleKey, '');
  }

  // ---------------------------------------------------------------------------
  // Validación
  // ---------------------------------------------------------------------------

  static final RegExp _tokenPattern = RegExp(r'^[0-9A-F]{32}$');
  static final RegExp _eventPattern = RegExp(r'^[a-z0-9_]+$');

  /// Sin espacios y en mayúsculas, como lo genera REDCap.
  static String normalizeToken(String raw) => raw.replaceAll(RegExp(r'\s'), '').toUpperCase();

  static bool isValidToken(String raw) => _tokenPattern.hasMatch(normalizeToken(raw));

  /// Mensaje si el token no tiene la forma de un token de REDCap.
  static String? tokenProblem(String raw) {
    final token = normalizeToken(raw);
    if (token.isEmpty) return 'Falta el token.';
    if (_tokenPattern.hasMatch(token)) return null;
    return 'El token tiene que tener 32 caracteres (números del 0 al 9 y letras de la A a la F); '
        'este tiene ${token.length}.';
  }

  /// Añade https:// si falta y termina en /api/, que es donde REDCap
  /// atiende la API (https://minerva.ugr.es → https://minerva.ugr.es/api/).
  static String normalizeUrl(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return text;
    if (!text.contains('://')) text = 'https://$text';
    if (text.toLowerCase().endsWith('.php')) return text;
    if (!text.endsWith('/')) text = '$text/';
    if (!text.toLowerCase().endsWith('/api/')) text = '${text}api/';
    return text;
  }

  /// Mensaje si la dirección no sirve.
  static String? urlProblem(String raw) {
    final text = normalizeUrl(raw);
    if (text.isEmpty) return 'Falta la dirección de REDCap.';
    final uri = Uri.tryParse(text);
    if (uri == null || uri.host.isEmpty) {
      return 'La dirección no es válida. Debe ser como https://redcap.tu-centro.es/api/';
    }
    if (uri.scheme != 'https') return 'La dirección tiene que empezar por https:// para que el token viaje cifrado.';
    return null;
  }

  /// Mensaje si los eventos no sirven: los dos vacíos (proyecto clásico) o
  /// los dos con su nombre único de REDCap.
  static String? eventsProblem(String configEvent, String recordsEvent) {
    final config = configEvent.trim(), records = recordsEvent.trim();
    if (config.isEmpty && records.isEmpty) return null;
    if (config.isEmpty || records.isEmpty) {
      return 'Pon los dos eventos, o deja los dos vacíos si el proyecto no tiene eventos.';
    }
    for (final event in [config, records]) {
      if (!_eventPattern.hasMatch(event)) {
        return '«$event» no es un nombre único de evento (solo minúsculas, números y _, '
            'como da_0__visita_inici_arm_1).';
      }
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Prueba de conexión
  // ---------------------------------------------------------------------------

  /// Comprueba la dirección y el token pidiendo los datos del proyecto
  /// (`content=project`) y, si es longitudinal, sus eventos
  /// (`content=event`). Lanza [RedcapCheckError] con el motivo en español.
  static Future<RedcapProject> check(String url, String token, {http.Client? client}) async {
    final urlError = urlProblem(url);
    if (urlError != null) throw RedcapCheckError(urlError);
    final tokenError = tokenProblem(token);
    if (tokenError != null) throw RedcapCheckError(tokenError);

    final uri = Uri.parse(normalizeUrl(url));
    final cleanToken = normalizeToken(token);
    final httpClient = client ?? newRedcapClient();
    try {
      final project = await _export(httpClient, uri, cleanToken, 'project');
      if (project is! Map) {
        throw const RedcapCheckError('La respuesta no parece de REDCap. Comprueba la dirección (suele terminar en /api/).');
      }
      final longitudinal = project['is_longitudinal']?.toString() == '1';
      final events = <String, String>{};
      if (longitudinal) {
        final list = await _export(httpClient, uri, cleanToken, 'event');
        if (list is List) {
          for (final event in list) {
            final name = event is Map ? event['unique_event_name']?.toString() ?? '' : '';
            if (name.isNotEmpty) events[name] = (event as Map)['event_name']?.toString() ?? name;
          }
        }
      }
      return RedcapProject(
        title: project['project_title']?.toString() ?? '',
        longitudinal: longitudinal,
        events: events,
      );
    } finally {
      if (client == null) httpClient.close();
    }
  }

  static Future<Object?> _export(http.Client client, Uri uri, String token, String content) async {
    final http.Response response;
    try {
      response = await client.post(
        uri,
        body: {'token': token, 'content': content, 'format': 'json', 'returnFormat': 'json'},
      ).timeout(const Duration(seconds: 20));
    } catch (e) {
      throw networkError(e, uri);
    }
    if (response.statusCode != 200) throw httpError(response.statusCode, response.body);
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw RedcapCheckError(_notRedcap(), detail: _bodySnippet(response.body));
    }
  }

  // ---------------------------------------------------------------------------
  // Motivos de los fallos (prueba de conexión, primer inicio y sincronización)
  // ---------------------------------------------------------------------------

  static String _notRedcap([int? statusCode]) =>
      'La respuesta no parece de REDCap${statusCode == null ? '' : ' (código $statusCode)'}. '
      'Comprueba la dirección (suele terminar en /api/).';

  /// Motivo, en español, de una llamada a [uri] que se quedó sin respuesta:
  /// sin internet, un servidor que no existe desde esta red, un certificado
  /// que el móvil no reconoce...
  static RedcapCheckError networkError(Object error, Uri uri) {
    final host = uri.host;
    final detail = technicalDetail(error);
    if (error is TimeoutException) {
      return RedcapCheckError(
        'El servidor $host no responde. Comprueba la conexión a internet. Si en el ordenador sí funciona, puede que '
        'el servidor solo acepte conexiones desde la red del centro (o con VPN).',
        detail: detail,
      );
    }
    if (error is TlsException) {
      return RedcapCheckError(
        'No se pudo abrir una conexión segura con $host: el móvil no ha podido comprobar el certificado del servidor.',
        detail: detail,
      );
    }
    if (error is SocketException && error.message.contains('host lookup')) {
      return RedcapCheckError(
        'No se encuentra el servidor $host. Comprueba que el móvil tiene internet y que la dirección está bien '
        'escrita. Si en el ordenador sí funciona, puede que esa dirección solo exista dentro de la red del centro '
        '(o con VPN).',
        detail: detail,
      );
    }
    return RedcapCheckError(
      'No hay conexión con el servidor $host. Comprueba la conexión a internet y la dirección.',
      detail: detail,
    );
  }

  /// Motivo, en español, de una respuesta con [statusCode] distinto de 200.
  static RedcapCheckError httpError(int statusCode, String body) {
    Object? data;
    try {
      data = jsonDecode(body);
    } on FormatException {
      data = null;
    }
    final redcapError = data is Map && data['error'] != null ? data['error'].toString() : null;
    if (statusCode == 401 || statusCode == 403) {
      // REDCap responde en JSON; una página HTML viene del servidor web o de
      // un cortafuegos, y entonces el token no tiene la culpa.
      if (redcapError == null) {
        return RedcapCheckError(
          'El servidor ha rechazado la petición (código $statusCode) antes de llegar a REDCap. Si en el ordenador sí '
          'funciona, puede que la API solo se pueda usar desde la red del centro (o con VPN).',
          detail: _bodySnippet(body),
        );
      }
      return RedcapCheckError(
        'REDCap ha rechazado el token. Comprueba que está copiado entero y que el usuario tiene permiso de API '
        '(exportar e importar) en este proyecto.',
        detail: redcapError,
      );
    }
    if (statusCode == 404) {
      return RedcapCheckError(
        'No hay ninguna API de REDCap en esa dirección. Suele terminar en /api/.',
        detail: _bodySnippet(body),
      );
    }
    if (redcapError != null) {
      return RedcapCheckError('REDCap ha respondido con un error (código $statusCode): $redcapError');
    }
    if (statusCode >= 500) {
      return RedcapCheckError(
        'El servidor de REDCap ha fallado (código $statusCode). Inténtalo más tarde.',
        detail: _bodySnippet(body),
      );
    }
    return RedcapCheckError(_notRedcap(statusCode), detail: _bodySnippet(body));
  }

  /// El fallo tal como lo da el sistema, en una línea.
  static String technicalDetail(Object error) {
    final text = switch (error) {
      SocketException(:final message, :final osError?) => '$message (${osError.message}, errno ${osError.errorCode})',
      SocketException(:final message) => message,
      _ => error.toString(),
    };
    return text.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// El principio de una respuesta que no es de REDCap, sin etiquetas HTML.
  static String? _bodySnippet(String body) {
    final text = body.replaceAll(RegExp(r'<[^>]*>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }
}

/// Lo que devuelve una prueba de conexión correcta.
class RedcapProject {
  final String title;
  final bool longitudinal;

  /// Nombre único del evento → etiqueta (vacío en proyectos clásicos).
  final Map<String, String> events;

  const RedcapProject({required this.title, required this.longitudinal, this.events = const {}});
}

/// Motivo, en español, por el que falló una llamada a REDCap.
class RedcapCheckError implements Exception {
  final String message;

  /// El fallo técnico (excepción o respuesta del servidor), para quien lo
  /// revise.
  final String? detail;

  const RedcapCheckError(this.message, {this.detail});

  @override
  String toString() => message;
}
