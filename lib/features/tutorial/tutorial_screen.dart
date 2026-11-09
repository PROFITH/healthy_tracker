// lib/features/tutorial/tutorial_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/text_with_icons.dart';
import '../ema/ema_banner.dart';
import '../ema/ema_config.dart';
import '../ema/ema_prompt.dart';
import '../ema/ema_service.dart';
import '../ema/morning_watcher.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/generic/generic_form_screen.dart';
import '../forms/non_wear/non_wear_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';
import 'form_models.dart';

/// Páginas del tutorial, en el orden en que se ven: los avisos y cómo se
/// contestan, los formularios de la pantalla principal y el cierre.
enum TutorialPage { prompts, randomPrompt, exercisePrompt, nonWear, activity, sleep, meal, end }

/// Tutorial de la app para el participante. Sale una vez tras instalarla, al
/// empezar el estudio, y se vuelve a abrir desde el menú «Ver tutorial».
///
/// Es corto a propósito: explica los avisos (cuándo llegan, cuánto duran y
/// cómo se contestan), enseña cada formulario del participante relleno con
/// un ejemplo y termina recordando que puede registrar lo que quiera sin
/// esperar a ningún aviso.
class TutorialScreen extends StatefulWidget {
  final AppStudyConfig config;

  /// Para las pruebas: día de los ejemplos (por defecto, hoy).
  final DateTime? now;

  const TutorialScreen({super.key, required this.config, this.now});

  /// Ya se vio (o se saltó) el tutorial en este móvil.
  static const String seenKey = 'tutorial_seen';

