// lib/features/tutorial/form_models.dart

import 'package:flutter/material.dart';

import '../compendium/quick_activities.dart';

import '../../core/database/compendium_repository.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/effort_slider.dart';
import '../../core/widgets/form_section.dart';
import '../../core/widgets/save_button.dart';
import '../ema/ema_prompt.dart';
import '../ema/time_range_field.dart';
import '../forms/eating/eating_form_screen.dart';
import '../forms/eating/food_units.dart';
import '../forms/generic/generic_form_screen.dart';
import '../forms/non_wear/non_wear_form_screen.dart';
import '../forms/sleeping/sleeping_form_screen.dart';

// Modelos de los formularios para el tutorial: la misma pantalla que verá el
// participante, con un ejemplo relleno que no se puede tocar. Si cambia un
// formulario, cambia aquí su modelo.

void _ignore(Object? _) {}

/// Pantalla de ejemplo: la barra de color del formulario y, debajo, su
/// contenido tal cual, sin poder tocarlo.
class FormModel extends StatelessWidget {
  final String title;
  final Color color;
  final List<Widget> children;

  const FormModel({super.key, required this.title, required this.color, required this.children});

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
          IgnorePointer(
            child: ExcludeFocus(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Campo de texto ya escrito (sin controlador, solo para mirar).
Widget _filledField(String text, {String? label}) => InputDecorator(
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      child: Text(text),
    );

/// Las opciones de una pregunta, con [selected] marcada.
Widget _choices(BuildContext context, Color color, Iterable<String> labels, String selected) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final label in labels)
          ChoiceChip(
            label: Text(label),
            selected: label == selected,
            selectedColor: context.tint(color),
            onSelected: _ignore,
          ),
      ],
    );

/// La actividad elegida en un buscador del compendio.
Widget _pickedActivity(BuildContext context, Color color, CompendiumActivity activity) => Card(
      margin: EdgeInsets.zero,
      color: context.tint(color),
      child: ListTile(
        leading: Icon(Icons.check_circle, color: context.accent(color)),
        title: Text(activity.description),
        subtitle: Text(activity.heading),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      ),
    );

Widget _question(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
    );

Widget _promptSaveButton(Color color) => FilledButton(
      onPressed: () {},
      style: FilledButton.styleFrom(backgroundColor: color, padding: const EdgeInsets.symmetric(vertical: 16)),
      child: const Text('Guardar', style: TextStyle(fontSize: 16)),
    );

/// Hora de hoy (o de [dayOffset] días antes o después) para los ejemplos.
DateTime _at(DateTime now, int hour, int minute, {int dayOffset = 0}) =>
    DateTime(now.year, now.month, now.day + dayOffset, hour, minute);

// -----------------------------------------------------------------------------
// Formularios de la pantalla principal
// -----------------------------------------------------------------------------

/// «Me he quitado el dispositivo».
class NonWearModel extends StatelessWidget {
  final List<String> devices;
  final DateTime now;

  const NonWearModel({super.key, required this.devices, required this.now});

  @override
  Widget build(BuildContext context) {
    const color = NonWearFormScreen.color;
    final shown = devices.isEmpty ? const ['Muñeca'] : devices;
    return FormModel(
      title: 'Me he quitado el dispositivo',
      color: color,
      children: [
        FormSection(
          title: shown.length == 1 ? 'Dispositivo' : '¿Qué te has quitado?',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < shown.length; i++)
                FilterChip(
                  label: Text(shown[i]),
                  selected: i == 0,
                  selectedColor: context.tint(color),
                  checkmarkColor: context.accent(color),
                  onSelected: _ignore,
                ),
            ],
          ),
        ),
        FormSection(
          title: '¿Desde cuándo hasta cuándo?',
          child: TimeRangeField(
            start: _at(now, 18, 0),
            end: _at(now, 19, 15),
            color: color,
            allowDayChange: true,
            onChanged: (_, _) {},
          ),
        ),
        FormSection(
          title: '¿Qué hiciste mientras tanto?',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _choices(context, color, NonWearFormScreen.activityTypes.values, 'Deporte'),
              const SizedBox(height: 12),
              _filledField('Natación en piscina', label: 'Detalles (opcional)'),
            ],
          ),
        ),
        FormSection(
          title: '¿Cuánto esfuerzo te supuso?',
          child: EffortSlider(value: 6, color: color, onChanged: _ignore),
        ),
        FormSection(
          title: '¿Por qué te lo quitaste?',
          child: _choices(context, color, NonWearFormScreen.reasons.values, NonWearFormScreen.reasons.values.first),
        ),
        FormSection(
          title: 'Algo más (opcional)',
          child: _filledField('Me lo volví a poner al salir de la ducha.'),
        ),
        SaveButton(color: color, onPressed: () {}),
      ],
    );
  }
}

