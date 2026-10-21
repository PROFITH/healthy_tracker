// lib/features/home/home_screen.dart

import 'package:flutter/material.dart';
import '../../core/constants/app_config.dart';
import '../../core/network/redcap_service.dart';
import '../../core/network/redcap_settings.dart';
import '../../core/widgets/redcap_error_text.dart';
import '../../core/widgets/text_with_icons.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';
import '../forms/generic/generic_form_screen.dart';
import '../forms/non_wear/non_wear_form_screen.dart';
import '../ema/ema_banner.dart';
import '../ema/ema_config.dart';
import '../ema/ema_settings_screen.dart';
import '../ema/notification_check_screen.dart';
import '../settings/redcap_settings_screen.dart';
import '../tutorial/tutorial_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppStudyConfig config;

  /// Abre el tutorial al entrar: tras empezar el estudio, o al arrancar si
  /// aún no se ha visto.
  final bool showTutorial;

  const HomeScreen({super.key, required this.config, this.showTutorial = false});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  AppStudyConfig get config => widget.config;

  @override
  void initState() {
    super.initState();
    if (widget.showTutorial) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openTutorial();
      });
    }
  }

  void _openTutorial() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TutorialScreen(config: config)));
  }

  Future<void> _openRedcapSettings() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const RedcapSettingsScreen()));
  }

  static int _total(Map<String, int> counts) => counts.values.fold(0, (sum, n) => sum + n);

  /// Sincronizar: envía lo pendiente si hay token; si no, cuenta lo que hay
  /// guardado en el móvil y dice dónde se configura REDCap.
  Future<void> _sync() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!RedcapSettings.instance.hasToken) {
      final pending = _total(await RedCapService.pendingCounts());
      if (!mounted) return;
      final configure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Sin conexión con REDCap'),
          content: TextWithIcons(
            '${pending == 1 ? 'Hay 1 registro guardado' : 'Hay $pending registros guardados'} en este móvil, '
            'a salvo aunque no se envíen.\n\n'
            'Para enviarlos hay que configurar la conexión en el menú [menu] → «Conexión con REDCap». '
            'Después, este botón enviará todo lo pendiente.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cerrar')),
            TextButton(
              key: const ValueKey('sync_configure'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Configurar'),
            ),
          ],
        ),
      );
      if (configure == true && mounted) await _openRedcapSettings();
      return;
    }

    messenger.showSnackBar(
      const SnackBar(content: Text('Sincronizando registros con REDCap...')),
    );

    final totalSynced = _total(await RedCapService.syncAllData(config.participantId));
    final remaining = _total(await RedCapService.pendingCounts());
    final error = RedCapService.lastError;

    if (error != null && remaining > 0) {
      messenger.hideCurrentSnackBar();
      if (!mounted) return;
      final review = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('sync_failed'),
          title: Text(totalSynced > 0 ? 'No se pudo enviar todo a REDCap' : 'No se pudo enviar a REDCap'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RedcapErrorText(error),
                const SizedBox(height: 12),
                Text(
                  '${totalSynced > 0 ? 'Se han enviado $totalSynced. ' : ''}'
                  '${remaining == 1 ? 'Queda 1 registro guardado' : 'Quedan $remaining registros guardados'} '
                  'en este móvil, a salvo: se enviarán la próxima vez.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('sync_failed_settings'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Revisar la conexión'),
            ),
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cerrar')),
          ],
        ),
      );
      if (review == true && mounted) await _openRedcapSettings();
      return;
    }

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Sincronización completada: $totalSynced registros enviados.'
          '${remaining > 0 ? ' Quedan $remaining en el móvil: se enviarán la próxima vez.' : ''}',
        ),
        backgroundColor: Colors.teal,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('HealthyTracker (${config.participantId})'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            key: const ValueKey('home_sync'),
            icon: const Icon(Icons.sync),
            tooltip: 'Sincronizar datos con REDCap',
            onPressed: _sync,
          ),
          PopupMenuButton<String>(
            key: const ValueKey('home_menu'),
            onSelected: (value) async {
              final navigator = Navigator.of(context);
              switch (value) {
                case 'tutorial':
                  _openTutorial();
                case 'redcap':
                  await _openRedcapSettings();
                case 'check':
                  navigator.push(MaterialPageRoute(builder: (_) => NotificationCheckScreen(config: config)));
                case 'settings':
                  final saved = await navigator.push<EmaConfig>(
                    MaterialPageRoute(builder: (_) => EmaSettingsScreen(config: config)),
                  );
                  if (saved != null) {
                    navigator.pushReplacement(
                      MaterialPageRoute(builder: (_) => HomeScreen(config: config.withEma(saved))),
                    );
                  }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'tutorial', child: Text('Ver tutorial')),
              PopupMenuItem(value: 'settings', child: Text('Ajustes de avisos')),
              PopupMenuItem(value: 'check', child: Text('Comprobar avisos')),
              PopupMenuItem(value: 'redcap', child: Text('Conexión con REDCap')),
            ],
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: ListView(
          children: [
            const SizedBox(height: 20),

            // Aviso aleatorio pendiente (EMA)
            if (config.ema.enabled)
              EmaBanner(
                participantId: config.participantId,
                recallMinutes: config.ema.recallMinutes,
              ),

            // 1. MÓDULO NON-WEAR (Me he quitado el dispositivo)
            if (config.enableNonWear)
              _buildModuleCard(
                context: context,
                title: 'Me he quitado el dispositivo',
                subtitle: 'Registrar periodo sin llevar el dispositivo',
                icon: Icons.watch_off,
                color: Colors.red,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => NonWearFormScreen(
                        participantId: config.participantId,
                        availableDevices: config.nonWearDevices,
                      ),
                    ),
                  );
                },
              ),

            // 2. MÓDULO GENERIC ACTIVITY (Actividad Física / Ejercicio)
            if (config.enableGenericActivity)
              _buildModuleCard(
                context: context,
                title: 'Registrar Actividad',
                subtitle: 'Caminar, correr, limpiar, etc.',
                icon: Icons.directions_run,
                color: Colors.green,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => GenericFormScreen(
                        participantId: config.participantId,
                      ),
                    ),
                  );
                },
              ),

            // 3. MÓDULO SLEEPING (Descanso / Sueño)
            if (config.enableSleeping)
              _buildModuleCard(
                context: context,
                title: 'Registrar Sueño / Descanso',
                subtitle: 'Sueño nocturno o siestas',
                icon: Icons.bedtime,
                color: Colors.indigo,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => SleepingFormScreen(
                        participantId: config.participantId,
                      ),
                    ),
                  );
                },
              ),

            // 4. MÓDULO EATING (Ingesta / Nutrición)
            if (config.enableEating)
              _buildModuleCard(
                context: context,
                title: 'Registrar Comida',
                subtitle: 'Tipo, horario, foto y alimentos',
                icon: Icons.restaurant,
                color: Colors.orange,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => EatingFormScreen(
                        participantId: config.participantId,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Widget auxiliar para crear las tarjetas/botones de los 4 módulos
  Widget _buildModuleCard({
    required BuildContext context,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 3,
      margin: const EdgeInsets.only(bottom: 16.0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: color.withValues(alpha: 0.15),
                child: Icon(icon, color: color, size: 32),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, size: 18, color: Colors.grey),
            ],
          ),
        ),
      ),
    );
  }
}