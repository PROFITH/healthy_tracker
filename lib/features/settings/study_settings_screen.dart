// lib/features/settings/study_settings_screen.dart

import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../bed_calibration/bed_calibration_config.dart';
import '../bed_calibration/bed_calibration_screen.dart';
import '../cooper/cooper_config.dart';
import '../cooper/cooper_screen.dart';
import '../ema/ema_config.dart';
import '../ema/ema_settings_screen.dart';
import '../ema/notification_check_screen.dart';
import 'connection_tiles.dart';
import 'export_records.dart';

/// «Ajustes del estudio»: lo que toca el equipo del estudio, no el
/// participante. Las dos conexiones (REDCap y Google Drive) al mismo nivel,
/// los avisos y la exportación a un archivo.
class StudySettingsScreen extends StatefulWidget {
  final AppStudyConfig config;

  /// Se llama con los ajustes de avisos nuevos al guardarlos.
  final ValueChanged<EmaConfig>? onEmaChanged;

  const StudySettingsScreen({super.key, required this.config, this.onEmaChanged});

  @override
  State<StudySettingsScreen> createState() => _StudySettingsScreenState();
}

class _StudySettingsScreenState extends State<StudySettingsScreen> {
  late AppStudyConfig _config = widget.config;
  BedCalibrationConfig _bed = const BedCalibrationConfig();

  @override
  void initState() {
    super.initState();
    BedCalibrationConfig.load().then((bed) {
      if (mounted) setState(() => _bed = bed);
    });
  }

  Future<void> _saveBed(BedCalibrationConfig bed) async {
    setState(() => _bed = bed);
    await bed.save();
  }

  Widget _minutesTile(String key, String title, int value, ValueChanged<int> onChanged) => ListTile(
        title: Text(title),
        trailing: DropdownButton<int>(
          key: ValueKey(key),
          value: value,
          items: [
            for (final m in {...const [2, 5, 10, 15, 20], value}.toList()..sort())
              DropdownMenuItem(value: m, child: Text('$m min')),
          ],
          onChanged: (m) {
            if (m != null) onChanged(m);
          },
        ),
      );

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Text(text, style: TextStyle(fontWeight: FontWeight.bold, color: context.accent(AppTheme.seed))),
      );

  String _emaSummary() {
    final ema = _config.ema;
    if (!ema.enabled) return 'Desactivados';
    return '${ema.totalPerDay} al día durante ${ema.days} días, de ${EmaConfig.formatClock(ema.firstMinute)} a '
        '${EmaConfig.formatClock(ema.lastMinute)}';
  }

  Future<void> _openEmaSettings() async {
    final saved = await Navigator.of(context).push<EmaConfig>(
      MaterialPageRoute(builder: (_) => EmaSettingsScreen(config: _config)),
    );
    if (saved == null || !mounted) return;
    setState(() => _config = _config.withEma(saved));
    widget.onEmaChanged?.call(saved);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes del estudio'),
        backgroundColor: AppTheme.seed,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.person_outline),
            title: const Text('Participante'),
            subtitle: Text(_config.participantId, key: const ValueKey('study_participant')),
          ),
          _header('Conexiones'),
          ConnectionTiles(onChanged: () => setState(() {})),
          _header('Avisos'),
          Card(
            child: Column(
              children: [
                ListTile(
                  key: const ValueKey('study_ema_settings'),
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Ajustes de avisos'),
                  subtitle: Text(_emaSummary()),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _openEmaSettings,
                ),
                const Divider(height: 1),
                ListTile(
                  key: const ValueKey('study_check'),
                  leading: const Icon(Icons.rule),
                  title: const Text('Comprobar avisos'),
                  subtitle: const Text('Permisos, avisos programados y pruebas'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => NotificationCheckScreen(config: _config)),
                  ),
                ),
              ],
            ),
          ),
          _header('Prueba de la cama'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('study_bed_enabled'),
                  secondary: const Icon(Icons.bed_outlined),
                  title: const Text('Prueba de la cama'),
                  subtitle: Text(_bed.enabled
                      ? 'La pantalla principal la ofrece hasta que se haga. ${_bed.summary}.'
                      : 'Calibra el sensor de debajo del colchón la primera noche'),
                  value: _bed.enabled,
                  onChanged: (on) => _saveBed(_bed.copyWith(enabled: on)),
                ),
                if (_bed.enabled) ...[
                  const Divider(height: 1),
                  _minutesTile('study_bed_empty', 'Cama vacía', _bed.emptyMinutes,
                      (m) => _saveBed(_bed.copyWith(emptyMinutes: m))),
                  _minutesTile('study_bed_lying', 'Tumbado', _bed.lyingMinutes,
                      (m) => _saveBed(_bed.copyWith(lyingMinutes: m))),
                  SwitchListTile(
                    key: const ValueKey('study_bed_sides'),
                    title: const Text('Tumbado de los dos lados'),
                    subtitle: const Text('Mitad del tiempo sobre cada costado'),
                    value: _bed.twoSides,
                    onChanged: (on) => _saveBed(_bed.copyWith(twoSides: on)),
                  ),
                  SwitchListTile(
                    key: const ValueKey('study_bed_partner'),
                    title: const Text('Paso de la pareja'),
                    subtitle: Text('La pareja sola en su lado, ${_bed.partnerMinutes} min; se puede saltar'),
                    value: _bed.partner,
                    onChanged: (on) => _saveBed(_bed.copyWith(partner: on)),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('study_bed_run'),
                    leading: const Icon(Icons.play_circle_outline),
                    title: const Text('Hacer la prueba ahora'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BedCalibrationScreen(participantId: _config.participantId, config: _bed),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _header('Prueba de Cooper'),
          Card(
            child: ListTile(
              key: const ValueKey('study_cooper_run'),
              leading: const Icon(Icons.directions_run),
              title: const Text('Hacer la prueba de Cooper'),
              subtitle: const Text('12 min corriendo, con el móvil en el bolsillo conectado a la banda de pecho. '
                  'La guía el evaluador/a en la visita'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final cooper = await CooperConfig.load();
                if (!context.mounted) return;
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CooperScreen(participantId: _config.participantId, config: cooper),
                  ),
                );
              },
            ),
          ),
          _header('Datos'),
          Card(
            child: ListTile(
              key: const ValueKey('study_export'),
              leading: const Icon(Icons.save_alt),
              title: const Text('Exportar registros a un archivo'),
              subtitle: const Text('Para pasarlos por cable al ordenador'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => exportRecords(context, _config.participantId),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Esta pantalla es para el equipo del estudio; el participante no necesita tocarla.',
            style: context.hintStyle,
          ),
        ],
      ),
    );
  }
}
