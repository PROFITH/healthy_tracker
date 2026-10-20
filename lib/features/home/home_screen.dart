// lib/features/home/home_screen.dart

import 'package:flutter/material.dart';
import '../../core/constants/app_config.dart';
import '../../core/network/redcap_service.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';
import '../forms/generic/generic_form_screen.dart';
import '../forms/non_wear/non_wear_form_screen.dart';
import '../ema/ema_banner.dart';
import '../ema/ema_config.dart';
import '../ema/ema_settings_screen.dart';
import '../ema/notification_check_screen.dart';

class HomeScreen extends StatelessWidget {
  final AppStudyConfig config;

  const HomeScreen({super.key, required this.config});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('HealthyTracker (${config.participantId})'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sincronizar datos con REDCap',
            onPressed: () async {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Sincronizando registros con REDCap UGR...')),
              );

              final results = await RedCapService.syncAllData(config.participantId);

              if (!context.mounted) return;

              final totalSynced = (results['non_wear'] ?? 0) +
                  (results['generic'] ?? 0) +
                  (results['sleeping'] ?? 0) +
                  (results['eating'] ?? 0) +
                  (results['ema'] ?? 0);

              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Sincronización completada: $totalSynced registros enviados.'),
                  backgroundColor: Colors.teal,
                ),
              );
            },
          ),
          PopupMenuButton<String>(
            onSelected: (value) async {
              final navigator = Navigator.of(context);
              if (value == 'check') {
                navigator.push(MaterialPageRoute(builder: (_) => NotificationCheckScreen(config: config)));
                return;
              }
              final saved = await navigator.push<EmaConfig>(
                MaterialPageRoute(builder: (_) => EmaSettingsScreen(config: config)),
              );
              if (saved != null) {
                navigator.pushReplacement(
                  MaterialPageRoute(builder: (_) => HomeScreen(config: config.withEma(saved))),
                );
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'settings', child: Text('Ajustes de avisos')),
              PopupMenuItem(value: 'check', child: Text('Comprobar avisos')),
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