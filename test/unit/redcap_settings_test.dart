// test/unit/redcap_settings_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:healthy_tracker/core/network/redcap_client.dart';
import 'package:healthy_tracker/core/network/redcap_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Token de prueba con la forma de los de REDCap (no es real).
const token = '0123456789ABCDEF0123456789ABCDEF';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('RedcapSettings', () {
    test('sin nada guardado usa la dirección y el token de la compilación', () async {
      final settings = RedcapSettings(fallbackUrl: 'https://redcap.ejemplo.es/api/', fallbackToken: token);
      await settings.load();
      expect(settings.url, 'https://redcap.ejemplo.es/api/');
      expect(settings.token, token);
      expect(settings.hasToken, isTrue);
      expect(settings.tokenFromBuild, isTrue);
      expect(settings.configEvent, 'da_0__visita_inici_arm_1');
      expect(settings.recordsEvent, 'da_8__visita_final_arm_1');
      expect(settings.maskedToken, '••••CDEF');
      expect(settings.summary, 'redcap.ejemplo.es · token ••••CDEF');
    });

    test('sin token en la compilación ni en la app, no hay REDCap', () async {
      final settings = RedcapSettings(fallbackToken: '');
      await settings.load();
      expect(settings.url, 'https://minerva.ugr.es/api/');
      expect(settings.hasToken, isFalse);
      expect(settings.maskedToken, '');
    });

    test('lo guardado en la app manda y sigue ahí al reiniciar', () async {
      final settings = RedcapSettings(fallbackToken: token);
      await settings.save(
        url: 'redcap.otro.org',
        token: ' abcdef0123456789abcdef0123456789 ',
        configEvent: '',
        recordsEvent: '',
        projectTitle: 'Otro proyecto',
      );
      expect(settings.url, 'https://redcap.otro.org/api/');
      expect(settings.token, 'ABCDEF0123456789ABCDEF0123456789');
      expect(settings.tokenFromBuild, isFalse);
      expect(settings.configEvent, isEmpty);
      expect(settings.recordsEvent, isEmpty);

      final restarted = RedcapSettings(fallbackToken: token);
      await restarted.load();
      expect(restarted.url, 'https://redcap.otro.org/api/');
      expect(restarted.token, 'ABCDEF0123456789ABCDEF0123456789');
      // Un evento vacío sigue siendo un proyecto clásico, no el de por defecto.
      expect(restarted.configEvent, isEmpty);
      expect(restarted.recordsEvent, isEmpty);
      expect(restarted.summary, 'Otro proyecto · token ••••6789');

      // Sin token nuevo se conserva el que había.
      await restarted.save(url: restarted.url, configEvent: 'evento_1_arm_1', recordsEvent: 'evento_2_arm_1');
      expect(restarted.token, 'ABCDEF0123456789ABCDEF0123456789');
      expect(restarted.recordsEvent, 'evento_2_arm_1');
      expect(restarted.projectTitle, 'Otro proyecto');
    });

    test('quitar el token deja la app sin REDCap aunque la compilación traiga uno', () async {
      final settings = RedcapSettings(fallbackToken: token);
      await settings.save(url: 'https://redcap.ugr.es/api/', configEvent: '', recordsEvent: '', projectTitle: 'X');
      await settings.forgetToken();
      expect(settings.hasToken, isFalse);
      expect(settings.projectTitle, isEmpty);

      final restarted = RedcapSettings(fallbackToken: token);
      await restarted.load();
      expect(restarted.hasToken, isFalse);
      expect(restarted.tokenFromBuild, isFalse);
    });

    test('valida el token, la dirección y los eventos', () {
      expect(RedcapSettings.isValidToken(token), isTrue);
      expect(RedcapSettings.isValidToken(token.toLowerCase()), isTrue);
      expect(RedcapSettings.isValidToken('${token.substring(1)}G'), isFalse);
      expect(RedcapSettings.tokenProblem(token), isNull);
      expect(RedcapSettings.tokenProblem(''), 'Falta el token.');
      expect(RedcapSettings.tokenProblem('1234'), contains('32 caracteres'));
      expect(RedcapSettings.tokenProblem('1234'), contains('este tiene 4'));

      expect(RedcapSettings.normalizeUrl('https://redcap.ugr.es'), 'https://redcap.ugr.es/api/');
      expect(RedcapSettings.normalizeUrl(' redcap.ugr.es/api '), 'https://redcap.ugr.es/api/');
      expect(RedcapSettings.normalizeUrl('https://ejemplo.org/redcap/'), 'https://ejemplo.org/redcap/api/');
      expect(RedcapSettings.normalizeUrl('https://redcap.ugr.es/api/'), 'https://redcap.ugr.es/api/');
      expect(RedcapSettings.urlProblem('redcap.ugr.es'), isNull);
      expect(RedcapSettings.urlProblem(''), isNotNull);
      expect(RedcapSettings.urlProblem('http://redcap.ugr.es/api/'), contains('https://'));

      expect(RedcapSettings.eventsProblem('', ''), isNull);
      expect(RedcapSettings.eventsProblem('da_0__visita_inici_arm_1', 'da_8__visita_final_arm_1'), isNull);
      expect(RedcapSettings.eventsProblem('da_0__visita_inici_arm_1', ''), contains('los dos'));
      expect(RedcapSettings.eventsProblem('Día 0', 'da_8__visita_final_arm_1'), contains('nombre único'));
    });
  });

  group('Probar conexión', () {
    test('proyecto longitudinal: título y eventos', () async {
      final requests = <Map<String, String>>[];
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://redcap.ugr.es/api/');
        requests.add(request.bodyFields);
        return switch (request.bodyFields['content']) {
          'project' => http.Response(jsonEncode({'project_title': 'RUN4HEALTH', 'is_longitudinal': 1}), 200),
          'event' => http.Response(
              jsonEncode([
                {'event_name': 'Día 0 (visita inicial)', 'arm_num': 1, 'unique_event_name': 'da_0__visita_inici_arm_1'},
                {'event_name': 'Día 8 (visita final)', 'arm_num': 1, 'unique_event_name': 'da_8__visita_final_arm_1'},
              ]),
              200,
            ),
          _ => http.Response('{"error":"?"}', 400),
        };
      });

      final project = await RedcapSettings.check('redcap.ugr.es', token.toLowerCase(), client: client);
      expect(project.title, 'RUN4HEALTH');
      expect(project.longitudinal, isTrue);
      expect(project.events, {
        'da_0__visita_inici_arm_1': 'Día 0 (visita inicial)',
        'da_8__visita_final_arm_1': 'Día 8 (visita final)',
      });
      expect(requests.map((r) => r['content']), ['project', 'event']);
      // El token viaja como lo genera REDCap, en mayúsculas.
      expect(requests.every((r) => r['token'] == token), isTrue);
    });

    test('proyecto clásico: no pide los eventos', () async {
      final contents = <String?>[];
      final client = MockClient((request) async {
        contents.add(request.bodyFields['content']);
        return http.Response(jsonEncode({'project_title': 'Piloto', 'is_longitudinal': 0}), 200);
      });
      final project = await RedcapSettings.check('https://redcap.ugr.es/api/', token, client: client);
      expect(project.longitudinal, isFalse);
      expect(project.events, isEmpty);
      expect(contents, ['project']);
    });

    Future<RedcapCheckError> failureError(http.Client client, {String withToken = token}) async {
      try {
        await RedcapSettings.check('https://redcap.ugr.es/api/', withToken, client: client);
      } on RedcapCheckError catch (e) {
        return e;
      }
      fail('La prueba de conexión debía fallar');
    }

    Future<String> failure(http.Client client, {String withToken = token}) async =>
        (await failureError(client, withToken: withToken)).message;

    MockClient respond(int status, String body) => MockClient((_) async => http.Response(body, status));

    test('explica en español por qué falla', () async {
      expect(await failure(respond(403, '{"error":"You do not have permissions to use the API"}')),
          contains('ha rechazado el token'));
      expect(await failure(MockClient((_) async => throw const SocketException('Failed host lookup'))),
          contains('No se encuentra el servidor redcap.ugr.es'));
      expect(await failure(MockClient((_) async => throw const SocketException('Connection refused'))),
          contains('No hay conexión con el servidor redcap.ugr.es'));
      expect(await failure(MockClient((_) async => throw http.ClientException('Connection closed'))),
          contains('No hay conexión'));
      expect(await failure(MockClient((_) async => throw const HandshakeException('bad certificate'))),
          contains('conexión segura con redcap.ugr.es'));
      expect(await failure(MockClient((_) async => throw TimeoutException('20 s'))),
          contains('El servidor redcap.ugr.es no responde'));
      // Una página HTML con 403 la manda el servidor web o un cortafuegos, no REDCap.
      expect(await failure(respond(403, '<html><title>403 Forbidden</title></html>')),
          contains('antes de llegar a REDCap'));
      expect(await failure(respond(200, '<html>Inicio de sesión</html>')), contains('no parece de REDCap'));
      expect(await failure(respond(404, 'Not Found')), contains('/api/'));
      expect(await failure(respond(400, '{"error":"The value of the parameter \\"content\\" is not valid"}')),
          contains('is not valid'));
      expect(await failure(respond(503, 'Service Unavailable')), contains('503'));
    });

    test('guarda el detalle técnico para quien lo revise', () async {
      final lookup = await failureError(MockClient((_) async => throw const SocketException(
            "Failed host lookup: 'redcap.ugr.es'",
            osError: OSError('No address associated with hostname', 7),
          )));
      expect(lookup.detail, "Failed host lookup: 'redcap.ugr.es' (No address associated with hostname, errno 7)");

      final certificate = await failureError(MockClient((_) async => throw const HandshakeException(
            'Handshake error in client',
            OSError('CERTIFICATE_VERIFY_FAILED: unable to get local issuer certificate', 0),
          )));
      expect(certificate.detail, contains('CERTIFICATE_VERIFY_FAILED'));

      final rejected = await failureError(respond(403, '{"error":"You do not have permissions to use the API"}'));
      expect(rejected.detail, 'You do not have permissions to use the API');

      final firewall = await failureError(respond(403, '<html><body><h1>Forbidden</h1>\n<p>Access denied</p></body></html>'));
      expect(firewall.detail, 'Forbidden Access denied');
    });

    test('el cliente de REDCap confía también en las raíces de HARICA', () {
      expect(haricaRootsLoaded, isTrue);
      final client = newRedcapClient();
      addTearDown(client.close);
    });

    test('no llama a la red con un token o una dirección que no sirven', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      expect(await failure(client, withToken: '1234'), contains('32 caracteres'));
      try {
        await RedcapSettings.check('http://redcap.ugr.es/api/', token, client: client);
        fail('Debía rechazar http://');
      } on RedcapCheckError catch (e) {
        expect(e.message, contains('https://'));
      }
      expect(calls, 0);
    });
  });
}
