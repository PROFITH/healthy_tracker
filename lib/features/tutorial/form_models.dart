// lib/features/tutorial/form_models.dart

import 'package:flutter/material.dart';

import '../../core/database/compendium_repository.dart';
import '../ema/ema_prompt.dart';
import '../ema/time_range_field.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/eating/food_units.dart';

// Modelos de los formularios para el tutorial: las mismas secciones, con la
// misma numeración y valores de ejemplo, que no se pueden tocar. Debajo de
// cada sección se explica cómo rellenarla.

void _ignore(Object? _) {}

/// Pantalla de ejemplo: la barra de color del formulario y sus secciones.
class FormModel extends StatelessWidget {
  final String title;
  final Color color;
  final List<Widget> sections;

  const FormModel({super.key, required this.title, required this.color, required this.sections});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 2,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: color,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Row(
              children: [
                const Icon(Icons.arrow_back, color: Colors.white, size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < sections.length; i++) ...[
                  if (i > 0) const Divider(height: 32),
                  sections[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Una sección del modelo: su título, el ejemplo (sin poder tocarlo) y
/// cómo rellenarla.
class ModelSection extends StatelessWidget {
  final String? title;
  final double titleSize;
  final Widget example;
  final String howTo;
  final Color color;

  const ModelSection({
    super.key,
    this.title,
    this.titleSize = 16,
    required this.example,
    required this.howTo,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(title!, style: TextStyle(fontSize: titleSize, fontWeight: FontWeight.bold)),
          ),
        IgnorePointer(child: ExcludeFocus(child: example)),
        const SizedBox(height: 8),
        HowTo(howTo, color: color),
      ],
    );
  }
}

/// Cómo rellenar una sección.
class HowTo extends StatelessWidget {
  final String text;
  final Color color;

  const HowTo(this.text, {super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 14))),
        ],
      ),
    );
  }
}

/// Campo de texto ya escrito (sin controlador, solo para mirar).
Widget _filledField(String text, {String? label, Widget? prefixIcon}) => InputDecorator(
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), prefixIcon: prefixIcon),
      child: Text(text),
    );

/// Los mismos rótulos de intensidad que los formularios (0 a 10).
String _intensityLabel(int value) {
  if (value == 0) return '0 - Reposo absoluto / Nada de esfuerzo';
  if (value <= 2) return '$value - Esfuerzo muy suave / Ligero';
  if (value <= 4) return '$value - Esfuerzo moderado';
  if (value <= 6) return '$value - Esfuerzo algo intenso';
  if (value <= 8) return '$value - Esfuerzo vigoroso / Muy intenso';
  return '$value - Esfuerzo máximo / Extenuante';
}

Widget _intensityCard(Color color, MaterialColor shade, int value) => Card(
      color: shade.shade50,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12.0, horizontal: 16.0),
        child: Column(
          children: [
            Text(
              _intensityLabel(value),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color),
              textAlign: TextAlign.center,
            ),
            Slider(
              value: value.toDouble(),
              min: 0,
              max: 10,
              divisions: 10,
              activeColor: color,
              inactiveColor: shade.shade200,
              onChanged: _ignore,
            ),
            const Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('0 (Reposo)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                Text('5 (Moderada)', style: TextStyle(fontSize: 12, color: Colors.grey)),
                Text('10 (Máxima)', style: TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ),
          ],
        ),
      ),
    );

Widget _saveButton(String label, Color color) => ElevatedButton.icon(
      onPressed: () {},
      icon: const Icon(Icons.save),
      label: Text(label, style: const TextStyle(fontSize: 16)),
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 50),
      ),
    );

/// Hora de hoy (o de [dayOffset] días antes o después) para los ejemplos.
DateTime _at(DateTime now, int hour, int minute, {int dayOffset = 0}) =>
    DateTime(now.year, now.month, now.day + dayOffset, hour, minute);

// -----------------------------------------------------------------------------
// Formularios de la pantalla principal
// -----------------------------------------------------------------------------

/// «Me he quitado el dispositivo».
class NonWearModel extends StatelessWidget {
  final String participantId;
  final List<String> devices;
  final DateTime now;