/// «Registrar actividad».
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
    const color = GenericFormScreen.color;
    return FormModel(
      title: 'Registrar actividad',
      color: color,
      children: [
        FormSection(title: '¿Qué actividad has hecho?', child: _pickedActivity(context, color, activity)),
        FormSection(
          title: '¿Desde cuándo hasta cuándo?',
          child: TimeRangeField(
            start: _at(now, 7, 30),
            end: _at(now, 8, 15),
            color: color,
            allowDayChange: true,
            onChanged: (_, _) {},
          ),
        ),
        FormSection(
          title: '¿Cuánto esfuerzo te supuso?',
          child: EffortSlider(value: 5, color: color, onChanged: _ignore),
        ),
        FormSection(title: 'Algo más (opcional)', child: _filledField('Por el parque, con cuestas.')),
        SaveButton(color: color, onPressed: () {}),
      ],
    );
  }
}

/// «Registrar sueño».
class SleepModel extends StatelessWidget {
  final DateTime now;

  const SleepModel({super.key, required this.now});

  @override
  Widget build(BuildContext context) {
    const color = SleepingFormScreen.color;
    final start = _at(now, 23, 30, dayOffset: -1);
    final end = _at(now, 7, 15);
    return FormModel(
      title: 'Registrar sueño',
      color: color,
      children: [
        FormSection(
          title: '¿Noche o siesta?',
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'night', label: Text('Sueño nocturno'), icon: Icon(Icons.nightlight_round)),
              ButtonSegment(value: 'nap', label: Text('Siesta'), icon: Icon(Icons.wb_sunny_outlined)),
            ],
            selected: const {'night'},
            onSelectionChanged: _ignore,
          ),
        ),
        FormSection(
          title: '¿A qué hora te acostaste y te despertaste?',
          child: Column(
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
                style: context.hintStyle,
              ),
            ],
          ),
        ),
        FormSection(
          title: '¿Qué tal has dormido?',
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      iconSize: 40,
                      onPressed: () {},
                      icon: Icon(i <= 4 ? Icons.star : Icons.star_border, color: Colors.amber),
                    ),
                ],
              ),
              Text(
                SleepingFormScreen.ratingText(4),
                style: TextStyle(fontWeight: FontWeight.bold, color: context.accent(color)),
              ),
            ],
          ),
        ),
        FormSection(
          title: '¿Llevas puestos todos los dispositivos?',
          child: Wrap(
            spacing: 8,
            children: [
              ChoiceChip(label: const Text('Sí, todos'), selected: true, onSelected: _ignore),
              ChoiceChip(label: const Text('No, me falta alguno'), selected: false, onSelected: _ignore),
            ],
          ),
        ),
        FormSection(title: 'Algo más (opcional)', child: _filledField('Tardé en dormirme.')),
        SaveButton(color: color, onPressed: () {}),
      ],
    );
  }
}

