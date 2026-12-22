// lib/features/onboarding/onboarding_screen.dart

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/app_config.dart';
import '../../core/network/redcap_service.dart';
import '../../core/network/redcap_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/redcap_error_text.dart';
import '../../core/widgets/text_with_icons.dart';
import '../../core/widgets/version_footer.dart';
import '../ema/ema_config.dart';
import '../ema/ema_service.dart';
import '../home/home_screen.dart';
import '../settings/connection_tiles.dart';

/// Primera pantalla: con REDCap, descarga la configuración del participante
/// (Día 0); sin REDCap, o si la descarga falla, se configura aquí mismo y
/// todo se guarda en el móvil.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  /// Dispositivos que se proponen sin REDCap (los mismos que sin
  /// `device_1..6` en REDCap).
  static const defaultDevices = AppStudyConfig.defaultDevices;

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
        const SnackBar(content: Text('Escribe el código de participante que te ha dado el equipo del estudio.')),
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

    final devices = AppStudyConfig.parseDevices(_devicesController.text);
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

  /// Al volver de una pantalla de conexión: con una conexión nueva se vuelve
  /// a intentar la descarga.
  void _connectionsChanged() {
    if (!mounted) return;
    setState(() {
      _fetchFailed = false;
      _fetchError = null;
      _withoutRedcap = false;
    });
  }

  /// REDCap y Google Drive, al mismo nivel. Las dos son opcionales.
  List<Widget> _connections() => [
        const Text('Conexiones (opcional)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(
          RedcapSettings.instance.hasToken
              ? 'La configuración del participante se descarga de REDCap.'
              : 'Sin REDCap, los formularios se eligen aquí abajo.',
          style: context.hintStyle,
        ),
        const SizedBox(height: 8),
        ConnectionTiles(key: const ValueKey('onboarding_connections'), onChanged: _connectionsChanged),
      ];

  Widget _startButton(String key, String label, VoidCallback onPressed) => FilledButton(
        key: ValueKey(key),
        onPressed: _isLoading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppTheme.seed,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
        child: _isLoading
            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(color: Colors.white))
            : Text(label, style: const TextStyle(fontSize: 16)),
      );

  List<Widget> _redcapSetup() => [
        _startButton('onboarding_fetch', 'Descargar la configuración y empezar', _connectParticipant),
        if (_fetchFailed) ...[
          const SizedBox(height: 16),
          Card(
            color: context.tint(Colors.orange),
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
                  'Los avisos se ajustan después en [menu] → «Ajustes del estudio».'
              : 'Sin conexión, los registros se guardan solo en este móvil; si más adelante se configura una, '
                  '[sync] enviará todo lo pendiente. Los avisos se ajustan después en [menu] → «Ajustes del estudio».',
          style: context.hintStyle,
        ),
        const SizedBox(height: 16),
        _startButton('onboarding_start_local', 'Empezar el estudio', _startLocal),
      ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('HealthyTracker'),
        backgroundColor: AppTheme.seed,
        foregroundColor: Colors.white,
      ),
      bottomNavigationBar: const VersionFooter(),
      body: ListView(
        padding: const EdgeInsets.all(24.0),
        children: [
          Icon(Icons.health_and_safety, size: 72, color: context.accent(AppTheme.seed)),
          const SizedBox(height: 16),
          const Text(
            'Empezar el estudio',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            'Esta pantalla la rellena el equipo del estudio contigo.',
            textAlign: TextAlign.center,
            style: context.hintStyle,
          ),
          const SizedBox(height: 24),
          TextField(
            key: const ValueKey('onboarding_id'),
            controller: _idController,
            decoration: const InputDecoration(
              labelText: 'Código de participante',
              hintText: 'Ejemplo: R4H001',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.person_pin),
            ),
          ),
          const SizedBox(height: 24),
          ..._connections(),
          const SizedBox(height: 24),
          ...(_local ? _localSetup() : _redcapSetup()),
        ],
      ),
    );
  }
}
