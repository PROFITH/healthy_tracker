// lib/core/widgets/save_button.dart

import 'package:flutter/material.dart';

/// El botón de guardar de todos los formularios: ancho, en el color del
/// formulario, con un indicador mientras guarda.
class SaveButton extends StatelessWidget {
  final String label;
  final Color color;
  final bool saving;
  final VoidCallback? onPressed;

  const SaveButton({
    super.key,
    this.label = 'Guardar',
    required this.color,
    this.saving = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      onPressed: saving ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 54),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      icon: saving
          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
          : const Icon(Icons.check),
      label: Text(label),
    );
  }
}
