// lib/features/forms/eating/food_search.dart

/// Búsqueda de alimentos sin tildes ni mayúsculas y por palabras: «platano»
/// encuentra «Plátano» y «pan integ» encuentra «Pan integral». Los nombres
/// que empiezan por lo buscado salen primero, y los cortos antes que los
/// largos.
class FoodSearch {
  final List<Map<String, dynamic>> _foods;
  final List<String> _names;

  FoodSearch(List<Map<String, dynamic>> foods)
      : _foods = foods,
        _names = [for (final f in foods) normalize(f['name']?.toString() ?? '')];

  static const _from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  static const _to = 'aaaaaeeeeiiiiooooouuuunc';

  /// Minúsculas y sin tildes.
  static String normalize(String text) {
    final lower = text.toLowerCase();
    final out = StringBuffer();
    for (final rune in lower.runes) {
      final ch = String.fromCharCode(rune);
      final i = _from.indexOf(ch);
      out.write(i >= 0 ? _to[i] : ch);
    }
    return out.toString();
  }

  static final _separators = RegExp(r'[\s,;:()/.\-]+');

  List<Map<String, dynamic>> search(String query, {int limit = 40}) {
    final q = normalize(query.trim());
    if (q.isEmpty) return _foods.take(limit).toList();
    final words = q.split(_separators).where((w) => w.isNotEmpty).toList();
    final scored = <(int, int, int)>[]; // (puntuación, longitud, índice)
    for (var i = 0; i < _names.length; i++) {
      final name = _names[i];
      final nameWords = name.split(_separators);
      var score = 0;
      var all = true;
      for (final w in words) {
        if (nameWords.any((n) => n.startsWith(w))) {
          score += 2;
        } else if (name.contains(w)) {
          score += 1;
        } else {
          all = false;
          break;
        }
      }
      if (!all) continue;
      if (name.startsWith(q)) score += 4;
      if (nameWords.isNotEmpty && nameWords.first.startsWith(words.first)) score += 2;
      scored.add((score, name.length, i));
    }
    scored.sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    return [for (final s in scored.take(limit)) _foods[s.$3]];
  }
}