  const NonWearModel({super.key, required this.participantId, required this.devices, required this.now});

  @override
  Widget build(BuildContext context) {
    const color = Colors.red;
    final shown = devices.isEmpty ? const ['Muñeca'] : devices;
    return FormModel(
      title: 'Tiempo Sin Dispositivo ($participantId)',
      color: color,
      sections: [
        ModelSection(
          title: '1. Dispositivo(s) retirado(s):',
          color: color,
          example: Column(
            children: [
              for (var i = 0; i < shown.length; i++)
                CheckboxListTile(title: Text(shown[i]), value: i == 0, activeColor: color, onChanged: _ignore),
            ],
          ),
          howTo: 'Marca el dispositivo o los dispositivos que te has quitado.',
        ),
        ModelSection(
          title: '2. Periodo de retirada (Inicio y Fin):',
          color: color,
          example: TimeRangeField(
            start: _at(now, 18, 0),
            end: _at(now, 19, 15),
            color: color,
            allowDayChange: true,
            onChanged: (_, _) {},
          ),
          howTo: 'Toca «Inicio» y «Fin» y elige la hora en el reloj. El día es hoy; si lo apuntas otro día, '
              'cámbialo con «Cambiar día».',
        ),
        ModelSection(
          title: '3. Tipo de actividad realizada sin el sensor:',
          color: color,
          example: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: 'Deporte',
                decoration: const InputDecoration(border: OutlineInputBorder()),
                items: [
                  for (final type in const ['Sentado / Tumbado', 'Caminar', 'Correr', 'Deporte', 'Otros'])
                    DropdownMenuItem(value: type, child: Text(type)),
                ],
                onChanged: _ignore,
              ),
              const SizedBox(height: 12),
              _filledField(
                'Natación en piscina',
                label: 'Detalles de la actividad (Opcional)',
                prefixIcon: const Icon(Icons.edit_note, color: color),
              ),
            ],
          ),
          howTo: 'Elige lo que hiciste mientras no lo llevabas. Si quieres, añade detalles.',
        ),
        ModelSection(
          title: '4. Intensidad percibida de la actividad (0 a 10):',
          color: color,
          example: _intensityCard(color, Colors.red, 6),
          howTo: 'Mueve el punto según el esfuerzo que te supuso: 0 es reposo y 10, el máximo que puedes hacer.',
        ),
        ModelSection(
          title: '5. Motivo principal de retirada:',
          color: color,
          example: RadioGroup<String>(
            groupValue: 'Obligado por la actividad',
            onChanged: _ignore,
            child: Column(
              children: [
                for (final reason in const [
                  'Obligado por la actividad',
                  'Molestia',
                  'Olvido al volver a colocarlo',
                  'Otro motivo',
                ])
                  RadioListTile<String>(title: Text(reason), value: reason, activeColor: color),
              ],
            ),
          ),
          howTo: 'Elige por qué te lo quitaste.',
        ),
        ModelSection(
          title: '6. Observaciones adicionales (Opcional):',
          color: color,
          example: _filledField('Me lo volví a poner al salir de la ducha.'),
          howTo: 'Opcional: cualquier cosa que quieras contar.',
        ),
        ModelSection(
          color: color,
          example: _saveButton('GUARDAR REGISTRO LOCALMENTE', color),
          howTo: 'Al guardar, el registro queda apuntado en el móvil.',
        ),
      ],
    );
  }
}

/// «Registrar Actividad».
class ActivityModel extends StatelessWidget {
  final DateTime now;

  const ActivityModel({super.key, required this.now});

  static const activity = CompendiumActivity(
    code: '12020',
    heading: 'Correr',
    description: 'Trotar, en general, ritmo propio',
    mets: 7.5,
  );

