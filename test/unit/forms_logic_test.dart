// test/unit/forms_logic_test.dart

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/features/ema/time_range_field.dart';
import 'package:healthy_tracker/features/forms/eating/exif_time.dart';
import 'package:healthy_tracker/features/forms/eating/food_search.dart';
import 'package:healthy_tracker/features/forms/eating/food_units.dart';
import 'package:healthy_tracker/features/forms/sleeping/phone_use.dart';

DateTime t(int day, int hour, [int minute = 0]) => DateTime(2026, 10, day, hour, minute);

PhoneEvent e(DateTime time, String kind) => PhoneEvent(time, kind);

/// Usar el móvil de [from] a [to]: desbloqueo, y apagado con bloqueo.
List<PhoneEvent> use(DateTime from, DateTime to) => [
      e(from.subtract(const Duration(seconds: 2)), 'on'),
      e(from, 'unlock'),
      e(to, 'off'),
      e(to.add(const Duration(seconds: 1)), 'lock'),
    ];

/// JPEG mínimo con EXIF (little endian) y DateTimeOriginal = [text].
Uint8List jpegWithExif(String text) {
  final tiff = BytesBuilder();
  void u16(int v) => tiff.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(int v) => tiff.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  tiff.add('II'.codeUnits);
  u16(42);
  u32(8); // IFD0
  u16(1); // una entrada: puntero al IFD Exif
  u16(0x8769);
  u16(4);
  u32(1);
  u32(26); // 8 + 2 + 12 + 4
  u32(0);
  u16(1); // IFD Exif: DateTimeOriginal
  u16(0x9003);
  u16(2);
  u32(20);
  u32(44); // 26 + 2 + 12 + 4
  u32(0);
  tiff.add([...text.codeUnits, 0]);
  final body = [...'Exif'.codeUnits, 0, 0, ...tiff.toBytes()];
  final size = body.length + 2;
  return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, size >> 8, size & 0xFF, ...body, 0xFF, 0xD9]);
}

