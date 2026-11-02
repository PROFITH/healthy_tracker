// lib/features/forms/eating/exif_time.dart

import 'dart:io';
import 'dart:typed_data';

/// Hora a la que se hizo una foto JPEG (EXIF `DateTimeOriginal`, o
/// `DateTimeDigitized` o `DateTime`), en la hora local del móvil que la hizo.
/// Null si la foto no la tiene.
Future<DateTime?> photoTakenAt(File file) async {
  try {
    final raf = await file.open();
    try {
      final length = await raf.length();
      final bytes = await raf.read(length < 262144 ? length : 262144);
      return exifDateTime(bytes);
    } finally {
      await raf.close();
    }
  } catch (_) {
    return null;
  }
}

DateTime? exifDateTime(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
  var pos = 2;
  while (pos + 4 <= bytes.length) {
    if (bytes[pos] != 0xFF) return null;
    final marker = bytes[pos + 1];
    if (marker == 0xD9 || marker == 0xDA) return null; // fin o comienzo de la imagen
    final size = (bytes[pos + 2] << 8) | bytes[pos + 3];
    final start = pos + 4;
    if (marker == 0xE1 &&
        start + 6 <= bytes.length &&
        String.fromCharCodes(bytes.sublist(start, start + 4)) == 'Exif') {
      final end = (pos + 2 + size).clamp(0, bytes.length);
      return _tiffDateTime(ByteData.sublistView(bytes, start + 6, end));
    }
    pos += 2 + size;
  }
  return null;
}

DateTime? _tiffDateTime(ByteData tiff) {
  if (tiff.lengthInBytes < 8) return null;
  final little = tiff.getUint8(0) == 0x49; // "II"
  final endian = little ? Endian.little : Endian.big;
  int u16(int o) => tiff.getUint16(o, endian);
  int u32(int o) => tiff.getUint32(o, endian);

  /// Etiquetas de un IFD: etiqueta -> (tipo, número, valor o posición).
  Map<int, (int, int, int)> ifd(int offset) {
    final out = <int, (int, int, int)>{};
    if (offset <= 0 || offset + 2 > tiff.lengthInBytes) return out;
    final n = u16(offset);
    for (var i = 0; i < n; i++) {
      final e = offset + 2 + 12 * i;
      if (e + 12 > tiff.lengthInBytes) break;
      out[u16(e)] = (u16(e + 2), u32(e + 4), e + 8);
    }
    return out;
  }

  String? ascii((int, int, int)? entry) {
    if (entry == null || entry.$1 != 2) return null;
    final count = entry.$2;
    final at = count <= 4 ? entry.$3 : u32(entry.$3);
    if (at + count > tiff.lengthInBytes) return null;
    final chars = [for (var i = 0; i < count; i++) tiff.getUint8(at + i)].takeWhile((c) => c != 0);
    return String.fromCharCodes(chars);
  }

  final ifd0 = ifd(u32(4));
  final exifPointer = ifd0[0x8769];
  final exif = exifPointer == null ? const <int, (int, int, int)>{} : ifd(u32(exifPointer.$3));
  for (final text in [ascii(exif[0x9003]), ascii(exif[0x9004]), ascii(ifd0[0x0132])]) {
    final parsed = _parse(text);
    if (parsed != null) return parsed;
  }
  return null;
}

/// "2026:10:21 14:05:33" -> DateTime local.
DateTime? _parse(String? text) {
  if (text == null) return null;
  final m = RegExp(r'^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})').firstMatch(text.trim());
  if (m == null) return null;
  final v = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
  if (v[0] < 2000 || v[1] < 1 || v[1] > 12 || v[2] < 1 || v[2] > 31) return null;
  return DateTime(v[0], v[1], v[2], v[3], v[4], v[5]);
}