  @override
  Widget build(BuildContext context) {
    const color = Colors.green;
    return FormModel(
      title: 'Registrar Actividad Física',
      color: color,
      sections: [
        ModelSection(
          title: '1. Selecciona la actividad realizada:',
          color: color,
          example: Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: Colors.green.shade200),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListTile(
              leading: const Icon(Icons.search, color: color),
              title: Text(activity.description),
              subtitle: Text(activity.heading),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            ),
          ),
          howTo: 'Toca y busca la actividad por su nombre (correr, bici, limpiar...). Elige la que más se parezca '
              'a lo que hiciste.',
        ),
        ModelSection(
          title: '2. Duración de la actividad (Inicio y Fin):',
          color: color,
          example: TimeRangeField(
            start: _at(now, 7, 30),
            end: _at(now, 8, 15),
            color: color,
            allowDayChange: true,
            onChanged: (_, _) {},
          ),
          howTo: 'Pon la hora a la que empezaste y a la que acabaste.',
        ),
        ModelSection(
          title: '3. Intensidad percibida de la actividad (0 a 10):',
          color: color,
          example: _intensityCard(color, Colors.green, 5),
          howTo: '¿Cuánto esfuerzo te supuso? 0 es reposo y 10, el máximo que puedes hacer.',
        ),
        ModelSection(
          title: '4. Notas / Observaciones opcionales:',
          color: color,
          example: _filledField('Por el parque, con cuestas.'),
          howTo: 'Opcional.',
        ),
        ModelSection(
          color: color,
          example: _saveButton('GUARDAR ACTIVIDAD LOCALMENTE', color),
          howTo: 'Apunta cada actividad por separado.',
        ),
      ],
    );
  }
}

/// «Registrar Sueño / Descanso».
class SleepModel extends StatelessWidget {
  final DateTime now;

  const SleepModel({super.key, required this.now});

  @override
  Widget build(BuildContext context) {
    const color = Colors.indigo;
    final start = _at(now, 23, 30, dayOffset: -1);
    final end = _at(now, 7, 15);
    return FormModel(
      title: 'Registrar sueño',
      color: color,
      sections: [
        ModelSection(
          title: '1. Tipo de periodo de descanso:',
          color: color,
          example: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'night', label: Text('Sueño nocturno'), icon: Icon(Icons.nightlight_round)),
              ButtonSegment(value: 'nap', label: Text('Siesta'), icon: Icon(Icons.wb_sunny_outlined)),
            ],
            selected: const {'night'},
            onSelectionChanged: _ignore,
          ),
          howTo: '«Sueño nocturno» para la noche y «Siesta» para un descanso durante el día.',
        ),
        ModelSection(
          title: '2. ¿A qué hora te acostaste y te despertaste?',
          color: color,
          example: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TimeRangeField(
                start: start,
                end: end,
                color: color,
                startLabel: 'Me acosté',
                endLabel: 'Me desperté',
                startIcon: Icons.bedtime,
                endIcon: Icons.wb_sunny,
                allowDayChange: true,
                onChanged: (_, _) {},
              ),
              const SizedBox(height: 4),
              Text(
                'Propuesto con el móvil: lo bloqueaste a las ${TimeRangeField.clock(start)} y lo desbloqueaste a las '
                '${TimeRangeField.clock(end)}. Corrígelo si te dormiste o despertaste a otra hora.',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ],
          ),
          howTo: 'La app te propone las horas: si el móvil lo permite, a partir de cuándo lo bloqueaste por la noche '
              'y lo desbloqueaste por la mañana; si no, las de tu último registro. Corrígelas si no coinciden con '
              'cuándo te dormiste y te despertaste.',
        ),
        ModelSection(
          title: '3. Calidad subjetiva del descanso:',
          color: color,
          example: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      iconSize: 36,
                      onPressed: () {},
                      icon: Icon(i <= 4 ? Icons.star : Icons.star_border, color: Colors.amber),
                    ),
                ],
              ),
              const Text('4 - Buena', style: TextStyle(fontWeight: FontWeight.bold, color: color)),
            ],
          ),
          howTo: 'Toca las estrellas: 1 es muy mala y 5, excelente.',
        ),
        ModelSection(
          title: '4. ¿Cuántas veces te despertaste durante la noche?',
          color: color,
          example: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(icon: const Icon(Icons.remove_circle_outline, size: 32), onPressed: () {}),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20.0),
                child: Text('1', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              ),
              IconButton(icon: const Icon(Icons.add_circle_outline, size: 32), onPressed: () {}),
            ],
          ),
          howTo: 'Usa − y + para decir cuántas veces te despertaste.',
        ),
        ModelSection(
          title: '5. Observaciones (opcional):',
          color: color,
          example: _filledField('Tardé en dormirme.'),
          howTo: 'Opcional.',
        ),
        ModelSection(
          color: color,
          example: _saveButton('GUARDAR', color),
          howTo: 'Rellénalo cada mañana al levantarte, y también después de una siesta.',
        ),
      ],
    );
  }
}

