// lib/features/onboarding/onboarding_screen.dart

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_config.dart';
import '../../core/network/redcap_service.dart';
import '../../core/network/redcap_settings.dart';
import '../../core/widgets/redcap_error_text.dart';
import '../../core/widgets/text_with_icons.dart';
import '../ema/ema_config.dart';
import '../ema/ema_service.dart';
import '../home/home_screen.dart';
import '../settings/redcap_settings_screen.dart';

/// Primera pantalla: con REDCap, descarga la configuración del participante
/// (Día 0); sin REDCap, o si la descarga falla, se configura aquí mismo y
/// todo se guarda en el móvil.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  /// Dispositivos que se proponen sin REDCap (los mismos que sin
  /// `device_1..4` en REDCap).
  static const defaultDevices = ['Muñeca', 'Muslo'];

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _devicesController =
      TextEditingController(text: OnboardingScreen.defaultDevices.join(', '));
  bool _isLoading = false;

  /// REDCap está configurado, pero la descarga falló.
  bool _fetchFailed = false;

  /// Por qué no se pudo descargar la configuración (null si REDCap contestó
  /// pero no tiene ese registro).
  RedcapCheckError? _fetchError;

  /// Se eligió «Empezar sin REDCap» tras el fallo.
  bool _withoutRedcap = false;

  bool _enableNonWear = true;
  bool _enableGeneric = true;
  bool _enableSleeping = true;
  bool _enableEating = true;

  bool get _local => !RedcapSettings.instance.hasToken || _withoutRedcap;

  @override
  void dispose() {
    _idController.dispose();
    _devicesController.dispose();
    super.dispose();
  }

  String? _participantId() {
    final participantId = _idController.text.trim();
    if (participantId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Por favor, introduce el ID asignado en el estudio.')),
      );
      return null;
    }
    return participantId;
  }

  /// Guarda la configuración, programa los avisos y abre la pantalla
  /// principal con el tutorial.
  Future<void> _start(AppStudyConfig studyConfig) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_study_config', studyConfig.toJson());

    // Calendario de avisos
    await EmaService().ensureScheduled(studyConfig);

    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (context) => HomeScreen(config: studyConfig, showTutorial: true),
      ),
    );
  }

  void _connectParticipant() async {
    final participantId = _participantId();
    if (participantId == null) return;

    setState(() {
      _isLoading = true;
    });

    // 1. Fetch live configuration from REDCap REST API
    final config = await RedCapService.fetchParticipantConfig(participantId);

    if (!mounted) return;

    setState(() {
      _isLoading = false;
      _fetchFailed = config == null;
      _fetchError = config == null ? RedCapService.lastError : null;
    });

    if (config != null) {
      // 2. Map ParticipantConfig to AppStudyConfig for HomeScreen
      final studyConfig = AppStudyConfig(
        participantId: config.recordId,
        enableEating: config.enableEating,
        enableSleeping: config.enableSleeping,
        enableNonWear: config.enableNonWear,
        enableGenericActivity: config.enableGeneric,
        nonWearDevices: config.assignedDevices,
        assignedActivities: config.assignedActivities.values.toList(),
        prefilledMeals: config.prefilledMeals,
        // Los avisos se configuran en la app; por defecto, los del estudio.
        ema: await EmaConfig.load(),
      );
      await _start(studyConfig);
    } else {
      // Show explicit error notification
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _fetchError != null
                ? 'No se pudo conectar con REDCap.'
                : 'No se pudo encontrar el registro "$participantId" en REDCap.',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// Sin REDCap: los formularios y los dispositivos se eligen aquí.
  void _startLocal() async {
    final participantId = _participantId();
    if (participantId == null) return;

    final devices = _devicesController.text
        .split(',')
        .map((d) => d.trim())
        .where((d) => d.isNotEmpty)
        .toList();
    if (_enableNonWear && devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe al menos un dispositivo (por ejemplo, Muñeca).')),
      );
      return;
    }

    setState(() => _isLoading = true);
    final studyConfig = AppStudyConfig(
      participantId: participantId,
      enableNonWear: _enableNonWear,
      enableGenericActivity: _enableGeneric,
      enableSleeping: _enableSleeping,
      enableEating: _enableEating,
      nonWearDevices: devices,
      assignedActivities: const [],
      prefilledMeals: const [],
      ema: await EmaConfig.load(),
    );
    await _start(studyConfig);
  }

  Future<void> _openRedcapSettings() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const RedcapSettingsScreen()));
    if (!mounted) return;
    // Con una conexión nueva se vuelve a intentar la descarga.
    setState(() {
      _fetchFailed = false;
      _fetchError = null;
      _withoutRedcap = false;
    });
  }

  Widget _redcapStatus() {
    final settings = RedcapSettings.instance;
    final connected = settings.hasToken;
    return Card(
      key: const ValueKey('onboarding_redcap_status'),
      color: connected ? Colors.teal.shade50 : Colors.grey.shade100,
      child: ListTile(
        leading: Icon(connected ? Icons.cloud_done : Icons.phone_android, color: Colors.teal),
        title: Text(connected ? 'REDCap: ${settings.summary}' : 'Sin REDCap'),
        subtitle: Text(
          connected
              ? 'La configuración del participante se descarga de REDCap.'
              : 'Es opcional. Los registros se guardarán solo en este móvil.',
        ),
        trailing: TextButton(
          key: const ValueKey('onboarding_redcap_settings'),
          onPressed: _openRedcapSettings,
          child: Text(connected ? 'Cambiar' : 'Conectar'),
        ),
      ),
    );
  }

  List<Widget> _redcapSetup() => [
        ElevatedButton(
          key: const ValueKey('onboarding_fetch'),
          onPressed: _isLoading ? null : _connectParticipant,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: _isLoading
              ? const CircularProgressIndicator(color: Colors.white)
              : const Text('Sincronizar e Iniciar Estudio', style: TextStyle(fontSize: 16)),
        ),
        if (_fetchFailed) ...[
          const SizedBox(height: 16),
          Card(
            color: Colors.orange.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_fetchError != null) ...[
                    const Text('No se pudo conectar con REDCap.', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    RedcapErrorText(_fetchError!),
                    const SizedBox(height: 8),
                    const TextWithIcons(
                      'También puedes empezar sin REDCap: los formularios se eligen aquí y los registros se '
                      'enviarán con [sync] cuando haya conexión.',
                    ),
                  ] else
                    const TextWithIcons(
                      'No se pudo descargar la configuración. Comprueba el ID, o empieza sin REDCap: '
                      'los formularios se eligen aquí y los registros se enviarán con [sync] cuando haya conexión.',
                    ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    key: const ValueKey('onboarding_without_redcap'),
                    onPressed: () => setState(() => _withoutRedcap = true),
                    icon: const Icon(Icons.phone_android),
                    label: const Text('Empezar sin REDCap'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ];

  List<Widget> _localSetup() => [
        const Text('Formularios del estudio', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        SwitchListTile(
          key: const ValueKey('onboarding_non_wear'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.watch_off, color: Colors.red),
          title: const Text('Me he quitado el dispositivo'),
          value: _enableNonWear,
          onChanged: (v) => setState(() => _enableNonWear = v),
        ),
        if (_enableNonWear)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              key: const ValueKey('onboarding_devices'),
              controller: _devicesController,
              decoration: const InputDecoration(
                labelText: 'Dispositivos que lleva',
                helperText: 'Separados por comas. Aparecen en «Me he quitado el dispositivo».',
                helperMaxLines: 2,
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.watch),
              ),
            ),
          ),
        SwitchListTile(
          key: const ValueKey('onboarding_generic'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.directions_run, color: Colors.green),
          title: const Text('Registrar Actividad'),
          value: _enableGeneric,
          onChanged: (v) => setState(() => _enableGeneric = v),
        ),
        SwitchListTile(
          key: const ValueKey('onboarding_sleeping'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.bedtime, color: Colors.indigo),
          title: const Text('Registrar Sueño / Descanso'),
          value: _enableSleeping,
          onChanged: (v) => setState(() => _enableSleeping = v),
        ),
        SwitchListTile(
          key: const ValueKey('onboarding_eating'),
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.restaurant, color: Colors.orange),
          title: const Text('Registrar Comida'),
          value: _enableEating,
          onChanged: (v) => setState(() => _enableEating = v),
        ),
        const SizedBox(height: 4),
        TextWithIcons(
          RedcapSettings.instance.hasToken
              ? 'Los registros se guardan en el móvil y se envían a REDCap con [sync] cuando haya conexión. '
                  'Los avisos se ajustan después en [menu] → «Ajustes de avisos».'
              : 'Sin REDCap, los registros se guardan solo en este móvil. Si más adelante se configura la conexión, '
                  '[sync] enviará todo lo pendiente. Los avisos se ajustan después en [menu] → «Ajustes de avisos».',
          style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
        ),
        const SizedBox(height: 16),
        ElevatedButton(
          key: const ValueKey('onboarding_start_local'),
          onPressed: _isLoading ? null : _startLocal,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.teal,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          child: _isLoading
              ? const CircularProgressIndicator(color: Colors.white)
              : const Text('Iniciar estudio sin REDCap', style: TextStyle(fontSize: 16)),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('HealthyTracker'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(24.0),
        children: [
          const Icon(
            Icons.health_and_safety,
            size: 80,
            color: Colors.teal,
          ),
          const SizedBox(height: 24),
          const Text(
            'Bienvenido a HealthyTracker',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            'Proyecto de investigación sobre nutrición y actividad física',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey),
          ),
          const SizedBox(height: 24),
          _redcapStatus(),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('onboarding_id'),
            controller: _idController,
            decoration: const InputDecoration(
              labelText: 'ID del Participante',
              hintText: 'Ejemplo: 1, 2, 3...',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.person_pin),
            ),
          ),
          const SizedBox(height: 20),
          ...(_local ? _localSetup() : _redcapSetup()),
        ],
      ),
    );
  }
}
