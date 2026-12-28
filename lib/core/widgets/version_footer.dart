import 'package:flutter/material.dart';

import '../constants/app_version.dart';

/// La versión de la app en la esquina inferior izquierda, en su propia franja
/// para no tapar nada de la pantalla (`bottomNavigationBar` del Scaffold).
class VersionFooter extends StatelessWidget {
  const VersionFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
        child: Text(
          'v$appVersion',
          key: const ValueKey('app_version'),
          style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
