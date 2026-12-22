// lib/features/home/home_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/database/database_helper.dart';
import '../../core/export/drive_upload.dart';
import '../../core/network/auto_sync.dart';
import '../../core/network/redcap_service.dart';
import '../../core/network/redcap_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/redcap_error_text.dart';
import '../../core/widgets/text_with_icons.dart';
import '../../core/widgets/version_footer.dart';
import '../bed_calibration/bed_calibration_config.dart';
import '../bed_calibration/bed_calibration_repository.dart';
import '../bed_calibration/bed_calibration_screen.dart';
import '../ema/ema_banner.dart';
import '../ema/ema_repository.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/generic/generic_form_screen.dart';
import '../forms/non_wear/non_wear_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';
import '../settings/drive_upload_screen.dart';
import '../settings/redcap_settings_screen.dart';
import '../settings/study_settings_screen.dart';
import '../strap_days/strap_day_screen.dart';
import '../strap_days/strap_day_service.dart';
import '../strap_days/strap_days.dart';
import '../tutorial/tutorial_screen.dart';

/// Pantalla principal: los avisos por contestar, lo registrado hoy y un botón
/// grande por cada cosa que se puede apuntar. Lo del equipo del estudio
/// (conexiones, avisos, exportar) está en el menú, en «Ajustes del estudio».
class HomeScreen extends StatefulWidget {
  final AppStudyConfig config;

  /// Abre el tutorial al entrar: tras empezar el estudio, o al arrancar si
  /// aún no se ha visto.
  final bool showTutorial;

  const HomeScreen({super.key, required this.config, this.showTutorial = false});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late AppStudyConfig _config = widget.config;
  Map<String, int> _today = const {};

  /// «Día 3 de 7 · hoy 2 de 3 avisos contestados» (null fuera de los días
  /// con avisos).
  String? _progress;

  /// Prueba de la cama: ajustes y si ya está hecha.
  BedCalibrationConfig _bed = const BedCalibrationConfig();
  bool _bedDone = true;

