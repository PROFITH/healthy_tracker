// lib/core/widgets/form_section.dart

import 'package:flutter/material.dart';

/// Una pregunta de un formulario: título corto y, debajo, lo que se toca.
/// Los formularios son listas de estas secciones, sin numerar.
class FormSection extends StatelessWidget {
  final String title;
  final Widget child;

  /// Nota breve bajo el título (opcional), para lo que no es evidente.
  final String? hint;

  const FormSection({super.key, required this.title, required this.child, this.hint});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(hint!, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}