/// «Registrar Comida».
class MealModel extends StatelessWidget {
  final DateTime now;

  const MealModel({super.key, required this.now});

  static const foods = [
    FoodItem(id: null, name: 'Arroz blanco, hervido', source: 'bedca', amount: 150, unit: 'g', weighed: true),
    FoodItem(id: null, name: 'Pollo, pechuga, a la plancha', source: 'bedca', amount: 1, unit: 'racion', size: 'mediano'),
    FoodItem(id: null, name: 'Aceite de oliva virgen extra', source: 'bedca', amount: 1, unit: 'cucharada'),
  ];

  @override
  Widget build(BuildContext context) {
    const color = Colors.orange;
    final start = _at(now, 14, 5);
    return FormModel(
      title: 'Registro de comida',
      color: color,
      sections: [
        ModelSection(
          title: '1. Foto del plato',
          color: color,
          example: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.lunch_dining, color: color, size: 40),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        ElevatedButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Repetir foto'),
                          style: ElevatedButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.photo_library, color: color),
                          label: const Text('Galería'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Foto hecha a las ${TimeRangeField.clock(start)}: se usa como hora de inicio.',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ],
          ),
          howTo: 'Antes de empezar a comer, haz la foto del plato con «Hacer foto». Si ya la hiciste con la cámara '
              'del móvil, elígela en «Galería»: la hora de la foto se usa como inicio. La foto es obligatoria.',
        ),
        ModelSection(
          title: '2. ¿Qué comida y cuándo?',
          color: color,
          example: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  for (final type in EatingFormScreen.mealTypes)
                    ChoiceChip(label: Text(type), selected: type == 'Almuerzo', onSelected: _ignore),
                ],
              ),
              const SizedBox(height: 12),
              TimeRangeField(
                start: start,
                end: _at(now, 14, 35),
                color: color,
                startLabel: 'Empecé',
                endLabel: 'Terminé',
                startIcon: Icons.restaurant,
                endIcon: Icons.check,
                allowDayChange: true,
                onChanged: (_, _) {},
              ),
            ],
          ),
          howTo: 'El tipo de comida se propone según la hora: cámbialo si no es el correcto. Después, la hora a la que '
              'empezaste y terminaste.',
        ),
        ModelSection(
          title: '3. ¿Qué has comido y cuánto?',
          color: color,
          example: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final food in foods)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: Icon(food.weighed ? Icons.scale : Icons.restaurant, color: color),
                    title: Text(food.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(food.amountText),
                    trailing: const Icon(Icons.edit, size: 20),
                  ),
                ),
              const SizedBox(height: 8),
              const InputDecorator(
                isEmpty: true,
                decoration: InputDecoration(
                  hintText: 'Busca un alimento (arroz, plátano, aceite...)',
                  hintMaxLines: 1,
                  prefixIcon: Icon(Icons.search, color: color),
                  border: OutlineInputBorder(),
                ),
                child: SizedBox.shrink(),
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.qr_code_scanner, color: color),
                    label: const Text('Escanear código de barras', style: TextStyle(color: color)),
                  ),
                  TextButton.icon(
                    onPressed: () {},
                    icon: const Icon(Icons.public, color: color),
                    label: const Text('Buscar productos de marca', style: TextStyle(color: color)),
                  ),
                ],
              ),
            ],
          ),
          howTo: 'Busca cada alimento y di cuánto comiste: en gramos o mililitros si lo pesaste en báscula (⚖️), o en '
              'medidas caseras (una ración mediana, una cucharada, un vaso...). Si no aparece en la lista, añádelo tal '
              'cual. Los productos envasados se pueden escanear. Toca un alimento añadido para cambiar la cantidad; '
              'en «Recientes» tienes a un toque lo que ya registraste antes.',
        ),
        ModelSection(
          title: '4. Algo más (opcional)',
          color: color,
          example: _filledField('Con ensalada de lechuga y tomate, sin pan.'),
          howTo: 'Opcional: cómo estaba cocinado, si dejaste algo en el plato...',
        ),
        ModelSection(
          color: color,
          example: _saveButton('GUARDAR COMIDA', color),
          howTo: 'Para guardar hacen falta la foto y al menos un alimento.',
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Avisos
// -----------------------------------------------------------------------------

/// Notificación de ejemplo, como la que aparece en el móvil.
class NotificationModel extends StatelessWidget {
  final String title;
  final String body;

  const NotificationModel({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.grey.shade100,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const CircleAvatar(
              radius: 16,
              backgroundColor: Colors.teal,
              child: Icon(Icons.health_and_safety, color: Colors.white, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('HealthyTracker · ahora', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                  const SizedBox(height: 2),
                  Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text(body),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tarjeta amarilla «Por contestar» de la pantalla principal.
class PendingPromptModel extends StatelessWidget {
  final EmaKind kind;
  final int minutesLeft;

  const PendingPromptModel({super.key, required this.kind, required this.minutesLeft});

  @override
  Widget build(BuildContext context) {
    final icon = switch (kind) {
      EmaKind.sleep => Icons.bedtime,
      EmaKind.meal => Icons.restaurant,
      EmaKind.exercise => Icons.directions_run,
      EmaKind.random || EmaKind.test => Icons.notifications_active,
    };
    return IgnorePointer(
      child: Card(
        color: Colors.amber.shade100,
        margin: const EdgeInsets.only(bottom: 12),
        child: ListTile(
          leading: Icon(icon, color: Colors.deepOrange),
          title: Text('Por contestar: ${kind.label.toLowerCase()}'),
          subtitle: Text('Quedan $minutesLeft min'),
          trailing: const Icon(Icons.arrow_forward_ios, size: 18),
        ),
      ),
    );
  }
}

/// Aviso de ejercicio de la noche. Con [showLogged], el ejercicio que ya se
/// registró ese día sale arriba (el de [ActivityModel]).
class ExercisePromptModel extends StatelessWidget {
  final DateTime now;
  final bool showLogged;

  const ExercisePromptModel({super.key, required this.now, this.showLogged = false});

  static const activity = CompendiumActivity(
    code: '02054',
    heading: 'Ejercicios de acondicionamiento',
    description: 'Pesas, varios ejercicios, 8-15 repeticiones con cargas variadas',
    mets: 3.5,
  );

  @override
  Widget build(BuildContext context) {
    const color = Colors.green;
    return FormModel(
      title: 'Ejercicio de hoy',
      color: color,
      sections: [
        if (showLogged)
          ModelSection(
            color: color,
            example: Card(
              margin: EdgeInsets.zero,
              color: Colors.green.shade50,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Ya has registrado hoy', style: TextStyle(fontWeight: FontWeight.bold)),
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.check_circle, color: color),
                      title: Text(ActivityModel.activity.description),
                      subtitle: Text(
                        '${TimeRangeField.clock(_at(now, 7, 30))}-${TimeRangeField.clock(_at(now, 8, 15))}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            howTo: 'Lo que ya apuntaste hoy en «Registrar Actividad» sale aquí arriba. No hace falta repetirlo.',
          ),
        ModelSection(
          title: '¿Has hecho ejercicio físico hoy?',
          titleSize: 20,
          color: color,
          example: Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Sí', style: TextStyle(fontSize: 17))),
                  selected: true,
                  onSelected: _ignore,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('No', style: TextStyle(fontSize: 17))),
                  selected: false,
                  onSelected: _ignore,
                ),
              ),
            ],
          ),
          howTo: showLogged
              ? 'Si hoy no has hecho ejercicio, marca «No» y guarda. Si marcas «Sí», añade solo las sesiones que no '
                  'estén ya arriba; si ya está todo, guarda sin añadir nada.'
              : 'Si hoy no has hecho ejercicio, marca «No» y guarda. Si marcas «Sí», aparece la primera sesión.',
        ),
        ModelSection(
          color: color,
          example: Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Sesión 1', style: TextStyle(fontWeight: FontWeight.bold)),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.search, color: color),
                    title: Text(activity.description),
                    subtitle: Text(activity.heading),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                  ),
                  const SizedBox(height: 8),
                  TimeRangeField(
                    start: _at(now, 18, 30),
                    end: _at(now, 19, 30),
                    color: color,
                    onChanged: (_, _) {},
                  ),
                  const SizedBox(height: 12),
                  const Text('Intensidad percibida: 6 · Algo intenso'),
                  const Slider(value: 6, min: 0, max: 10, divisions: 10, activeColor: color, onChanged: _ignore),
                  const InputDecorator(
                    isEmpty: true,
                    decoration: InputDecoration(
                      labelText: 'Notas u observaciones (opcional)',
                      border: OutlineInputBorder(),
                    ),
                    child: SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
          howTo: 'En cada sesión: busca el ejercicio, pon la hora de inicio y fin y el esfuerzo (0 es reposo y 10, '
              'el máximo).',
        ),
        ModelSection(
          color: color,
          example: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: () {}, icon: const Icon(Icons.add), label: const Text('Añadir otra sesión')),
          ),
          howTo: 'Si entrenaste más de una vez (por la mañana y por la tarde, por ejemplo), añade otra sesión.',
        ),
        ModelSection(
          color: color,
          example: FilledButton(
            onPressed: () {},
            style: FilledButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.symmetric(vertical: 16)),
            child: const Text('Guardar', style: TextStyle(fontSize: 16)),
          ),
          howTo: '«Guardar» se activa cuando está todo contestado.',
        ),
      ],
    );
  }
}

