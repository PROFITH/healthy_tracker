// lib/features/settings/export_records.dart

import 'package:flutter/material.dart';

import '../../core/export/records_export.dart';

/// «Exportar registros a un archivo»: para cuando el móvil no llega a REDCap
/// ni a Google Drive. Guarda en Descargas un archivo con lo que no ha
/// llegado, que se pasa al ordenador por cable y se envía con
/// lab_protocol_timer. Pregunta antes y dice dónde quedó el archivo.
Future<void> exportRecords(BuildContext context, String participantId) async {
  final go = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Exportar registros a un archivo'),
      content: const SingleChildScrollView(
        child: Text(
          'Se guarda en Descargas › healthy_tracker un archivo con todos los registros que no han llegado a '
          'REDCap desde este móvil, con sus fotos.\n\n'
          'Después, conecta el móvil al ordenador por cable, copia el archivo y envíalo a REDCap con '
          'lab_protocol_timer («Enviar a REDCap los registros del móvil…»). Desde ese momento, ⟳ ya no los '
          'envía, para no duplicarlos.',
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancelar')),
        FilledButton(
          key: const ValueKey('export_confirm'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Exportar'),
        ),
      ],
    ),
  );
  if (go != true || !context.mounted) return;

  final navigator = Navigator.of(context);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 20),
          Expanded(child: Text('Exportando los registros…')),
        ],
      ),
    ),
  );
  String title;
  String message;
  try {
    final saved = await RecordsExport.exportToDownloads(participantId);
    final result = saved.result;
    final location = saved.location;
    if (location == null) {
      title = 'Nada que exportar';
      message = 'Todo lo guardado en este móvil ya está en REDCap.';
    } else {
      String count(int n, String one, String many) => n == 1 ? '1 $one' : '$n $many';
      final attachments = [
        if (result.photos > 0) count(result.photos, 'foto', 'fotos'),
        if (result.videos > 0) count(result.videos, 'vídeo', 'vídeos'),
      ];
      title = 'Archivo guardado';
      message = '${count(result.records, 'registro', 'registros')}'
          '${attachments.isEmpty ? '' : ' y ${attachments.join(' y ')}'}, en:\n\n'
          '$location\n\n'
          'Conecta el móvil al ordenador por cable, en modo «Transferencia de archivos», copia el archivo a la '
          'carpeta de la visita y envíalo con lab_protocol_timer.'
          '${result.missingFiles == 0 ? '' : '\n\n${result.missingFiles == 1 ? 'Falta 1 foto o vídeo, que ya no estaba' : 'Faltan ${result.missingFiles} fotos o vídeos, que ya no estaban'} en el móvil; sus registros van igual.'}';
    }
  } catch (e) {
    title = 'No se pudo exportar';
    message = 'Los registros siguen en el móvil, sin cambios.\n\nDetalle técnico: $e';
  }
  navigator.pop();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const ValueKey('export_result'),
      title: Text(title),
      content: SingleChildScrollView(child: SelectableText(message)),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cerrar'))],
    ),
  );
}
