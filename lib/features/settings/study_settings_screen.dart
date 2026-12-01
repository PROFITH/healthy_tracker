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
import '../strap_days/strap_day_service.dart';
import '../strap_days/strap_days.dart';

/// «Ajustes del estudio»: lo que toca el equipo del estudio, no el
/// participante. Las dos conexiones (REDCap y Google Drive) al mismo nivel,
/// los avisos y la exportación a un archivo.
class StudySettingsScreen extends StatefulWidget {
  final AppStudyConfig config;

  /// Se llama con los ajustes de avisos nuevos al guardarlos.
  final ValueChanged<EmaConfig>? onEmaChanged;

  /// Se llama con la configuración nueva al activar o quitar un formulario.
  final ValueChanged<AppStudyConfig>? onConfigChanged;

  const StudySettingsScreen({super.key, required this.config, this.onEmaChanged, this.onConfigChanged});

  @override
  State<StudySettingsScreen> createState() => _StudySettingsScreenState();
}

class _StudySettingsScreenState extends State<StudySettingsScreen> {
  late AppStudyConfig _config = widget.config;
  BedCalibrationConfig _bed = const BedCalibrationConfig();
  StrapDaysConfig _strap = const StrapDaysConfig();
  StrapDayPlan? _strapPlan;

  @override
  void initState() {
    super.initState();
    BedCalibrationConfig.load().then((bed) {
      if (mounted) setState(() => _bed = bed);
    });
    _loadStrap();
  }

  Future<void> _loadStrap() async {
    final strap = await StrapDaysConfig.load();
    final plan = strap.enabled ? await StrapDayService.loadPlan() : null;
    if (mounted) {
      setState(() {
        _strap = strap;
        _strapPlan = plan?.participantId == _config.participantId ? plan : null;
      });
    }
  }

  /// Activa o desactiva los días de banda; al activarlos, sortea los días
  /// (el periodo empieza mañana) si el participante aún no los tiene.
  Future<void> _saveStrap(StrapDaysConfig strap, {bool redraw = false}) async {
    await strap.save();
    final service = StrapDayService();
    if (redraw || !strap.enabled) await service.clear();
    final plan = strap.enabled ? await service.ensureDrawn(_config.participantId, strap) : null;
    if (mounted) {
      setState(() {
        _strap = strap;
        _strapPlan = plan;
      });
    }
  }

  String _strapSummary() {
    final plan = _strapPlan;
    if (!_strap.enabled) return 'La banda de pecho todo el día en 2 días sorteados (1 laborable + 1 de fin de semana)';
    if (plan == null) return 'Sin sortear';
    return plan.strapDays
        .map((d) => '${strapDayLabel(d.date)}${d.swapped ? ' (cambiado; salió el ${strapDayLabel(d.drawnDate)})' : ''}')
        .join(' y ');
  }

  Future<void> _saveForms(AppStudyConfig config) async {
    setState(() => _config = config);
    await config.save();
    widget.onConfigChanged?.call(config);
  }

  /// Cambia la lista de dispositivos sin volver a dar de alta. Los registros
  /// ya guardados se quedan con el nombre que tenían.
  Future<void> _editDevices() async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _DevicesDialog(initial: _config.nonWearDevices.join(', ')),
    );
    if (text == null || !mounted) return;
    final devices = AppStudyConfig.parseDevices(text);
    // Sin dispositivos no tiene sentido «Sin dispositivo»: se apaga.
    await _saveForms(_config.withForms(devices: devices, nonWear: devices.isEmpty ? false : null));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(devices.isEmpty ? 'Sin dispositivos: «Sin dispositivo» queda apagado.' : 'Dispositivos guardados.'),
    ));
  }

  Widget _formSwitch(String key, IconData icon, Color color, String title, bool value, ValueChanged<bool>? onChanged,
          {String? subtitle}) =>
      SwitchListTile(
        key: ValueKey(key),
        secondary: Icon(icon, color: color),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        value: value,
        onChanged: onChanged,
      );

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
          _header('Formularios'),
          Card(
            child: Column(
              children: [
                _formSwitch('study_form_eating', Icons.restaurant, Colors.orange, 'Comida', _config.enableEating,
                    (on) => _saveForms(_config.withForms(eating: on))),
                _formSwitch('study_form_sleeping', Icons.bedtime, Colors.indigo, 'Sueño', _config.enableSleeping,
                    (on) => _saveForms(_config.withForms(sleeping: on))),
                _formSwitch('study_form_generic', Icons.directions_run, Colors.green, 'Actividad',
                    _config.enableGenericActivity, (on) => _saveForms(_config.withForms(generic: on))),
                _formSwitch(
                  'study_form_non_wear',
                  Icons.watch_off,
                  Colors.red,
                  'Sin dispositivo',
                  _config.enableNonWear,
                  _config.nonWearDevices.isEmpty && !_config.enableNonWear
                      ? null
                      : (on) => _saveForms(_config.withForms(nonWear: on)),
                  subtitle: _config.nonWearDevices.isEmpty
                      ? 'Sin dispositivos: añádelos abajo para activarlo'
                      : _config.nonWearDevices.join(', '),
                ),
                ListTile(
                  key: const ValueKey('study_devices_edit'),
                  leading: const Icon(Icons.edit_outlined),
                  title: const Text('Dispositivos que lleva'),
                  subtitle: const Text('Los que salen en «Sin dispositivo» y en el cierre del día'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _editDevices,
                ),
              ],
            ),
          ),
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
          _header('Días de banda'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  key: const ValueKey('study_strap_enabled'),
                  secondary: const Icon(Icons.monitor_heart_outlined),
                  title: const Text('Días de banda (Polar H10)'),
                  subtitle: Text(_strapSummary(), key: const ValueKey('study_strap_summary')),
                  value: _strap.enabled,
                  onChanged: (on) => _saveStrap(_strap.copyWith(enabled: on)),
                ),
                if (_strap.enabled) ...[
                  const Divider(height: 1),
                  ListTile(
                    key: const ValueKey('study_strap_redraw'),
                    leading: const Icon(Icons.casino_outlined),
                    title: const Text('Volver a sortear'),
                    subtitle: const Text('Solo en la visita del Día 0: el periodo empieza mañana'),
                    onTap: () => _saveStrap(_strap, redraw: true),
                  ),
                ],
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

/// Diálogo de los dispositivos: es dueño de su campo de texto, que se libera
/// cuando el diálogo termina de cerrarse.
class _DevicesDialog extends StatefulWidget {
  final String initial;
  const _DevicesDialog({required this.initial});

  @override
  State<_DevicesDialog> createState() => _DevicesDialogState();
}

class _DevicesDialogState extends State<_DevicesDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Dispositivos que lleva'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('study_devices_field'),
              controller: _controller,
              autofocus: true,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                helperText: 'Separados por comas.',
                border: OutlineInputBorder(),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('study_devices_default'),
                onPressed: () => _controller.text = AppStudyConfig.defaultDevices.join(', '),
                child: const Text('Poner los del protocolo'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
          FilledButton(
            key: const ValueKey('study_devices_save'),
            onPressed: () => Navigator.of(context).pop(_controller.text),
            child: const Text('Guardar'),
          ),
        ],
      );
}
