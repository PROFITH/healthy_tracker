import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:healthy_tracker/core/theme/app_theme.dart';

/// Colour the label of the chip with [label] is painted with.
Color? _labelColor(WidgetTester tester, String label) {
  final rich = tester.widget<RichText>(
    find.descendant(of: find.widgetWithText(RawChip, label), matching: find.byType(RichText)),
  );
  return rich.text.style?.color;
}

void main() {
  // Flutter takes the theme's chip label style instead of its defaults, so
  // the theme must give the labels a colour: a style with only a font size
  // left every chip label white, unreadable in the light theme.
  for (final (name, theme) in [('claro', AppTheme.light()), ('oscuro', AppTheme.dark())]) {
    testWidgets('las fichas se leen en el tema $name', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Wrap(
              children: [
                ChoiceChip(label: const Text('Muñeca'), selected: false, onSelected: (_) {}),
                ChoiceChip(label: const Text('Muslo'), selected: true, onSelected: (_) {}),
                FilterChip(label: const Text('Caminar'), selected: false, onSelected: (_) {}),
                const ChoiceChip(label: Text('Apagada'), selected: false, onSelected: null),
              ],
            ),
          ),
        ),
      );
      final scheme = theme.colorScheme;
      final dark = theme.brightness == Brightness.dark;

      expect(_labelColor(tester, 'Muñeca'), scheme.onSurfaceVariant);
      expect(_labelColor(tester, 'Caminar'), scheme.onSurfaceVariant);
      expect(_labelColor(tester, 'Muslo'), scheme.onSurface);
      expect(_labelColor(tester, 'Apagada'), scheme.onSurface.withValues(alpha: 0.38));
      expect(theme.chipTheme.labelStyle?.fontSize, 15);
      // The font is the text theme's, not Flutter's fallback.
      expect(theme.chipTheme.labelStyle?.fontFamily, theme.textTheme.labelLarge?.fontFamily);
      expect(theme.chipTheme.labelStyle?.fontWeight, theme.textTheme.labelLarge?.fontWeight);

      // Dark text on the light background, light text on the dark one.
      for (final label in ['Muñeca', 'Muslo', 'Caminar']) {
        final color = _labelColor(tester, label)!;
        expect(color.computeLuminance() > 0.5, dark, reason: '$label en tema $name');
        expect(color.a, 1.0, reason: '$label en tema $name');
      }
    });
  }
}
