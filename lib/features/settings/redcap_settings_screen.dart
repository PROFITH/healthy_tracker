// lib/features/settings/redcap_settings_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../core/network/redcap_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/redcap_error_text.dart';
import '../../core/widgets/text_with_icons.dart';

/// «Conexión con REDCap»: dirección de la API, token y eventos. Es opcional:
/// sin token, todo se guarda en el móvil y el botón de sincronizar lo
/// enviará cuando se ponga uno. El token guardado nunca se muestra entero. Devuelve true al
/// guardar.
class RedcapSettingsScreen extends StatefulWidget {
  /// Para las pruebas: cliente HTTP de «Probar conexión».
  final http.Client? client;

  const RedcapSettingsScreen({super.key, this.client});

  @override
  State<RedcapSettingsScreen> createState() => _RedcapSettingsScreenState();
}

class _RedcapSettingsScreenState extends State<RedcapSettingsScreen> {
  RedcapSettings get _settings => RedcapSettings.instance;

  late final TextEditingController _urlController = TextEditingController(text: _settings.url);
  final TextEditingController _tokenController = TextEditingController();
  late final TextEditingController _configEventController = TextEditingController(text: _settings.configEvent);
  late final TextEditingController _recordsEventController = TextEditingController(text: _settings.recordsEvent);

  /// Escribiendo un token nuevo (siempre, si no hay ninguno guardado).
  late bool _editingToken = !_settings.hasToken;
  bool _showToken = false;
  bool _checking = false;
  bool _saving = false;

  /// Resultado de «Probar conexión» con la dirección y el token de ahora.
  RedcapProject? _project;
  RedcapCheckError? _error;
  int _checks = 0;

  @override
  void dispose() {
    _urlController.dispose();
    _tokenController.dispose();
    _configEventController.dispose();
    _recordsEventController.dispose();
    super.dispose();
  }

  String get _typedToken => _editingToken ? _tokenController.text.trim() : '';

  /// El token que se prueba: el que se está escribiendo o el guardado.
  String get _token => _typedToken.isNotEmpty ? _typedToken : _settings.token;

