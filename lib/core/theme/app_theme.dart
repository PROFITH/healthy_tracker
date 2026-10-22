// lib/core/theme/app_theme.dart

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema de la app: claro, oscuro o el del teléfono. El participante lo elige
/// en el menú de la pantalla principal («Tema») y se guarda en el teléfono.
class AppTheme {
  AppTheme._();

  static const String prefsKey = 'theme_mode';
  static const Color seed = Colors.teal;

  /// Modo elegido. `MaterialApp` lo escucha y cambia al momento.
  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(ThemeMode.system);

  static String label(ThemeMode value) => switch (value) {
        ThemeMode.system => 'Como el teléfono',
        ThemeMode.light => 'Claro',
        ThemeMode.dark => 'Oscuro',
      };

  /// Lee el modo guardado. Se llama en `main` antes de `runApp`.
  static Future<void> load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(prefsKey);
      mode.value = ThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => ThemeMode.system);
    } catch (e) {
      debugPrint('No se pudo leer el tema: $e');
    }
  }

  static Future<void> set(ThemeMode value) async {
    mode.value = value;
    try {
      await (await SharedPreferences.getInstance()).setString(prefsKey, value.name);
    } catch (e) {
      debugPrint('No se pudo guardar el tema: $e');
    }
  }

  static ThemeData light() => _theme(Brightness.light);
  static ThemeData dark() => _theme(Brightness.dark);

  static ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
    final base = ThemeData(colorScheme: scheme, useMaterial3: true);
    return base.copyWith(
      // Botones y campos un poco más altos: se tocan con el móvil en la mano.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48), textStyle: const TextStyle(fontSize: 16)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
      // Flutter uses the chip label style of the theme instead of its own
      // defaults, so the style has to be complete: its font (the text
      // theme's labelLarge) and its colour by state. With only a font size,
      // the labels of every chip were drawn white in both themes.
      chipTheme: ChipThemeData(
        labelStyle: (base.textTheme.labelLarge ?? const TextStyle()).copyWith(
          fontSize: 15,
          color: WidgetStateColor.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return scheme.onSurface.withValues(alpha: 0.38);
            // Selected chips get a tint of the form colour as background, so
            // the plain text colour reads on them in both themes.
            if (states.contains(WidgetState.selected)) return scheme.onSurface;
            return scheme.onSurfaceVariant;
          }),
        ),
      ),
      cardTheme: const CardThemeData(margin: EdgeInsets.zero),
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    );
  }
}

/// Diálogo «Tema»: como el teléfono, claro u oscuro.
Future<void> showThemeDialog(BuildContext context) => showDialog<void>(
      context: context,
      builder: (context) => ValueListenableBuilder<ThemeMode>(
        valueListenable: AppTheme.mode,
        builder: (context, current, _) => SimpleDialog(
          title: const Text('Tema de la app'),
          children: [
            RadioGroup<ThemeMode>(
              groupValue: current,
              onChanged: (value) {
                if (value != null) AppTheme.set(value);
              },
              child: Column(
                children: [
                  for (final value in ThemeMode.values)
                    RadioListTile<ThemeMode>(
                      key: ValueKey('theme_${value.name}'),
                      title: Text(AppTheme.label(value)),
                      value: value,
                    ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Listo')),
              ),
            ),
          ],
        ),
      ),
    );

/// Colores que se ven bien en claro y en oscuro.
extension SoftColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// Fondo tenue del color de un formulario o de un estado (antes, los
  /// `shade50` y `shade100`, que en oscuro dejaban el texto ilegible).
  Color tint(Color color) =>
      Color.alphaBlend(color.withValues(alpha: isDark ? 0.30 : 0.12), Theme.of(this).colorScheme.surface);

  /// Un color de formulario que se lee sobre el fondo (más claro en oscuro).
  Color accent(Color color) => isDark ? Color.lerp(color, Colors.white, 0.35)! : color;

  /// Texto secundario: notas bajo los campos y en las tarjetas.
  Color get hint => Theme.of(this).colorScheme.onSurfaceVariant;

  TextStyle get hintStyle => TextStyle(color: hint, fontSize: 13);
}
