// lib/core/storage/app_files.dart

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Carpetas de la app que el sistema no vacía.
///
/// El selector de fotos deja cada foto en la caché (Android) o en tmp (iOS),
/// y el sistema puede borrarlas antes de que lleguen a REDCap: las fotos de
/// las comidas se copian aquí al guardar el formulario.
class AppFiles {
  static const mealPhotosFolder = 'fotos_comidas';

  /// Para las pruebas: carpeta en lugar de la de la app.
  @visibleForTesting
  static Directory? baseOverride;

  static Future<Directory> _base() async {
    final override = baseOverride;
    if (override != null) return override;
    final databases = await getDatabasesPath();
    // Android: /data/user/0/<app>/databases → /data/user/0/<app>/files.
    // iOS: Documents → Library/Application Support.
    return Directory(Platform.isAndroid
        ? p.join(p.dirname(databases), 'files')
        : p.join(p.dirname(databases), 'Library', 'Application Support'));
  }

  /// La carpeta [name] de la app, creada si falta.
  static Future<Directory> dir(String name) async {
    final dir = Directory(p.join((await _base()).path, name));
    await dir.create(recursive: true);
    return dir;
  }

  /// Copia de [photo] en la carpeta de fotos de las comidas. Si no se puede
  /// copiar, devuelve [photo] tal cual: el registro se guarda igual.
  static Future<File> keepMealPhoto(File photo, {DateTime? now}) async {
    try {
      final folder = await dir(mealPhotosFolder);
      if (p.isWithin(folder.path, photo.path)) return photo;
      final t = (now ?? DateTime.now()).toLocal();
      String two(int v) => v.toString().padLeft(2, '0');
      final stamp = '${t.year}${two(t.month)}${two(t.day)}_${two(t.hour)}${two(t.minute)}${two(t.second)}';
      final extension = p.extension(photo.path).isEmpty ? '.jpg' : p.extension(photo.path).toLowerCase();
      var target = File(p.join(folder.path, 'comida_$stamp$extension'));
      for (var n = 2; await target.exists(); n++) {
        target = File(p.join(folder.path, 'comida_${stamp}_$n$extension'));
      }
      return await photo.copy(target.path);
    } catch (e) {
      debugPrint('No se pudo copiar la foto a la carpeta de la app: $e');
      return photo;
    }
  }

  /// Lleva a la carpeta de la app las fotos de las comidas sin enviar que
  /// aún están en la caché (comidas guardadas antes de esta versión).
  /// Devuelve cuántas ha copiado.
  static Future<int> rescueMealPhotos(Database db) async {
    var moved = 0;
    try {
      final folder = await dir(mealPhotosFolder);
      final rows = await db.query(
        'eating_logs',
        columns: ['id', 'image_path', 'start_time'],
        where: "is_synced = 0 AND image_path IS NOT NULL AND image_path != ''",
      );
      for (final row in rows) {
        final path = row['image_path'].toString();
        if (p.isWithin(folder.path, path)) continue;
        final photo = File(path);
        if (!await photo.exists()) continue;
        final kept = await keepMealPhoto(photo, now: DateTime.tryParse(row['start_time']?.toString() ?? ''));
        if (kept.path == path) continue;
        await db.update('eating_logs', {'image_path': kept.path}, where: 'id = ?', whereArgs: [row['id']]);
        moved++;
      }
    } catch (e) {
      debugPrint('No se pudieron llevar las fotos a la carpeta de la app: $e');
    }
    return moved;
  }
}