  /// Al cambiar la dirección o el token, la prueba anterior deja de valer.
  void _invalidate() {
    if (_project != null || _error != null) {
      setState(() {
        _project = null;
        _error = null;
      });
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    setState(() {
      _tokenController.text = text;
      _project = null;
      _error = null;
    });
  }

  /// Evento a elegir en la lista: el que ya estaba, el de RUN4HEALTH o, si
  /// ninguno existe en este proyecto, el primero (o el último, para los
  /// registros).
  static String _pick(Map<String, String> events, String current, String fallback, {required bool last}) {
    if (events.isEmpty) return current;
    if (events.containsKey(current)) return current;
    if (events.containsKey(fallback)) return fallback;
    return last ? events.keys.last : events.keys.first;
  }

  Future<void> _check() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _checking = true;
      _project = null;
      _error = null;
    });
    try {
      final project = await RedcapSettings.check(_urlController.text, _token, client: widget.client);
      if (!mounted) return;
      setState(() {
        _project = project;
        _checks++;
        if (!project.longitudinal) {
          _configEventController.text = '';
          _recordsEventController.text = '';
        } else {
          _configEventController.text = _pick(
            project.events,
            _configEventController.text.trim(),
            RedcapSettings.defaultConfigEvent,
            last: false,
          );
          _recordsEventController.text = _pick(
            project.events,
            _recordsEventController.text.trim(),
            RedcapSettings.defaultRecordsEvent,
            last: true,
          );
        }
      });
    } on RedcapCheckError catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _save() async {
    final problem = RedcapSettings.urlProblem(_urlController.text) ??
        (_typedToken.isNotEmpty ? RedcapSettings.tokenProblem(_typedToken) : null) ??
        RedcapSettings.eventsProblem(_configEventController.text, _recordsEventController.text);
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem), backgroundColor: Colors.red));
      return;
    }

    setState(() => _saving = true);
    final newToken = _typedToken.isNotEmpty ? _typedToken : null;
    final urlChanged = RedcapSettings.normalizeUrl(_urlController.text) != _settings.url;
    await _settings.save(
      url: _urlController.text,
      token: newToken,
      configEvent: _configEventController.text,
      recordsEvent: _recordsEventController.text,
      // El título solo vale para la dirección y el token que se probaron.
      projectTitle: _project?.title ?? (urlChanged || newToken != null ? '' : null),
    );
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: TextWithIcons(_settings.hasToken
            ? 'Conexión con REDCap guardada. El botón [sync] enviará los registros pendientes.'
            : 'Guardado. Sin token, los registros se quedan en este móvil.'),
        backgroundColor: Colors.teal,
      ),
    );
    Navigator.of(context).pop(true);
  }

  Future<void> _forgetToken() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Quitar el token?'),
        content: const Text(
          'La app dejará de enviar registros a REDCap. Lo que haya en el móvil se queda guardado aquí '
          'y se enviará si vuelves a poner un token.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
          TextButton(
            key: const ValueKey('redcap_forget_confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Quitar', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _settings.forgetToken();
    if (!mounted) return;
    setState(() {
      _editingToken = true;
      _tokenController.clear();
      _project = null;
      _error = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Token quitado. Los registros se guardan solo en este móvil.')),
    );
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      );

  Widget _statusCard() {
    final connected = _settings.hasToken;
    return Card(
      key: const ValueKey('redcap_status'),
      color: connected ? context.tint(Colors.teal) : null,
      child: ListTile(
        leading: Icon(connected ? Icons.cloud_done : Icons.phone_android, color: Colors.teal),
        title: Text(connected ? 'Los registros se envían a REDCap' : 'Sin REDCap: todo se guarda en este móvil'),
        subtitle: TextWithIcons(
          connected
              ? 'Con el botón [sync] de la pantalla principal (${_settings.summary}).'
              : 'La conexión es opcional y no se pierde nada sin ella. Si más adelante se pone un token, '
                  'el botón [sync] enviará todo lo que esté guardado.',
        ),
      ),
    );
  }

  Widget _tokenSection() {
    if (!_editingToken) {
      return ListTile(
        key: const ValueKey('redcap_token_saved'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.key, color: Colors.teal),
        title: Text(_settings.maskedToken, style: const TextStyle(fontSize: 18, letterSpacing: 2)),
        subtitle: Text(_settings.tokenFromBuild ? 'Incluido al compilar la app' : 'Guardado en este móvil'),
        trailing: TextButton(
          key: const ValueKey('redcap_token_change'),
          onPressed: () => setState(() {
            _editingToken = true;
            _showToken = false;
          }),
          child: const Text('Cambiar'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('redcap_token'),
          controller: _tokenController,
          obscureText: !_showToken,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          decoration: InputDecoration(
            labelText: _settings.hasToken ? 'Token nuevo' : 'Token de la API',
            helperText: '32 caracteres. Cada usuario lo pide en REDCap, en «API».',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.key),
            suffixIcon: IconButton(
              key: const ValueKey('redcap_token_visibility'),
              tooltip: _showToken ? 'Ocultar' : 'Mostrar',
              icon: Icon(_showToken ? Icons.visibility_off : Icons.visibility),
              onPressed: () => setState(() => _showToken = !_showToken),
            ),
          ),
          onChanged: (_) => _invalidate(),
        ),
        Wrap(
          children: [
            TextButton.icon(
              key: const ValueKey('redcap_token_paste'),
              onPressed: _paste,
              icon: const Icon(Icons.content_paste),
              label: const Text('Pegar'),
            ),
            if (_settings.hasToken)
              TextButton(
                key: const ValueKey('redcap_token_keep'),
                onPressed: () => setState(() {
                  _editingToken = false;
                  _tokenController.clear();
                  _project = null;
                  _error = null;
                }),
                child: Text('Seguir con el guardado (${_settings.maskedToken})'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _checkResult() {
    if (_checking) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator());
    }
    final project = _project;
    if (project != null) {
      return Card(
        key: const ValueKey('redcap_check_ok'),
        color: context.tint(Colors.green),
        child: ListTile(
          leading: const Icon(Icons.check_circle, color: Colors.green),
          title: Text('Proyecto: ${project.title.isEmpty ? '(sin título)' : project.title}'),
          subtitle: Text(
            project.longitudinal
                ? 'Conexión correcta. Proyecto con ${project.events.length} eventos: elige abajo cuáles usa la app.'
                : 'Conexión correcta. Proyecto sin eventos (clásico).',
          ),
        ),
      );
    }
    if (_error != null) {
      return Card(
        key: const ValueKey('redcap_check_error'),
        color: context.tint(Colors.red),
        child: ListTile(
          leading: const Icon(Icons.error_outline, color: Colors.red),
          title: const Text('No se pudo conectar'),
          subtitle: RedcapErrorText(_error!),
        ),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _eventDropdown(String key, String label, TextEditingController controller, Map<String, String> events) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        key: ValueKey('${key}_$_checks'),
        initialValue: controller.text,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
        items: [
          for (final event in events.entries)
            DropdownMenuItem(
              value: event.key,
              child: Text('${event.value} · ${event.key}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) => setState(() => controller.text = value ?? ''),
      ),
    );
  }

  Widget _eventsSection() {
    final project = _project;
    if (project != null && !project.longitudinal) {
      return const Text('Este proyecto no tiene eventos: no hace falta elegirlos.');
    }
    if (project != null && project.events.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _eventDropdown(
            'redcap_config_event',
            'Configuración del participante (en RUN4HEALTH, Día 0)',
            _configEventController,
            project.events,
          ),
          _eventDropdown(
            'redcap_records_event',
            'Dónde se guardan los registros (en RUN4HEALTH, Día 8)',
            _recordsEventController,
            project.events,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const ValueKey('redcap_config_event_text'),
          controller: _configEventController,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Evento con la configuración del participante',
            helperText: 'Nombre único, como ${RedcapSettings.defaultConfigEvent}',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('redcap_records_event_text'),
          controller: _recordsEventController,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Evento donde se guardan los registros',
            helperText: 'Como ${RedcapSettings.defaultRecordsEvent}. Vacíos los dos si el proyecto no tiene eventos.',
            helperMaxLines: 2,
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '«Probar conexión» los busca en el proyecto para elegirlos de una lista.',
          style: context.hintStyle,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Conexión con REDCap'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _statusCard(),
          _title('Dirección de la API'),
          TextField(
            key: const ValueKey('redcap_url'),
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: 'https://redcap.tu-centro.es/api/',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.link),
            ),
            onChanged: (_) => _invalidate(),
          ),
          _title('Token'),
          _tokenSection(),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('redcap_check'),
            onPressed: _checking ? null : _check,
            icon: const Icon(Icons.wifi_tethering),
            label: const Text('Probar conexión'),
          ),
          _checkResult(),
          _title('Eventos'),
          _eventsSection(),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const ValueKey('redcap_save'),
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: Colors.teal, padding: const EdgeInsets.symmetric(vertical: 14)),
            icon: const Icon(Icons.save),
            label: const Text('Guardar'),
          ),
          if (_settings.hasToken) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              key: const ValueKey('redcap_forget'),
              onPressed: _forgetToken,
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              label: const Text('Quitar token', style: TextStyle(color: Colors.red)),
            ),
          ],
        ],
      ),
    );
  }
}
