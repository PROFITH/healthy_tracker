// lib/features/tutorial/tutorial_screen.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_config.dart';
import '../../core/widgets/text_with_icons.dart';
import '../ema/ema_config.dart';
import '../ema/ema_prompt.dart';
import '../ema/ema_service.dart';
import '../ema/morning_watcher.dart';
import 'form_models.dart';

/// Páginas del tutorial, en el orden en que se ven.
enum TutorialPage { welcome, prompts, nonWear, activity, sleep, meal, exercisePrompt, randomPrompt, end }

/// Tutorial de la app para el participante. Sale una vez tras instalarla, al
/// empezar el estudio, y se vuelve a abrir desde el menú «Ver tutorial».
///
/// Se construye con la configuración del participante: solo enseña sus
/// formularios, cada uno con un ejemplo relleno (que no se puede tocar) y
/// cómo rellenar cada sección; y, si tiene avisos, a qué hora llegan, cuánto
/// duran y cómo se contestan.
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
      TutorialPage.welcome,
      if (ema.enabled) TutorialPage.prompts,
      if (config.enableNonWear) TutorialPage.nonWear,
      if (config.enableGenericActivity) TutorialPage.activity,
      if (config.enableSleeping) TutorialPage.sleep,
      if (config.enableEating) TutorialPage.meal,
      if (ema.enabled && fixed.contains(FixedPromptKind.exercise)) TutorialPage.exercisePrompt,
      if (ema.enabled && (ema.randomPerDay > 0 || fixed.contains(FixedPromptKind.last))) TutorialPage.randomPrompt,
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

  /// "30 minutos", "1 hora", "3 horas" o "1 h 30 min".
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
        backgroundColor: Colors.teal,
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
                        color: i == _index ? Colors.teal : Colors.grey.shade400,
                      ),
                    ),
                ],
              ),
            ),
          ),
          FilledButton(
            key: const ValueKey('tutorial_next'),
            onPressed: _next,
            style: FilledButton.styleFrom(backgroundColor: Colors.teal),
            child: Text(_last ? 'Empezar' : 'Siguiente'),
          ),
        ],
      ),
    );
  }

  Widget _page(TutorialPage page) {
    final children = switch (page) {
      TutorialPage.welcome => _welcome(),
      TutorialPage.prompts => _prompts(),
      TutorialPage.nonWear => _formPage(
          icon: Icons.watch_off,
          color: Colors.red,
          title: 'Me he quitado el dispositivo',
          when: 'cada vez que te quites alguno de los dispositivos: para ducharte, nadar, porque te molesta...',
          opens: 'Se abre con «Me he quitado el dispositivo» en la pantalla principal.',
          model: NonWearModel(participantId: _config.participantId, devices: _config.nonWearDevices, now: _now),
        ),
      TutorialPage.activity => _formPage(
          icon: Icons.directions_run,
          color: Colors.green,
          title: 'Registrar Actividad',
          when: 'cuando hagas ejercicio o una actividad física: caminar, correr, ir en bici, limpiar...',
          opens: 'Se abre con «Registrar Actividad» en la pantalla principal.',
          model: ActivityModel(now: _now),
        ),
      TutorialPage.sleep => _formPage(
          icon: Icons.bedtime,
          color: Colors.indigo,
          title: 'Registrar Sueño / Descanso',
          when: 'cada mañana al levantarte, y después de una siesta.',
          opens: _ema.enabled
              ? 'Se abre con «Registrar Sueño / Descanso» en la pantalla principal o tocando el aviso de sueño.'
              : 'Se abre con «Registrar Sueño / Descanso» en la pantalla principal.',
          model: SleepModel(now: _now),
        ),
      TutorialPage.meal => _formPage(
          icon: Icons.restaurant,
          color: Colors.orange,
          title: 'Registrar Comida',
          when: 'cada vez que comas, también si picas algo entre horas. Haz la foto antes de empezar.',
          opens: _ema.enabled && _ema.mealMinutes.isNotEmpty
              ? 'Se abre con «Registrar Comida» en la pantalla principal o tocando el aviso de comida.'
              : 'Se abre con «Registrar Comida» en la pantalla principal.',
          model: MealModel(now: _now),
        ),
      TutorialPage.exercisePrompt => _exercisePrompt(),
      TutorialPage.randomPrompt => _randomPrompt(),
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
              child: Icon(icon, color: color, size: 28),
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
        leading: Icon(icon, color: color),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: TextWithIcons(subtitle),
      );

  List<Widget> _welcome() => [
        const Icon(Icons.health_and_safety, size: 72, color: Colors.teal),
        const SizedBox(height: 12),
        const Text(
          'Te damos la bienvenida a HealthyTracker',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          'Tu código de participante es ${_config.participantId}.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: Colors.grey.shade700),
        ),
        const SizedBox(height: 20),
        _paragraph('Durante el estudio vas a apuntar en esta app:'),
        if (_config.enableNonWear)
          _item(Icons.watch_off, Colors.red, 'Me he quitado el dispositivo', 'Cuándo te quitas un dispositivo y por qué.'),
        if (_config.enableGenericActivity)
          _item(Icons.directions_run, Colors.green, 'Registrar Actividad', 'El ejercicio y la actividad física que hagas.'),
        if (_config.enableSleeping)
          _item(Icons.bedtime, Colors.indigo, 'Registrar Sueño / Descanso', 'Cómo has dormido cada noche y las siestas.'),
        if (_config.enableEating)
          _item(Icons.restaurant, Colors.orange, 'Registrar Comida', 'Lo que comes y bebes, con una foto del plato.'),
        if (_ema.enabled)
          _item(
            Icons.notifications_active,
            Colors.deepOrange,
            'Avisos del móvil',
            'Varias veces al día te preguntarán qué estás haciendo.',
          ),
        const SizedBox(height: 8),
        _paragraph('Todo se guarda en el móvil al momento, también sin internet.'),
        _paragraph(
          'En las páginas siguientes verás cada formulario relleno con un ejemplo y, debajo de cada parte, cómo '
          'rellenarla. Los ejemplos son solo para mirar: no se pueden tocar.',
        ),
        _paragraph('Desliza hacia la izquierda o toca «Siguiente» para avanzar.'),
      ];

  List<Widget> _prompts() {
    final ema = _ema;
    final fixed = ema.fixedPrompts.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final unlock = MorningWatcher.supported && ema.unlockDetection;
    final random = EmaService.notificationText(EmaKind.random);
    return [
      _header(Icons.notifications_active, Colors.deepOrange, 'Los avisos del móvil'),
      _paragraph(
        'Durante ${ema.days} días (empiezan el día después de instalar la app), el móvil te avisará '
        '${ema.totalPerDay} veces al día con una notificación como esta. Tócala para contestar:',
      ),
      NotificationModel(title: random.title, body: random.body),
      const SizedBox(height: 16),
      _paragraph('Cada día:', bold: true),
      for (final prompt in fixed)
        switch (prompt.value) {
          FixedPromptKind.sleep => _item(
              Icons.bedtime,
              Colors.indigo,
              unlock
                  ? 'Por la mañana · ¿Qué tal has dormido?'
                  : '${_clock(prompt.key)} · ¿Qué tal has dormido?',
              unlock
                  ? 'Salta la primera vez que desbloqueas el móvil desde las ${_clock(ema.morningWatchMinute)}; si no '
                      'lo miras antes, a las ${_clock(prompt.key)}. Abre el registro de sueño.'
                  : 'Abre el registro de sueño.',
            ),
          FixedPromptKind.meal => _item(
              Icons.restaurant,
              Colors.orange,
              '${_clock(prompt.key)} · Registro de comida',
              'Abre el registro de comida.',
            ),
          FixedPromptKind.exercise => _item(
              Icons.directions_run,
              Colors.green,
              '${_clock(prompt.key)} · ¿Has hecho ejercicio hoy?',
              'Contesta sí o no y, si entrenaste, qué hiciste.',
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
        'Tienes ${_duration(ema.expiryMinutes)} para contestar «¿Qué estabas haciendo?» y '
        '${_duration(ema.fixedExpiryMinutes)} para los de sueño, comida y ejercicio. Después caducan.',
      ),
      _paragraph('Si se te pasa alguno, no pasa nada: contesta el siguiente cuando llegue.', bold: true),
      _paragraph(
        'Si abres la app sin tocar la notificación, los avisos por contestar aparecen arriba en amarillo. '
        'Tócalos para contestar:',
      ),
      PendingPromptModel(kind: EmaKind.random, minutesLeft: ema.expiryMinutes > 5 ? ema.expiryMinutes - 5 : ema.expiryMinutes),
      if (ema.mealMinutes.isNotEmpty)
        PendingPromptModel(
          kind: EmaKind.meal,
          minutesLeft: ema.fixedExpiryMinutes > 30 ? ema.fixedExpiryMinutes - 30 : ema.fixedExpiryMinutes,
        ),
    ];
  }

  List<Widget> _formPage({
    required IconData icon,
    required Color color,
    required String title,
    required String when,
    required String opens,
    required Widget model,
  }) =>
      [
        _header(icon, color, title),
        _paragraph('Cuándo: $when'),
        _paragraph(opens),
        model,
      ];

  List<Widget> _exercisePrompt() {
    final minute = _ema.fixedPrompts.entries.firstWhere((e) => e.value == FixedPromptKind.exercise).key;
    return [
      _header(Icons.directions_run, Colors.green, 'El aviso de ejercicio'),
      _paragraph(
        'Llega cada día a las ${_clock(minute)}. Tienes ${_duration(_ema.fixedExpiryMinutes)} para contestar.',
      ),
      ExercisePromptModel(now: _now, showLogged: widget.config.enableGenericActivity),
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
      _header(Icons.notifications_active, Colors.teal, '«¿Qué estabas haciendo?»'),
      _paragraph(
        'Llega ${times.isEmpty ? 'a lo largo del día' : times}. Tienes ${_duration(ema.expiryMinutes)} para '
        'contestar.',
      ),
      RandomPromptModel(now: _now, recallMinutes: ema.recallMinutes),
    ];
  }

  List<Widget> _end() => [
        const Icon(Icons.check_circle, size: 72, color: Colors.green),
        const SizedBox(height: 12),
        const Text(
          '¡Ya está!',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 20),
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