  /// Días de banda: ajustes y sorteo (null si están desactivados).
  StrapDaysConfig _strap = const StrapDaysConfig();
  StrapDayPlan? _strapPlan;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Lo nuevo sale al abrir la app, sin esperar a ⟳.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _upload();
      _refreshToday();
      _refreshBed();
      _refreshStrap();
    });
    if (widget.showTutorial) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openTutorial();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _upload();
      _refreshToday();
      _refreshStrap();
    }
  }

  /// Envía lo nuevo por la conexión configurada; tras guardar un formulario,
  /// aunque haga poco del último envío.
  void _upload({bool afterForm = false}) {
    unawaited(AutoSync.maybeSend(
      _config.participantId,
      minInterval: afterForm ? AutoSync.afterFormInterval : AutoSync.interval,
    ));
  }

  Future<void> _refreshToday() async {
    try {
      final counts = await DatabaseHelper.instance.countsOn(_config.participantId, DateTime.now());
      final progress = await _studyProgress();
      if (mounted) {
        setState(() {
          _today = counts;
          _progress = progress;
        });
      }
    } catch (e) {
      debugPrint('No se pudo leer lo registrado hoy: $e');
    }
  }

  /// En qué día del estudio está y cuántos avisos de hoy ha contestado.
  Future<String?> _studyProgress() async {
    final ema = _config.ema;
    if (!ema.enabled) return null;
    final repository = EmaRepository();
    final first = await repository.firstScheduledDay(_config.participantId);
    if (first == null) return null;
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day).difference(first).inDays + 1;
    if (day < 1 || day > ema.days) return null;
    final today = await repository.todayProgress(_config.participantId, now);
    final parts = [
      'Día $day de ${ema.days}',
      if (today.fired > 0) 'hoy ${today.answered} de ${today.fired} avisos contestados',
    ];
    final last = day == ema.days ? '. Último día: ¡gracias por llegar hasta aquí!' : '';
    return '${parts.join(' · ')}$last';
  }

  Future<void> _refreshBed() async {
    try {
      final bed = await BedCalibrationConfig.load();
      final done = !bed.enabled || await BedCalibrationRepository().lastCompleted(_config.participantId) != null;
      if (!mounted) return;
      setState(() {
        _bed = bed;
        _bedDone = done;
      });
    } catch (e) {
      debugPrint('No se pudo leer la prueba de la cama: $e');
    }
  }

  Future<void> _refreshStrap() async {
    try {
      final strap = await StrapDaysConfig.load();
      final plan = strap.enabled ? await StrapDayService().ensureDrawn(_config.participantId, strap) : null;
      if (!mounted) return;
      setState(() {
        _strap = strap;
        _strapPlan = plan;
      });
    } catch (e) {
      debugPrint('No se pudieron leer los días de banda: $e');
    }
  }

  Future<void> _openStrapDays() async {
    final plan = _strapPlan;
    if (plan == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StrapDayScreen(participantId: _config.participantId, plan: plan, config: _strap),
      ),
    );
    await _refreshStrap();
  }

  Widget _strapCard(StrapDayPlan plan) {
    final today = plan.strapDayOn(DateTime.now()) != null;
    final recording = StrapSession.instance.recording;
    final days = plan.strapDays.map((d) => strapDayLabel(d.date)).join(' y ');
    final upcoming = plan.strapDays.any((d) => !d.date.isBefore(DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day)));
    if (!today && !recording && !upcoming) return const SizedBox.shrink();
    return Card(
      key: const ValueKey('home_strap'),
      color: today || recording ? context.tint(StrapDayScreen.color) : null,
      child: ListTile(
        leading: Icon(Icons.monitor_heart_outlined, color: context.accent(StrapDayScreen.color)),
        title: Text(recording
            ? 'Banda de pecho grabando'
            : today
                ? 'Hoy toca la banda de pecho'
                : 'Días de banda: $days'),
        subtitle: Text(recording
            ? 'Toca para verla o terminar al acostarte'
            : today
                ? 'Póntela y toca aquí para conectarla'
                : 'Te avisaremos la víspera. Toca si necesitas cambiar un día'),
        trailing: const Icon(Icons.chevron_right),
        onTap: _openStrapDays,
      ),
    );
  }

  Future<void> _openBedCalibration() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => BedCalibrationScreen(participantId: _config.participantId, config: _bed)),
    );
    _upload(afterForm: true);
    await _refreshBed();
  }

  /// Abre un formulario y, al volver, actualiza el resumen y envía lo nuevo.
  Future<void> _openForm(Widget form) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => form));
    _upload(afterForm: true);
    await _refreshToday();
  }

  void _openTutorial() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => TutorialScreen(config: _config)));
  }

  Future<void> _openStudySettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StudySettingsScreen(
          config: _config,
          onEmaChanged: (ema) {
            if (mounted) setState(() => _config = _config.withEma(ema));
          },
          onConfigChanged: (config) {
            if (mounted) setState(() => _config = config);
          },
        ),
      ),
    );
    if (mounted) setState(() {});
    await _refreshBed();
    await _refreshStrap();
  }

  Future<void> _openRedcapSettings() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const RedcapSettingsScreen()));
    if (mounted) setState(() {});
  }

  Future<void> _openDriveUpload() async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const DriveUploadScreen()));
    if (mounted) setState(() {});
  }

  static int _total(Map<String, int> counts) => counts.values.fold(0, (sum, n) => sum + n);

  /// ⟳: envía lo pendiente a Google Drive si está configurado, si no a REDCap
  /// con token; sin nada de eso, cuenta lo guardado en el móvil y dice dónde
  /// se configura la conexión.
  Future<void> _sync() async {
    if (DriveUploadSettings.instance.isConfigured) {
      await _sendToDrive();
      return;
    }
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
            'Para enviarlos hay que configurar una conexión en el menú [menu] → «Ajustes del estudio» → '
            '«Conexiones». Después, este botón enviará todo lo pendiente.',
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
      if (configure == true && mounted) await _openStudySettings();
      return;
    }

    messenger.showSnackBar(
      const SnackBar(content: Text('Sincronizando registros con REDCap...')),
    );

    final totalSynced = _total(await RedCapService.syncAllData(_config.participantId));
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

  /// ⟳ con el envío a Google Drive: envía ya lo que no ha salido del móvil.
  Future<void> _sendToDrive() async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(const SnackBar(content: Text('Enviando los registros a Google Drive...')));
    String count(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';
    try {
      final result = await DriveUpload.uploadNew(_config.participantId);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text(result.records == 0
              ? 'No hay nada nuevo: todo lo guardado ya ha salido del móvil.'
              : 'Enviados a Google Drive: ${count(result.records, 'registro', 'registros')}'
                  '${result.photos == 0 ? '' : ' y ${count(result.photos, 'foto', 'fotos')}'}.'
                  '${result.skippedFiles == 0 ? '' : ' ${result.skippedFiles == 1 ? 'Una foto o vídeo es demasiado grande' : '${result.skippedFiles} fotos o vídeos son demasiado grandes'} para Drive: pásalos con «Exportar registros a un archivo».'}'),
          backgroundColor: Colors.teal,
        ),
      );
    } on DriveUploadError catch (error) {
      messenger.hideCurrentSnackBar();
      final remaining = _total(await RedCapService.pendingCounts());
      if (!mounted) return;
      final review = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          key: const ValueKey('drive_failed'),
          title: const Text('No se pudo enviar a Google Drive'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(error.message),
                if (error.detail != null) ...[
                  const SizedBox(height: 6),
                  SelectableText('Detalle técnico: ${error.detail}', style: TextStyle(fontSize: 12, color: context.hint)),
                ],
                const SizedBox(height: 12),
                Text(
                  '${remaining == 1 ? 'Queda 1 registro guardado' : 'Quedan $remaining registros guardados'} '
                  'en este móvil, a salvo: se enviarán la próxima vez.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const ValueKey('drive_failed_settings'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Revisar el envío'),
            ),
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cerrar')),
          ],
        ),
      );
      if (review == true && mounted) await _openDriveUpload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final tiles = <Widget>[
      if (config.enableEating)
        _ActionTile(
          key: const ValueKey('home_meal'),
          icon: Icons.restaurant,
          color: EatingFormScreen.color,
          title: 'Comida',
          subtitle: 'Foto y qué has comido',
          onTap: () => _openForm(EatingFormScreen(participantId: config.participantId)),
        ),
      if (config.enableSleeping)
        _ActionTile(
          key: const ValueKey('home_sleep'),
          icon: Icons.bedtime,
          color: SleepingFormScreen.color,
          title: 'Sueño',
          subtitle: 'La noche o una siesta',
          onTap: () => _openForm(SleepingFormScreen(participantId: config.participantId)),
        ),
      if (config.enableGenericActivity)
        _ActionTile(
          key: const ValueKey('home_activity'),
          icon: Icons.directions_run,
          color: GenericFormScreen.color,
          title: 'Actividad',
          subtitle: 'Caminar, correr, limpiar...',
          onTap: () => _openForm(GenericFormScreen(participantId: config.participantId)),
        ),
      if (config.enableNonWear)
        _ActionTile(
          key: const ValueKey('home_non_wear'),
          icon: Icons.watch_off,
          color: NonWearFormScreen.color,
          title: 'Sin dispositivo',
          subtitle: 'Me lo he quitado un rato',
          onTap: () => _openForm(
            NonWearFormScreen(
              participantId: config.participantId,
              availableDevices: config.removableDevices.isEmpty ? config.nonWearDevices : config.removableDevices,
            ),
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('HealthyTracker'),
        backgroundColor: AppTheme.seed,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            key: const ValueKey('home_sync'),
            icon: const Icon(Icons.sync),
            tooltip: DriveUploadSettings.instance.isConfigured
                ? 'Enviar los registros a Google Drive'
                : 'Sincronizar datos con REDCap',
            onPressed: _sync,
          ),
          PopupMenuButton<String>(
            key: const ValueKey('home_menu'),
            onSelected: (value) async {
              switch (value) {
                case 'tutorial':
                  _openTutorial();
                case 'theme':
                  await showThemeDialog(context);
                case 'study':
                  await _openStudySettings();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'tutorial',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.school_outlined),
                  title: Text('Ver tutorial'),
                ),
              ),
              PopupMenuItem(
                value: 'theme',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.brightness_6_outlined),
                  title: Text('Tema claro u oscuro'),
                ),
              ),
              PopupMenuDivider(),
              PopupMenuItem(
                value: 'study',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.settings_outlined),
                  title: Text('Ajustes del estudio'),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: const VersionFooter(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          // Avisos por contestar (EMA)
          if (config.ema.enabled)
            EmaBanner(
              participantId: config.participantId,
              recallMinutes: config.ema.recallMinutes,
              onAnswered: _refreshToday,
            ),
          if (_strap.enabled && _strapPlan != null) _strapCard(_strapPlan!),
          if (_bed.enabled && !_bedDone)
            Card(
              key: const ValueKey('home_bed'),
              color: context.tint(BedCalibrationScreen.color),
              child: ListTile(
                leading: Icon(Icons.bed_outlined, color: context.accent(BedCalibrationScreen.color)),
                title: const Text('Prueba de la cama'),
                subtitle: const Text('Hazla esta noche antes de acostarte, con el sensor ya bajo el colchón'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openBedCalibration,
              ),
            ),
          _TodayCard(counts: _today, participantId: config.participantId, progress: _progress),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text('¿Qué quieres registrar?', style: Theme.of(context).textTheme.titleMedium),
          ),
          if (tiles.isEmpty)
            Card(
              key: const ValueKey('home_no_forms'),
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('No hay formularios activados'),
                subtitle: const Text('El equipo del estudio los activa en ⋮ → Ajustes del estudio → Formularios.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openStudySettings,
              ),
            ),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.25,
            children: tiles,
          ),
          const SizedBox(height: 16),
          Text(
            'No hace falta esperar a los avisos: apunta lo que quieras en cualquier momento.',
            textAlign: TextAlign.center,
            style: context.hintStyle,
          ),
        ],
      ),
    );
  }
}

