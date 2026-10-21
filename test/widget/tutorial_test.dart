// test/widget/tutorial_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/constants/app_config.dart';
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

  test('las páginas salen de la configuración del participante', () {
    expect(TutorialScreen.pagesFor(studyConfig()), [
      TutorialPage.welcome,
      TutorialPage.prompts,
      TutorialPage.nonWear,
      TutorialPage.activity,
      TutorialPage.sleep,
      TutorialPage.meal,
      TutorialPage.exercisePrompt,
      TutorialPage.randomPrompt,
      TutorialPage.end,
    ]);
    expect(
      TutorialScreen.pagesFor(studyConfig(ema: const EmaConfig.disabled(), nonWear: false, meal: false)),
      [TutorialPage.welcome, TutorialPage.activity, TutorialPage.sleep, TutorialPage.end],
    );
    // Sin aviso de ejercicio (coincide con el de sueño) y sin avisos al azar:
    // queda el último del día, que es «¿Qué estabas haciendo?».
    const noExercise = EmaConfig(exerciseMinute: 8 * 60, totalPerDay: 4);
    expect(noExercise.randomPerDay, 0);
    expect(TutorialScreen.pagesFor(studyConfig(ema: noExercise, nonWear: false, activity: false)), [
      TutorialPage.welcome,
      TutorialPage.prompts,
      TutorialPage.sleep,
      TutorialPage.meal,
      TutorialPage.randomPrompt,
      TutorialPage.end,
    ]);
  });

  testWidgets('enseña cada formulario relleno, los avisos y cómo volver a verlo', (tester) async {
    await open(tester, studyConfig());

    // Bienvenida
    expectTexts(['Te damos la bienvenida a HealthyTracker', 'Tu código de participante es R4H_001.']);
    expectTexts(['Me he quitado el dispositivo', 'Registrar Actividad', 'Registrar Sueño / Descanso', 'Registrar Comida']);
    expect(find.text('Anterior'), findsNothing);

    // Avisos: horas de los ajustes, plazos, que perder uno no pasa nada y la tarjeta «Por contestar»
    await next(tester);
    expectTexts([
      'Los avisos del móvil',
      '08:00 · ¿Qué tal has dormido?',
      '13:00 · Registro de comida',
      '21:00 · Registro de comida',
      '20:00 · ¿Has hecho ejercicio hoy?',
      '23:00 · ¿Qué estabas haciendo?',
      '1 aviso a una hora al azar',
      'Por contestar: aviso rápido',
      'Por contestar: registro de comida',
      '¿Qué estabas haciendo?',
    ]);
    expect(find.textContaining('Durante 7 días'), findsOneWidget);
    expect(find.textContaining('6 veces al día'), findsOneWidget);
    expect(find.textContaining('Tienes 30 minutos para contestar «¿Qué estabas haciendo?» y 3 horas'), findsOneWidget);
    expect(find.text('Si se te pasa alguno, no pasa nada: contesta el siguiente cuando llegue.'), findsOneWidget);

    // «Me he quitado el dispositivo»: mismas secciones, ejemplo y cómo rellenarlas
    await next(tester);
    expectTexts([
      'Tiempo Sin Dispositivo (R4H_001)',
      '1. Dispositivo(s) retirado(s):',
      '2. Periodo de retirada (Inicio y Fin):',
      '3. Tipo de actividad realizada sin el sensor:',
      '4. Intensidad percibida de la actividad (0 a 10):',
      '5. Motivo principal de retirada:',
      '6. Observaciones adicionales (Opcional):',
      'Muñeca',
      'Muslo',
      'Inicio  18:00',
      'Fin  19:15',
      'Natación en piscina',
      '6 - Esfuerzo algo intenso',
      'GUARDAR REGISTRO LOCALMENTE',
    ]);
    expect(find.byType(HowTo), findsNWidgets(7));
    // El ejemplo no se puede tocar: no abre el reloj.
    await tester.tap(find.text('Inicio  18:00'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsNothing);

    await next(tester);
    expectTexts([
      'Registrar Actividad Física',
      '1. Selecciona la actividad realizada:',
      '2. Duración de la actividad (Inicio y Fin):',
      '3. Intensidad percibida de la actividad (0 a 10):',
      '4. Notas / Observaciones opcionales:',
      'Trotar, en general, ritmo propio',
      'Inicio  07:30',
      'Fin  08:15',
      '5 - Esfuerzo algo intenso',
      'GUARDAR ACTIVIDAD LOCALMENTE',
    ]);

    await next(tester);
    expectTexts([
      'Registrar sueño',
      '1. Tipo de periodo de descanso:',
      '2. ¿A qué hora te acostaste y te despertaste?',
      '3. Calidad subjetiva del descanso:',
      '4. ¿Cuántas veces te despertaste durante la noche?',
      '5. Observaciones (opcional):',
      'Sueño nocturno',
      'Me acosté  23:30',
      'Me desperté  07:15',
      '7 h 45 min',
      '4 - Buena',
      'GUARDAR',
    ]);

    await next(tester);
    expectTexts([
      'Registro de comida',
      '1. Foto del plato',
      '2. ¿Qué comida y cuándo?',
      '3. ¿Qué has comido y cuánto?',
      '4. Algo más (opcional)',
      'Foto hecha a las 14:05: se usa como hora de inicio.',
      'Empecé  14:05',
      'Terminé  14:35',
      'Arroz blanco, hervido',
      '150 g ⚖️',
      '1 ración, tamaño mediano',
      '1 cucharada',
      'GUARDAR COMIDA',
    ]);
    final lunch = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Almuerzo'));
    expect(lunch.selected, isTrue);

    // Aviso de ejercicio de la noche
    await next(tester);
    expectTexts([
      'El aviso de ejercicio',
      'Ejercicio de hoy',
      'Ya has registrado hoy',
      'Trotar, en general, ritmo propio',
      '07:30-08:15',
      '¿Has hecho ejercicio físico hoy?',
      'Sesión 1',
      'Añadir otra sesión',
    ]);
    expect(find.textContaining('Llega cada día a las 20:00'), findsOneWidget);

    // «¿Qué estabas haciendo?»: los minutos previos de los ajustes
    await next(tester);
    expectTexts([
      '«¿Qué estabas haciendo?»',
      '¿Qué estabas haciendo justo antes de este aviso?',
      '¿Desde cuándo y hasta cuándo?',
      '¿En qué contexto?',
      'Inicio  10:15',
      'Fin  10:45',
      'Trabajar',
    ]);
    expect(find.textContaining('Se proponen los 30 minutos anteriores'), findsOneWidget);

    // Cierre: «Empezar» y cómo volver a abrirlo
    await next(tester);
    expectTexts(['¡Ya está!', 'Empezar']);
    expect(find.textContaining('arriba a la derecha de la pantalla principal y elige «Ver tutorial»'), findsOneWidget);
    expect(find.byKey(const ValueKey('tutorial_skip')), findsNothing);
    await next(tester);
    expect(find.text('abrir'), findsOneWidget);
    expect(await TutorialScreen.wasSeen(), isTrue);
  });

  testWidgets('solo enseña lo que tiene el participante y usa sus horas de aviso', (tester) async {
    const ema = EmaConfig(firstMinute: 9 * 60, mealMinutes: [14 * 60], totalPerDay: 7, expiryMinutes: 20, recallMinutes: 60);
    await open(tester, studyConfig(ema: ema, nonWear: false, activity: false, meal: false));

    expect(find.text('Me he quitado el dispositivo'), findsNothing);
    expect(find.text('Registrar Comida'), findsNothing);
    expect(find.text('Registrar Sueño / Descanso'), findsOneWidget);

    await next(tester);
    expectTexts(['09:00 · ¿Qué tal has dormido?', '14:00 · Registro de comida', '3 avisos a horas al azar']);
    expect(find.textContaining('Tienes 20 minutos'), findsOneWidget);

    await next(tester);
    expect(find.text('Registrar sueño'), findsOneWidget);
    await next(tester);
    expect(find.text('El aviso de ejercicio'), findsOneWidget);
    // Sin «Registrar Actividad», el aviso no tiene nada registrado que enseñar.
    expect(find.text('Ya has registrado hoy'), findsNothing);
    expect(find.textContaining('aparece la primera sesión'), findsOneWidget);
    await next(tester);
    expectTexts(['Inicio  09:45', 'Fin  10:45']);
    expect(find.textContaining('3 veces al día a horas al azar y la última a las 23:00'), findsOneWidget);
    await next(tester);
    expect(find.text('¡Ya está!'), findsOneWidget);
  });

  testWidgets('sin avisos no hay páginas de avisos', (tester) async {
    await open(tester, studyConfig(ema: const EmaConfig.disabled(), sleep: false, meal: false, nonWear: false));
    expect(find.text('Avisos del móvil'), findsNothing);
    await next(tester);
    expect(find.text('Registrar Actividad Física'), findsOneWidget);
    await next(tester);
    expect(find.text('¡Ya está!'), findsOneWidget);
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
    expect(find.text('HealthyTracker (R4H_001)'), findsOneWidget);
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
    expect(find.text('Te damos la bienvenida a HealthyTracker'), findsOneWidget);
  });
}
