// test/unit/compendium_test.dart

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:healthy_tracker/core/database/compendium_repository.dart';
import 'package:healthy_tracker/core/database/database_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  tearDownAll(() async {
    await DatabaseHelper.instance.close();
  });

  test('el lector de CSV respeta comillas, comas y saltos de línea', () {
    final rows = CompendiumRepository.parseCsv(
      '﻿code,description\r\n01003,"Bicicleta, de montaña ""suave"""\n02010,Simple\n',
    );
    expect(rows, [
      ['code', 'description'],
      ['01003', 'Bicicleta, de montaña "suave"'],
      ['02010', 'Simple'],
    ]);
  });

  test('normaliza tildes y mayúsculas para buscar', () {
    expect(CompendiumRepository.normalize('Natación, ESPALDA (ritmo)'), 'natacion espalda ritmo');
  });

  test('carga el compendio y busca palabras en cualquier orden y sin tildes', () async {
    final repository = CompendiumRepository();
    final all = await repository.search('', limit: 5000);
    final csvRows = CompendiumRepository.parseCsv(
      await rootBundle.loadString(CompendiumRepository.assetPath),
    );
    expect(all, hasLength(csvRows.length - 1));
    expect(all.map((a) => a.code).toSet(), hasLength(all.length), reason: 'códigos únicos');

    final sitting = await repository.search('TRANQUILO sentado');
    expect(sitting, isNotEmpty);
    expect(sitting.every((a) => CompendiumRepository.normalize(a.description).contains('sentado')), isTrue);

    final headings = await repository.headings();
    expect(headings, isNotEmpty);
    final inHeading = await repository.search('', heading: headings.first);
    expect(inHeading.every((a) => a.heading == headings.first), isTrue);
  });
}