/// «Registrar comida».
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
    const color = EatingFormScreen.color;
    final accent = context.accent(color);
    final start = _at(now, 14, 5);
    return FormModel(
      title: 'Registrar comida',
      color: color,
      children: [
        FormSection(
          title: 'Foto del plato',
          hint: 'Hazla antes de empezar a comer. Si ya la hiciste con la cámara, elígela de la galería.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: BoxDecoration(color: context.tint(color), borderRadius: BorderRadius.circular(8)),
                    child: Icon(Icons.lunch_dining, color: accent, size: 40),
                  ),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        FilledButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Repetir foto'),
                          style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {},
                          icon: Icon(Icons.photo_library, color: accent),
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
                style: context.hintStyle,
              ),
            ],
          ),
        ),
        FormSection(
          title: '¿Qué comida y cuándo?',
          child: Column(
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
        ),
        FormSection(
          title: '¿Qué has comido? (opcional)',
          hint: 'Busca cada alimento y di cuánto: en gramos si lo pesaste, o en medidas caseras.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final food in foods)
                Card(
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: Icon(food.weighed ? Icons.scale : Icons.restaurant, color: accent),
                    title: Text(food.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text(food.amountText),
                    trailing: const Icon(Icons.edit, size: 20),
                  ),
                ),
              const SizedBox(height: 8),
              InputDecorator(
                isEmpty: true,
                decoration: InputDecoration(
                  hintText: 'Busca un alimento (arroz, plátano, aceite...)',
                  hintMaxLines: 1,
                  prefixIcon: Icon(Icons.search, color: accent),
                  border: const OutlineInputBorder(),
                ),
                child: const SizedBox.shrink(),
              ),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: () {},
                    icon: Icon(Icons.qr_code_scanner, color: accent),
                    label: Text('Escanear código de barras', style: TextStyle(color: accent)),
                  ),
                  TextButton.icon(
                    onPressed: () {},
                    icon: Icon(Icons.public, color: accent),
                    label: Text('Buscar productos de marca', style: TextStyle(color: accent)),
                  ),
                ],
              ),
            ],
          ),
        ),
        FormSection(
          title: 'Algo más (opcional)',
          child: _filledField('Con ensalada de lechuga y tomate, sin pan.'),
        ),
        SaveButton(color: color, onPressed: () {}),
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
      margin: EdgeInsets.zero,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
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
                  Text('HealthyTracker · ahora', style: context.hintStyle.copyWith(fontSize: 12)),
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
      title: 'Cierre del día',
      color: color,
      children: [
        if (showLogged)
          Card(
            margin: const EdgeInsets.only(bottom: 20),
            color: context.tint(color),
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
                    subtitle: Text('${TimeRangeField.clock(_at(now, 7, 30))}-${TimeRangeField.clock(_at(now, 8, 15))}'),
                  ),
                  Text(
                    'No hace falta volver a apuntarlo. Si marcas «Sí», añade solo el ejercicio que no esté aquí.',
                    style: context.hintStyle,
                  ),
                ],
              ),
            ),
          ),
        const Text('¿Has hecho ejercicio físico hoy?', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Row(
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
        Card(
          margin: const EdgeInsets.only(top: 16),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Sesión 1', style: TextStyle(fontWeight: FontWeight.bold)),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.check_circle, color: context.accent(color)),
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
                const Text('¿Cuánto esfuerzo te supuso?', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                EffortSlider(value: 6, color: color, onChanged: _ignore),
                const SizedBox(height: 12),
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
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: () {}, icon: const Icon(Icons.add), label: const Text('Añadir otra sesión')),
        ),
        const SizedBox(height: 20),
        const Text('¿Te has quitado hoy algún dispositivo?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text('Sin contar el calzado. Un «No» también nos ayuda mucho.', style: context.hintStyle),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ChoiceChip(label: const Center(child: Text('Sí')), selected: false, onSelected: _ignore),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ChoiceChip(label: const Center(child: Text('No')), selected: true, onSelected: _ignore),
            ),
          ],
        ),
        const SizedBox(height: 24),
        _promptSaveButton(color),
      ],
    );
  }
}

/// Aviso «¿Qué estabas haciendo?».
class RandomPromptModel extends StatelessWidget {
  final DateTime now;
  final int recallMinutes;

  const RandomPromptModel({super.key, required this.now, required this.recallMinutes});

  static final activity = QuickActivities.defaults[1].activity;

  @override
  Widget build(BuildContext context) {
    const color = Colors.teal;
    final end = _at(now, 10, 45);
    return FormModel(
      title: 'Aviso rápido',
      color: color,
      children: [
        Text(
          '¿Qué estabas haciendo a las ${TimeRangeField.clock(end)}?',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 12),
          child: Text('Justo cuando llegó el aviso.', style: context.hintStyle),
        ),
        QuickActivityPicker(participantId: '', selected: activity, onChanged: (_) {}),
        _question('¿Cuándo empezaste y terminaste esa actividad?'),
        TimeRangeField(
          start: end.subtract(Duration(minutes: recallMinutes)),
          end: end,
          onChanged: (_, _) {},
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: false,
          onChanged: (_) {},
          title: const Text('Todavía la sigo haciendo'),
        ),
        _question('¿En qué contexto?'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in EmaContext.values)
              ChoiceChip(label: Text(c.label), selected: c == EmaContext.work, onSelected: _ignore),
          ],
        ),
        const SizedBox(height: 28),
        _promptSaveButton(color),
      ],
    );
  }
}
