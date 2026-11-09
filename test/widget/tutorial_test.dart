// test/widget/tutorial_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
import 'package:healthy_tracker/core/widgets/effort_slider.dart';
import 'package:healthy_tracker/core/widgets/save_button.dart';
import 'package:healthy_tracker/features/ema/ema_banner.dart';
import 'package:healthy_tracker/features/ema/ema_config.dart';
import 'package:healthy_tracker/features/home/home_screen.dart';
import 'package:healthy_tracker/features/tutorial/form_models.dart';
import 'package:healthy_tracker/features/tutorial/tutorial_screen.dart';
import 'package:healthy_tracker/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppStudyConfig studyConfig({
  EmaConfig ema = const EmaConfig(),
  bool nonWear = true,
  bool activity = true,
  bool sleep = true,
  bool meal = true,
}) =>
    AppStudyConfig(
      participantId: 'R4H_001',
      enableNonWear: nonWear,
      enableGenericActivity: activity,
      enableSleeping: sleep,
      enableEating: meal,
      nonWearDevices: const ['Muñeca', 'Muslo'],
      assignedActivities: const [],
      prefilledMeals: const [],
      ema: ema,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// Abre el tutorial encima de una pantalla vacía.
  Future<void> open(WidgetTester tester, AppStudyConfig config) async {
    await tester.binding.setSurfaceSize(const Size(800, 3200));
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => TutorialScreen(config: config, now: DateTime(2026, 10, 21, 12)),
              )),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('tutorial_next')));
    await tester.pumpAndSettle();
  }

  void expectTexts(List<String> texts) {
    for (final text in texts) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  }

  test('las páginas salen de la configuración del participante: avisos, formularios y cierre', () {
    expect(TutorialScreen.pagesFor(studyConfig()), [
      TutorialPage.prompts,
      TutorialPage.randomPrompt,
      TutorialPage.exercisePrompt,
      TutorialPage.nonWear,
      TutorialPage.activity,
      TutorialPage.sleep,
      TutorialPage.meal,
      TutorialPage.end,
    ]);
    expect(
      TutorialScreen.pagesFor(studyConfig(ema: const EmaConfig.disabled(), nonWear: false, meal: false)),
      [TutorialPage.activity, TutorialPage.sleep, TutorialPage.end],
    );
    // Sin aviso de ejercicio (coincide con el de sueño) y sin avisos al azar:
    // queda el último del día, que es «¿Qué estabas haciendo?».
    const noExercise = EmaConfig(exerciseMinute: 8 * 60, totalPerDay: 4);
    expect(noExercise.randomPerDay, 0);
    expect(TutorialScreen.pagesFor(studyConfig(ema: noExercise, nonWear: false, activity: false)), [
      TutorialPage.prompts,
      TutorialPage.randomPrompt,
      TutorialPage.sleep,
      TutorialPage.meal,
      TutorialPage.end,
    ]);
  });

  testWidgets('explica los avisos, enseña cada formulario y acaba diciendo que no hace falta esperar', (tester) async {
    await open(tester, studyConfig());

    // Avisos: horas de los ajustes, 2 horas para contestar, que perder uno no pasa nada y «Por contestar»
    expectTexts([
      'Los avisos del móvil',
      '08:00 · ¿Qué tal has dormido?',
      '15:30 · Registro de comida',
      '21:30 · Registro de comida',
      '22:30 · Cierre del día',
      '2 avisos a horas al azar',
      'Por contestar: ¿Qué estabas haciendo?',
      'Aviso de las 11:55 · te quedan 55 min',
    ]);
    expect(find.textContaining('durante 7 días'), findsOneWidget);
    expect(find.textContaining('6 veces al día'), findsOneWidget);
    expect(find.textContaining('Tienes 1 hora para contestar «¿Qué estabas haciendo?» y 3 horas'), findsOneWidget);
    expect(find.text('Si se te pasa alguno, no pasa nada: contesta el siguiente cuando llegue.'), findsOneWidget);
    expect(find.byType(PendingPromptCard), findsOneWidget);
    expect(find.text('Anterior'), findsNothing);
    // Ya no hay página de bienvenida ni explicaciones bajo cada sección.
    expect(find.textContaining('bienvenida'), findsNothing);

    // «¿Qué estabas haciendo?»: los minutos previos de los ajustes
    await next(tester);
    expectTexts([
      'Contestar «¿Qué estabas haciendo?»',
      '¿Qué estabas haciendo a las 10:45?',
      'Justo cuando llegó el aviso.',
      'Tumbado',
      'Gimnasio (pesas)',
      'Otra actividad',
      '¿Cuándo empezaste y terminaste esa actividad?',
      'Todavía la sigo haciendo',
      '¿En qué contexto?',
      'Inicio  10:30',
      'Fin  10:45',
      'Trabajar',
    ]);
    expect(find.textContaining('te propone los 15 minutos anteriores'), findsOneWidget);
    expect(find.textContaining('«Todavía la sigo haciendo»'), findsOneWidget);
    // El ejemplo no se puede tocar: no abre el reloj.
    await tester.tap(find.text('Inicio  10:30'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsNothing);

    // Cierre del día, con el ejercicio ya registrado ese día y los dispositivos
    await next(tester);
    expectTexts([
      'Contestar el cierre del día',
      'Cierre del día',
      'Ya has registrado hoy',
      'Trotar, en general, ritmo propio',
      '07:30-08:15',
      '¿Has hecho ejercicio físico hoy?',
      'Sesión 1',
      'Añadir otra sesión',
      '¿Te has quitado hoy algún dispositivo?',
    ]);
    expect(find.textContaining('Llega cada día a las 22:30'), findsOneWidget);

    // Los cuatro formularios, tal como son ahora: preguntas cortas, opciones a un toque y «Guardar»
    await next(tester);
    expectTexts([
      'Cuándo: cada vez que te quites alguno de los dispositivos: para ducharte, nadar, porque te molesta...',
      '¿Qué te has quitado?',
      '¿Desde cuándo hasta cuándo?',
      '¿Qué hiciste mientras tanto?',
      '¿Cuánto esfuerzo te supuso?',
      '¿Por qué te lo quitaste?',
      'Muñeca',
      'Muslo',
      'Inicio  18:00',
      'Fin  19:15',
      'Natación en piscina',
      'La actividad lo exigía (ducha, piscina...)',
      EffortSlider.label(6),
    ]);
    expect(find.text('Me he quitado el dispositivo'), findsNWidgets(2)); // título de la página y del modelo
    expect(find.byType(SaveButton), findsOneWidget);
    expect(find.textContaining('GUARDAR'), findsNothing);

    await next(tester);
    expectTexts([
      '¿Qué actividad has hecho?',
      'Trotar, en general, ritmo propio',
      'Inicio  07:30',
      'Fin  08:15',
      EffortSlider.label(5),
      'Por el parque, con cuestas.',
    ]);
    expect(find.text('Registrar actividad'), findsNWidgets(2));

    await next(tester);
    expectTexts([
      '¿Noche o siesta?',
      '¿A qué hora te acostaste y te despertaste?',
      '¿Qué tal has dormido?',
      '¿Llevas puestos todos los dispositivos?',
      'Sueño nocturno',
      'Me acosté  23:30',
      'Me desperté  07:15',
      '4 · Buena',
    ]);
    expect(find.text('Registrar sueño'), findsNWidgets(2));

    await next(tester);
    expectTexts([
      'Foto del plato',
      '¿Qué comida y cuándo?',
      '¿Qué has comido? (opcional)',
      'Algo más (opcional)',
      'Foto hecha a las 14:05: se usa como hora de inicio.',
      'Empecé  14:05',
      'Terminé  14:35',
      'Arroz blanco, hervido',
      '150 g ⚖️',
      '1 ración, tamaño mediano',
      '1 cucharada',
    ]);
    expect(find.text('Registrar comida'), findsNWidgets(2));
    final lunch = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Almuerzo'));
    expect(lunch.selected, isTrue);

    // Cierre: se puede registrar sin esperar al aviso, los botones de la pantalla principal y «Empezar»
    await next(tester);
    expectTexts(['No hace falta esperar al aviso', 'Comida', 'Sueño', 'Actividad', 'Sin dispositivo', 'Empezar']);
    expect(find.textContaining('en cualquier momento desde los botones de la pantalla principal'), findsOneWidget);
    expect(find.textContaining('arriba a la derecha de la pantalla principal y elige «Ver tutorial»'), findsOneWidget);
    expect(find.byKey(const ValueKey('tutorial_skip')), findsNothing);
    await next(tester);
    expect(find.text('abrir'), findsOneWidget);
    expect(await TutorialScreen.wasSeen(), isTrue);
  });

  testWidgets('solo enseña lo que tiene el participante y usa sus horas y plazos de aviso', (tester) async {
    const ema = EmaConfig(firstMinute: 9 * 60, mealMinutes: [14 * 60], totalPerDay: 7, expiryMinutes: 20, recallMinutes: 60);
    await open(tester, studyConfig(ema: ema, nonWear: false, activity: false, meal: false));

    expectTexts(['09:00 · ¿Qué tal has dormido?', '14:00 · Registro de comida', '4 avisos a horas al azar']);
    expect(find.textContaining('Tienes 20 minutos'), findsOneWidget);
    expect(find.text('Aviso de las 11:55 · te quedan 15 min'), findsOneWidget);

    await next(tester);
    expectTexts(['Inicio  09:45', 'Fin  10:45']);
    expect(find.textContaining('Llega 4 veces al día a horas al azar y pregunta'), findsOneWidget);
    await next(tester);
    expect(find.text('Cierre del día'), findsOneWidget);
    // Sin «Registrar actividad», el aviso no tiene nada registrado que enseñar.
    expect(find.text('Ya has registrado hoy'), findsNothing);
    await next(tester);
    expect(find.text('Registrar sueño'), findsNWidgets(2));
    expect(find.text('Me he quitado el dispositivo'), findsNothing);
    expect(find.text('Registrar comida'), findsNothing);
    await next(tester);
    expect(find.text('No hace falta esperar al aviso'), findsOneWidget);
    expect(find.text('Sueño'), findsOneWidget);
    expect(find.text('Comida'), findsNothing);
  });

  testWidgets('sin avisos no hay páginas de avisos y el cierre no habla de ellos', (tester) async {
    await open(tester, studyConfig(ema: const EmaConfig.disabled(), sleep: false, meal: false, nonWear: false));
    expect(find.text('Los avisos del móvil'), findsNothing);
    expect(find.text('Registrar actividad'), findsNWidgets(2));
    await next(tester);
    expect(find.text('¡Ya está!'), findsOneWidget);
    expect(find.textContaining('Además de contestar los avisos'), findsNothing);
    expect(find.text('Empezar'), findsOneWidget);
  });

  testWidgets('sale al empezar el estudio, se puede saltar y luego se abre desde el menú', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    final config = studyConfig(ema: const EmaConfig.disabled());
    expect(await TutorialScreen.wasSeen(), isFalse);

    // Al arrancar con una configuración y sin haberlo visto (lo decide main).
    await tester.pumpWidget(HealthyTrackerApp(initialConfig: config, showTutorial: true));
    await tester.pumpAndSettle();
    expect(find.text('Cómo usar la app'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tutorial_skip')));
    await tester.pumpAndSettle();
    expect(find.text('HealthyTracker'), findsOneWidget);
    expect(find.text('¿Qué quieres registrar?'), findsOneWidget);
    expect(await TutorialScreen.wasSeen(), isTrue);

    // Después ya no sale solo, pero está en el menú.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(home: HomeScreen(config: config)));
    await tester.pumpAndSettle();
    expect(find.text('Cómo usar la app'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home_menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver tutorial'));
    await tester.pumpAndSettle();
    expect(find.text('Cómo usar la app'), findsOneWidget);
    expect(find.byType(NonWearModel), findsOneWidget);
  });
}