  static Future<bool> wasSeen() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(seenKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> markSeen() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(seenKey, true);
    } catch (_) {}
  }

  /// Páginas para esta configuración.
  static List<TutorialPage> pagesFor(AppStudyConfig config) {
    final ema = config.ema;
    final fixed = ema.fixedPrompts.values;
    return [
      if (ema.enabled) TutorialPage.prompts,
      if (ema.enabled && (ema.randomPerDay > 0 || fixed.contains(FixedPromptKind.last))) TutorialPage.randomPrompt,
      if (ema.enabled && fixed.contains(FixedPromptKind.exercise)) TutorialPage.exercisePrompt,
      if (config.enableNonWear) TutorialPage.nonWear,
      if (config.enableGenericActivity) TutorialPage.activity,
      if (config.enableSleeping) TutorialPage.sleep,
      if (config.enableEating) TutorialPage.meal,
      TutorialPage.end,
    ];
  }

  @override
  State<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends State<TutorialScreen> {
  final PageController _controller = PageController();
  late final List<TutorialPage> _pages = TutorialScreen.pagesFor(widget.config);
  late final DateTime _now = widget.now ?? DateTime.now();
  int _index = 0;

  AppStudyConfig get _config => widget.config;
  EmaConfig get _ema => widget.config.ema;
  bool get _last => _index == _pages.length - 1;

  @override
  void dispose() {
    // Visto al salir por cualquier camino: «Empezar», «Saltar» o atrás.
    unawaited(TutorialScreen.markSeen());
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_last) {
      Navigator.of(context).pop();
    } else {
      _controller.nextPage(duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  /// "30 minutos", "1 hora", "2 horas" o "1 h 30 min".
  static String _duration(int minutes) {
    if (minutes < 60) return '$minutes minutos';
    final hours = minutes ~/ 60, rest = minutes % 60;
    if (rest == 0) return hours == 1 ? '1 hora' : '$hours horas';
    return '$hours h $rest min';
  }

  static String _clock(int minutes) => EmaConfig.formatClock(minutes);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cómo usar la app'),
        backgroundColor: AppTheme.seed,
        foregroundColor: Colors.white,
        actions: [
          if (!_last)
            TextButton(
              key: const ValueKey('tutorial_skip'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Saltar', style: TextStyle(color: Colors.white, fontSize: 16)),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: _controller,
                onPageChanged: (i) => setState(() => _index = i),
                children: [for (final page in _pages) _page(page)],
              ),
            ),
            _bottomBar(),
          ],
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final inactive = Theme.of(context).colorScheme.outlineVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 16, 12),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: _index == 0
                ? null
                : TextButton(
                    key: const ValueKey('tutorial_previous'),
                    onPressed: () => _controller.previousPage(
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                    ),
                    child: const Text('Anterior'),
                  ),
          ),
          Expanded(
            // En móviles estrechos los puntos se encogen para caber.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    Container(
                      width: i == _index ? 10 : 7,
                      height: i == _index ? 10 : 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _index ? AppTheme.seed : inactive,
                      ),
                    ),
                ],
              ),
            ),
          ),
          FilledButton(
            key: const ValueKey('tutorial_next'),
            onPressed: _next,
            style: FilledButton.styleFrom(backgroundColor: AppTheme.seed),
            child: Text(_last ? 'Empezar' : 'Siguiente'),
          ),
        ],
      ),
    );
  }

  Widget _page(TutorialPage page) {
    final children = switch (page) {
      TutorialPage.prompts => _prompts(),
      TutorialPage.randomPrompt => _randomPrompt(),
      TutorialPage.exercisePrompt => _exercisePrompt(),
      TutorialPage.nonWear => _formPage(
          icon: Icons.watch_off,
          color: NonWearFormScreen.color,
          title: 'Me he quitado el dispositivo',
          when: 'cada vez que te quites alguno de los dispositivos: para ducharte, nadar, porque te molesta...',
          model: NonWearModel(devices: _config.nonWearDevices, now: _now),
        ),
      TutorialPage.activity => _formPage(
          icon: Icons.directions_run,
          color: GenericFormScreen.color,
          title: 'Registrar actividad',
          when: 'cuando hagas ejercicio o una actividad física: caminar, correr, ir en bici, limpiar...',
          model: ActivityModel(now: _now),
        ),
      TutorialPage.sleep => _formPage(
          icon: Icons.bedtime,
          color: SleepingFormScreen.color,
          title: 'Registrar sueño',
          when: 'cada mañana al levantarte, y después de una siesta.',
          model: SleepModel(now: _now),
        ),
      TutorialPage.meal => _formPage(
          icon: Icons.restaurant,
          color: EatingFormScreen.color,
          title: 'Registrar comida',
          when: 'cada vez que comas, también si picas algo entre horas. Si puedes, haz la foto antes de empezar; lo más importante es la hora.',
          model: MealModel(now: _now),
        ),
      TutorialPage.end => _end(),
    };
    return ListView(
      key: PageStorageKey(page.name),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      children: children,
    );
  }

  Widget _header(IconData icon, Color color, String title) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(icon, color: context.accent(color), size: 28),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold))),
          ],
        ),
      );

  Widget _paragraph(String text, {bool bold = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(text, style: TextStyle(fontSize: 16, fontWeight: bold ? FontWeight.bold : null)),
      );

  Widget _item(IconData icon, Color color, String title, String subtitle) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: context.accent(color)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: TextWithIcons(subtitle),
      );

  List<Widget> _prompts() {
    final ema = _ema;
    final fixed = ema.fixedPrompts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final unlock = MorningWatcher.supported && ema.unlockDetection;
    final random = EmaService.notificationText(EmaKind.random);
    final expiry = ema.expiryMinutes;
    return [
      _header(Icons.notifications_active, Colors.deepOrange, 'Los avisos del móvil'),
      _paragraph(
        'Desde mañana y durante ${ema.days} días, el móvil te avisará ${ema.totalPerDay} veces al día con una '
        'notificación como esta. Tócala para contestar:',
      ),
      NotificationModel(title: random.title, body: random.body),
      const SizedBox(height: 16),
      _paragraph('Cada día:', bold: true),
      for (final prompt in fixed)
        switch (prompt.value) {
          FixedPromptKind.sleep => _item(
              Icons.bedtime,
              SleepingFormScreen.color,
              unlock ? 'Por la mañana · ¿Qué tal has dormido?' : '${_clock(prompt.key)} · ¿Qué tal has dormido?',
              unlock
                  ? 'Salta la primera vez que desbloqueas el móvil desde las ${_clock(ema.morningWatchMinute)}; si no '
                      'lo miras antes, a las ${_clock(prompt.key)}. Abre el registro de sueño.'
                  : 'Abre el registro de sueño.',
            ),
          FixedPromptKind.meal => _item(
              Icons.restaurant,
              EatingFormScreen.color,
              '${_clock(prompt.key)} · Registro de comida',
              'Abre el registro de comida.',
            ),
          FixedPromptKind.exercise => _item(
              Icons.directions_run,
              GenericFormScreen.color,
              '${_clock(prompt.key)} · Cierre del día',
              'Si hiciste ejercicio y si te quitaste algún dispositivo.',
            ),
          FixedPromptKind.last => _item(
              Icons.notifications_active,
              Colors.teal,
              '${_clock(prompt.key)} · ¿Qué estabas haciendo?',
              'El último aviso del día.',
            ),
        },
      if (ema.randomPerDay > 0)
        _item(
          Icons.shuffle,
          Colors.teal,
          ema.randomPerDay == 1 ? '1 aviso a una hora al azar' : '${ema.randomPerDay} avisos a horas al azar',
          '«¿Qué estabas haciendo?», entre las ${_clock(ema.firstMinute)} y las ${_clock(ema.lastMinute)}.',
        ),
      const SizedBox(height: 8),
      _paragraph(
        'Tienes ${_duration(expiry)} para contestar «¿Qué estabas haciendo?» y '
        '${_duration(ema.fixedExpiryMinutes)} para los de sueño, comida y cierre del día. La notificación se queda en '
        'la barra del móvil hasta que contestas o se acaba el tiempo.',
      ),
      _paragraph('Si se te pasa alguno, no pasa nada: contesta el siguiente cuando llegue.', bold: true),
      _paragraph('Si abres la app sin tocar la notificación, los avisos por contestar aparecen arriba:'),
      IgnorePointer(
        child: PendingPromptCard(
          kind: EmaKind.random,
          scheduledTime: _now.subtract(const Duration(minutes: 5)),
          remaining: Duration(minutes: expiry > 5 ? expiry - 5 : expiry),
        ),
      ),
    ];
  }

  List<Widget> _randomPrompt() {
    final ema = _ema;
    final last = ema.fixedPrompts.containsValue(FixedPromptKind.last);
    final random = ema.randomPerDay;
    final times = [
      if (random > 0) random == 1 ? 'una vez al día a una hora al azar' : '$random veces al día a horas al azar',
      if (last) 'la última a las ${_clock(ema.lastMinute)}',
    ].join(' y ');
    return [
      _header(Icons.notifications_active, Colors.teal, 'Contestar «¿Qué estabas haciendo?»'),
      _paragraph(
        'Llega ${times.isEmpty ? 'a lo largo del día' : times} y pregunta qué hacías a la hora en que llegó. '
        'Toca la actividad (si no está entre los botones, búscala en «Otra actividad») y marca cuándo empezaste '
        'y terminaste: te propone los ${ema.recallMinutes} minutos anteriores. Si aún la estás haciendo, marca '
        '«Todavía la sigo haciendo». Solo lleva unos segundos.',
      ),
      RandomPromptModel(now: _now, recallMinutes: ema.recallMinutes),
    ];
  }

  List<Widget> _exercisePrompt() {
    final minute = _ema.fixedPrompts.entries.firstWhere((e) => e.value == FixedPromptKind.exercise).key;
    return [
      _header(Icons.nights_stay, GenericFormScreen.color, 'Contestar el cierre del día'),
      _paragraph(
        'Llega cada día a las ${_clock(minute)}. Dos preguntas: si has hecho ejercicio (si sí, añade cada sesión) '
        'y si te has quitado algún dispositivo. Un «No» también es un dato muy útil.',
      ),
      ExercisePromptModel(now: _now, showLogged: _config.enableGenericActivity),
    ];
  }

  List<Widget> _formPage({
    required IconData icon,
    required Color color,
    required String title,
    required String when,
    required Widget model,
  }) =>
      [
        _header(icon, color, title),
        _paragraph('Cuándo: $when'),
        model,
      ];

  List<Widget> _end() {
    final ema = _ema.enabled;
    final buttons = [
      if (_config.enableEating) (Icons.restaurant, EatingFormScreen.color, 'Comida'),
      if (_config.enableSleeping) (Icons.bedtime, SleepingFormScreen.color, 'Sueño'),
      if (_config.enableGenericActivity) (Icons.directions_run, GenericFormScreen.color, 'Actividad'),
      if (_config.enableNonWear) (Icons.watch_off, NonWearFormScreen.color, 'Sin dispositivo'),
    ];
    return [
      const Icon(Icons.check_circle, size: 72, color: Colors.green),
      const SizedBox(height: 12),
      Text(
        ema ? 'No hace falta esperar al aviso' : '¡Ya está!',
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      _paragraph(
        ema
            ? 'Además de contestar los avisos, puedes apuntar lo que quieras en cualquier momento desde los botones '
                'de la pantalla principal:'
            : 'Apunta lo que quieras en cualquier momento desde los botones de la pantalla principal:',
      ),
      if (buttons.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (icon, color, label) in buttons)
                Chip(
                  avatar: Icon(icon, color: context.accent(color), size: 20),
                  label: Text(label),
                  backgroundColor: context.tint(color),
                  side: BorderSide.none,
                ),
            ],
          ),
        ),
      _item(Icons.schedule, Colors.teal, 'Apúntalo cuanto antes', 'Mejor en el momento, mientras lo recuerdas.'),
      _item(Icons.wifi_off, Colors.teal, 'Sin internet también', 'Todo se guarda en el móvil.'),
      _item(Icons.help_outline, Colors.teal, '¿Dudas o un error?', 'Díselo al equipo del estudio.'),
      _item(
        Icons.more_vert,
        Colors.teal,
        'Para volver a ver esta guía',
        'Toca [menu] arriba a la derecha de la pantalla principal y elige «Ver tutorial».',
      ),
      const SizedBox(height: 12),
      _paragraph('Toca «Empezar» para ir a la pantalla principal.'),
    ];
  }
}
