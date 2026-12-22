// lib/features/settings/connection_tiles.dart

import 'package:flutter/material.dart';

import '../../core/export/drive_upload.dart';
import '../../core/network/redcap_settings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/text_with_icons.dart';
import 'drive_upload_screen.dart';
import 'redcap_settings_screen.dart';

/// Las dos conexiones de la app, como dos opciones al mismo nivel: REDCap y
/// Google Drive, cada una con su estado y su botón para conectarla o
/// cambiarla. Se ve en la primera pantalla y en «Ajustes del estudio».
class ConnectionTiles extends StatelessWidget {
  /// Se llama al volver de cualquiera de las dos pantallas.
  final VoidCallback? onChanged;

  /// Una línea debajo que dice por dónde salen los registros.
  final bool showNote;

  const ConnectionTiles({super.key, this.onChanged, this.showNote = true});

  static String _when(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)} ${two(t.hour)}:${two(t.minute)}';
  }

  /// Por dónde salen los registros con las conexiones de ahora.
  static String note({required bool redcap, required bool drive}) {
    if (drive) {
      return redcap
          ? 'Los registros salen solos a Google Drive varias veces al día y con [sync]; lab_protocol_timer los pasa '
              'a REDCap desde el ordenador.'
          : 'Los registros salen solos a Google Drive varias veces al día y con [sync].';
    }
    if (redcap) return 'Los registros se envían solos a REDCap varias veces al día y con [sync].';
    return 'Sin conexión, los registros se guardan solo en este móvil (se pueden exportar a un archivo).';
  }

  Future<void> _open(BuildContext context, Widget screen) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    onChanged?.call();
  }

  Widget _tile(
    BuildContext context, {
    required String keyName,
    required IconData icon,
    required String name,
    required bool connected,
    required String status,
    required VoidCallback onTap,
  }) {
    return Card(
      key: ValueKey('connection_${keyName}_card'),
      color: connected ? context.tint(AppTheme.seed) : null,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        leading: CircleAvatar(
          backgroundColor: AppTheme.seed.withValues(alpha: 0.15),
          child: Icon(connected ? Icons.cloud_done : icon, color: context.accent(AppTheme.seed)),
        ),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(status),
        trailing: FilledButton.tonal(
          key: ValueKey('connection_$keyName'),
          onPressed: onTap,
          child: Text(connected ? 'Cambiar' : 'Conectar'),
        ),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final redcap = RedcapSettings.instance;
    final drive = DriveUploadSettings.instance;
    final lastSent = drive.lastSent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tile(
          context,
          keyName: 'redcap',
          icon: Icons.cloud_outlined,
          name: 'REDCap',
          connected: redcap.hasToken,
          status: !redcap.hasToken
              ? 'Sin conectar'
              : redcap.lastSent == null
                  ? redcap.summary
                  : '${redcap.summary} · último envío ${_when(redcap.lastSent!)}',
          onTap: () => _open(context, RedcapSettingsScreen()),
        ),
        const SizedBox(height: 8),
        _tile(
          context,
          keyName: 'drive',
          icon: Icons.add_to_drive,
          name: 'Google Drive',
          connected: drive.isConfigured,
          status: !drive.isConfigured
              ? 'Sin conectar'
              : lastSent == null
                  ? 'Conectado · aún no se ha enviado nada'
                  : 'Conectado · último envío ${_when(lastSent)}',
          onTap: () => _open(context, const DriveUploadScreen()),
        ),
        if (showNote)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextWithIcons(note(redcap: redcap.hasToken, drive: drive.isConfigured), style: context.hintStyle),
          ),
      ],
    );
  }
}