/// Aviso «¿Qué estabas haciendo?».
class RandomPromptModel extends StatelessWidget {
  final DateTime now;
  final int recallMinutes;

  const RandomPromptModel({super.key, required this.now, required this.recallMinutes});

  static const activity = CompendiumActivity(
    code: '11582',
    heading: 'Ocupación',
    description: 'Sentado, trabajo con ordenador',
    mets: 1.3,
  );

  @override
  Widget build(BuildContext context) {
    const color = Colors.teal;
    final end = _at(now, 10, 45);
    return FormModel(
      title: 'Aviso rápido',
      color: color,
      sections: [
        ModelSection(
          title: '¿Qué estabas haciendo justo antes de este aviso?',
          titleSize: 20,
          color: color,
          example: Card(
            color: Colors.teal.shade50,
            child: ListTile(
              leading: const Icon(Icons.search, color: color),
              title: Text(activity.description),
              subtitle: Text(activity.heading),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            ),
          ),
          howTo: 'Piensa en lo que hacías justo antes de que sonara y búscalo. Lo que eliges a menudo aparece arriba '
              'para elegirlo con un toque.',
        ),
        ModelSection(
          title: '¿Desde cuándo y hasta cuándo?',
          titleSize: 18,
          color: color,
          example: TimeRangeField(
            start: end.subtract(Duration(minutes: recallMinutes)),
            end: end,
            onChanged: (_, _) {},
          ),
          howTo: 'Se proponen los $recallMinutes minutos anteriores al aviso. Ajústalos si la actividad empezó o acabó '
              'a otra hora.',
        ),
        ModelSection(
          title: '¿En qué contexto?',
          titleSize: 18,
          color: color,
          example: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in EmaContext.values)
                ChoiceChip(label: Text(c.label), selected: c == EmaContext.work, onSelected: _ignore),
            ],
          ),
          howTo: 'Elige el que mejor encaje con lo que hacías.',
        ),
        ModelSection(
          color: color,
          example: FilledButton(
            onPressed: () {},
            style: FilledButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.symmetric(vertical: 16)),
            child: const Text('Guardar', style: TextStyle(fontSize: 16)),
          ),
          howTo: 'Solo te llevará unos segundos.',
        ),
      ],
    );
  }
}
