// lib/core/widgets/redcap_error_text.dart

import 'package:flutter/material.dart';

import '../network/redcap_settings.dart';

/// Por qué falló una llamada a REDCap y, debajo y en pequeño, el detalle
/// técnico, que se puede seleccionar para copiarlo.
class RedcapErrorText extends StatelessWidget {
  final RedcapCheckError error;

  const RedcapErrorText(this.error, {super.key});

  @override
  Widget build(BuildContext context) {
    final detail = error.detail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(error.message),
        if (detail != null && detail.isNotEmpty) ...[
          const SizedBox(height: 6),
          SelectableText(
            'Detalle técnico: $detail',
            key: const ValueKey('redcap_error_detail'),
            style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