void main() {
  group('Uso del móvil para el sueño', () {
    test('la noche va del último bloqueo al primer desbloqueo aunque mirase el móvil a las 3', () {
      final events = [
        ...use(t(20, 21, 0), t(20, 22, 10)),
        ...use(t(20, 23, 20), t(20, 23, 42)), // en la cama, con el móvil
        ...use(t(21, 3, 5), t(21, 3, 8)), // mira la hora
        e(t(21, 6, 0), 'on'), // ve la hora sin desbloquear
        e(t(21, 6, 0).add(const Duration(seconds: 5)), 'off'),
        ...use(t(21, 7, 5), t(21, 7, 30)),
      ];
      final night = PhoneUse.lastNight(events, t(21, 9));
      expect(night, isNotNull);
      expect(night!.lastLock, t(20, 23, 42));
      expect(night.firstUnlock, t(21, 7, 5));
    });

    test('el rato de tele sin móvil antes de acostarse no es la noche', () {
      final events = [
        ...use(t(20, 20, 50), t(20, 21, 0)),
        ...use(t(20, 23, 15), t(20, 23, 30)), // 15 min de uso: corta
        ...use(t(21, 7, 0), t(21, 7, 10)),
      ];
      final night = PhoneUse.lastNight(events, t(21, 8));
      expect(night!.lastLock, t(20, 23, 30));
      expect(night.firstUnlock, t(21, 7, 0));
    });

    test('quien abre el formulario usa el móvil ahora aunque falte el último desbloqueo', () {
      final events = [...use(t(20, 22, 0), t(20, 23, 50))];
      final night = PhoneUse.lastNight(events, t(21, 7, 40));
      expect(night!.lastLock, t(20, 23, 50));
      expect(night.firstUnlock, t(21, 7, 40));
    });

    test('sin bloqueo de pantalla cuenta la pantalla encendida', () {
      final events = [
        e(t(20, 22, 0), 'on'),
        e(t(20, 23, 0), 'off'),
        e(t(21, 7, 15), 'on'),
        e(t(21, 7, 20), 'off'),
      ];
      final night = PhoneUse.lastNight(events, t(21, 8));
      expect(night!.lastLock, t(20, 23, 0));
      expect(night.firstUnlock, t(21, 7, 15));
    });

    test('la siesta es el hueco más largo de la tarde', () {
      final events = [
        ...use(t(21, 14, 0), t(21, 15, 10)),
        ...use(t(21, 15, 55), t(21, 16, 0)),
        ...use(t(21, 16, 20), t(21, 16, 30)),
      ];
      final nap = PhoneUse.lastNap(events, t(21, 17));
      expect(nap!.lastLock, t(21, 15, 10));
      expect(nap.firstUnlock, t(21, 15, 55));
    });
  });

  group('Horas primero, día por defecto', () {
    test('acostarse a las 23:30 es la víspera, también el día del cambio de hora', () {
      // 25/10/2026: a las 3:00 vuelven a ser las 2:00.
      final end = t(25, 7, 30);
      final (start, _) = TimeRangeField.withTime(t(25, 6), end, true, const TimeOfDay(hour: 23, minute: 30));
      expect(start, t(24, 23, 30));
      expect(start.hour, 23);
    });

    test('dormirse pasada la medianoche vuelve al día del despertar', () {
      final (start, _) = TimeRangeField.withTime(t(20, 23, 30), t(21, 7), true, const TimeOfDay(hour: 0, minute: 15));
      expect(start, t(21, 0, 15));
    });

    test('cambiar el fin conserva el día que tiene sentido', () {
      final (_, end) = TimeRangeField.withTime(t(20, 23, 30), t(21, 7), false, const TimeOfDay(hour: 6, minute: 30));
      expect(end, t(21, 6, 30));
      final (_, sameDay) = TimeRangeField.withTime(t(21, 13), t(21, 13, 30), false, const TimeOfDay(hour: 14, minute: 0));
      expect(sameDay, t(21, 14));
    });

    test('días de calendario y etiquetas', () {
      expect(TimeRangeField.daysBetween(t(24, 23), t(25, 1)), 1);
      expect(TimeRangeField.addDays(t(25, 23, 30), -1), t(24, 23, 30));
      expect(TimeRangeField.dayLabel(t(21, 8), now: t(21, 20)), 'hoy (mié 21/10)');
      expect(TimeRangeField.dayLabel(t(20, 23), now: t(21, 8)), 'ayer (mar 20/10)');
    });
  });

  group('Alimentos', () {
    final foods = [
      {'id': 1, 'name': 'Arroz blanco, crudo', 'energy_kcal': 354.0},
      {'id': 2, 'name': 'Plátano', 'energy_kcal': 94.0},
      {'id': 3, 'name': 'Pan integral', 'energy_kcal': 228.0},
      {'id': 4, 'name': 'Bebida de arroz', 'energy_kcal': 47.0},
      {'id': 5, 'name': 'Zanahoria', 'energy_kcal': 35.0},
    ];
    final search = FoodSearch(foods);

    test('sin tildes, por palabras y con lo que empieza por lo buscado primero', () {
      expect(search.search('platano').map((f) => f['id']), [2]);
      expect(search.search('PAN integ').map((f) => f['id']), [3]);
      expect(search.search('arroz').map((f) => f['id']), [1, 4]);
      expect(search.search('zanahoria cruda'), isEmpty);
    });

    test('2 zanahorias medianas sin gramos; una cucharada se estima', () {
      const carrots = FoodItem(id: 5, name: 'Zanahoria', source: 'bedca', amount: 2, unit: 'unidad', size: 'mediano', kcalPer100g: 35);
      expect(carrots.amountText, '2 unidades, tamaño mediano');
      expect(carrots.grams, isNull);
      expect(carrots.energyKcal, isNull);
      final json = carrots.toJson();
      expect(json['unit'], 'unidad');
      expect(json['is_weighed_scale'], false);

      const oil = FoodItem(id: 9, name: 'Aceite de oliva', source: 'bedca', amount: 1, unit: 'cucharada', kcalPer100g: 899);
      expect(oil.grams, 15);
      expect(oil.gramsEstimated, isTrue);
      expect(oil.energyKcal, 135);

      const rice = FoodItem(id: 1, name: 'Arroz', source: 'bedca', amount: 80, unit: 'g', weighed: true, kcalPer100g: 354);
      expect(rice.amountText, '80 g ⚖️');
      expect(rice.energyKcal, 283);
      expect(rice.gramsEstimated, isFalse);
    });

    test('lee los alimentos guardados por versiones anteriores (solo gramos)', () {
      final old = FoodItem.fromJson({'id': 2, 'name': 'Plátano', 'source': 'bedca', 'grams': 120.0, 'is_weighed_scale': true, 'energy_kcal': 113.0});
      expect(old.unit, 'g');
      expect(old.amount, 120);
      expect(old.weighed, isTrue);
      expect(old.kcalPer100g, closeTo(94.2, 0.1));
      expect(formatAmount(0.5), '½');
      expect(formatAmount(1.5), '1,5');
    });
  });

  group('Hora de la foto', () {
    test('lee DateTimeOriginal del EXIF', () {
      expect(exifDateTime(jpegWithExif('2026:10:21 14:05:33')), DateTime(2026, 10, 21, 14, 5, 33));
    });

    test('sin EXIF no hay hora', () {
      expect(exifDateTime(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])), isNull);
      expect(exifDateTime(Uint8List.fromList([1, 2, 3, 4])), isNull);
    });
  });
}
