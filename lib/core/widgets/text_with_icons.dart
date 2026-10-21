// lib/core/widgets/text_with_icons.dart

import 'package:flutter/material.dart';

/// Texto que nombra botones de la app con su icono: «[sync]» se ve como el
/// botón de sincronizar y «[menu]» como el de los tres puntos. Los
/// caracteres ⟳ y ⋮ no están en las fuentes de todos los móviles.
class TextWithIcons extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  const TextWithIcons(this.text, {super.key, this.style, this.textAlign});

  static const Map<String, IconData> icons = {'sync': Icons.sync, 'menu': Icons.more_vert};
  static final RegExp _marker = RegExp(r'\[(sync|menu)\]');

  @override
  Widget build(BuildContext context) {
    final effective = DefaultTextStyle.of(context).style.merge(style);
    final spans = <InlineSpan>[];
    var last = 0;
    for (final match in _marker.allMatches(text)) {
      if (match.start > last) spans.add(TextSpan(text: text.substring(last, match.start)));
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Icon(icons[match.group(1)], size: (effective.fontSize ?? 14) * 1.2, color: effective.color),
      ));
      last = match.end;
    }
    if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
    return Text.rich(TextSpan(children: spans), style: style, textAlign: textAlign);
  }
}