/// Botón grande de la pantalla principal.
class _ActionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ActionTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: context.tint(color),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 34, color: context.accent(color)),
              const Spacer(),
              Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 2),
              Text(subtitle, style: context.hintStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo registrado hoy, para que el participante vea que se guardó.
class _TodayCard extends StatelessWidget {
  final Map<String, int> counts;
  final String participantId;
  final String? progress;

  const _TodayCard({required this.counts, required this.participantId, this.progress});

  static const _weekdays = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

  static String plural(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    int of(String key) => counts[key] ?? 0;
    final parts = <(IconData, Color, String)>[
      if (of('eating') > 0) (Icons.restaurant, EatingFormScreen.color, plural(of('eating'), 'comida', 'comidas')),
      if (of('sleeping') > 0)
        (Icons.bedtime, SleepingFormScreen.color, plural(of('sleeping'), 'registro de sueño', 'registros de sueño')),
      if (of('generic') > 0)
        (Icons.directions_run, GenericFormScreen.color, plural(of('generic'), 'actividad', 'actividades')),
      if (of('non_wear') > 0)
        (Icons.watch_off, NonWearFormScreen.color, plural(of('non_wear'), 'rato sin dispositivo', 'ratos sin dispositivo')),
      if (of('ema') > 0)
        (Icons.notifications_active, Colors.deepOrange, plural(of('ema'), 'aviso contestado', 'avisos contestados')),
    ];
    return Card(
      key: const ValueKey('home_today'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.today, color: context.accent(AppTheme.seed)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Hoy, ${_weekdays[now.weekday - 1]} ${now.day}/${now.month}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
                Text(participantId, style: context.hintStyle),
              ],
            ),
            if (progress != null) ...[
              const SizedBox(height: 6),
              Text(progress!, key: const ValueKey('home_progress'), style: TextStyle(color: context.accent(AppTheme.seed), fontWeight: FontWeight.w600)),
            ],
            const SizedBox(height: 10),
            if (parts.isEmpty)
              const Text('Todavía no has registrado nada hoy.', style: TextStyle(fontSize: 15))
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (icon, color, text) in parts)
                    Chip(
                      avatar: Icon(icon, size: 18, color: context.accent(color)),
                      label: Text(text),
                      visualDensity: VisualDensity.compact,
                      side: BorderSide.none,
                      backgroundColor: context.tint(color),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
