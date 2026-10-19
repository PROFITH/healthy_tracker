import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class OpenFoodFactsService {
  static const _headers = {'User-Agent': 'HealthyTracker_UGR - Research App - Version 1.0'};

  /// Energía por 100 g/ml de un producto de Open Food Facts.
  static double _energy(Map<String, dynamic> nutriments) =>
      (nutriments['energy-kcal_100g'] as num?)?.toDouble() ??
      (nutriments['energy-kcal'] as num?)?.toDouble() ??
      (((nutriments['energy_100g'] as num?)?.toDouble() ?? 0.0) / 4.184);

  /// Busca productos por nombre (productos vendidos en España primero).
  /// Devuelve la misma forma que [fetchProductByBarcode].
  static Future<List<Map<String, dynamic>>> searchProducts(String query, {int limit = 20}) async {
    final text = query.trim();
    if (text.length < 3) return [];
    try {
      final url = Uri.https('es.openfoodfacts.org', '/cgi/search.pl', {
        'search_terms': text,
        'search_simple': '1',
        'action': 'process',
        'json': '1',
        'page_size': '$limit',
        'fields': 'code,product_name,product_name_es,brands,nutriments',
      });
      final response = await http.get(url, headers: _headers).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return [];
      final products = (jsonDecode(response.body)['products'] as List?) ?? [];
      return [
        for (final p in products.cast<Map<String, dynamic>>())
          if ((p['product_name_es'] ?? p['product_name'])?.toString().trim().isNotEmpty == true)
            {
              'id': p['code']?.toString() ?? '',
              'name': [
                (p['product_name_es'] ?? p['product_name']).toString().trim(),
                if ((p['brands'] ?? '').toString().trim().isNotEmpty) '(${p['brands'].toString().split(',').first.trim()})',
              ].join(' '),
              'category': 'Open Food Facts',
              'energy_kcal': _energy(Map<String, dynamic>.from(p['nutriments'] ?? {})).roundToDouble(),
              'proteins': (p['nutriments']?['proteins_100g'] as num?)?.toDouble() ?? 0.0,
              'carbs': (p['nutriments']?['carbohydrates_100g'] as num?)?.toDouble() ?? 0.0,
              'fats': (p['nutriments']?['fat_100g'] as num?)?.toDouble() ?? 0.0,
              'source': 'off',
            },
      ];
    } catch (e) {
      debugPrint('Excepción al buscar en Open Food Facts: $e');
      return [];
    }
  }

  /// Consulta el producto por su código de barras (EAN-13, UPC) en Open Food Facts
  static Future<Map<String, dynamic>?> fetchProductByBarcode(String barcode) async {
    try {
      final cleanBarcode = barcode.trim();
      final url = Uri.parse('https://world.openfoodfacts.org/api/v2/product/$cleanBarcode.json');

      final response = await http.get(url, headers: _headers);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body);

        if (data['status'] == 1 && data['product'] != null) {
          final product = data['product'];
          final nutriments = product['nutriments'] ?? {};

          // Extraer nombre del producto
          final String name = product['product_name_es'] ??
              product['product_name'] ??
              product['generic_name_es'] ??
              'Producto ($cleanBarcode)';

          // Extraer energía y macronutrientes por 100g/ml
          final double energy = _energy(Map<String, dynamic>.from(nutriments));

          final double proteins = (nutriments['proteins_100g'] as num?)?.toDouble() ?? 0.0;
          final double carbs = (nutriments['carbohydrates_100g'] as num?)?.toDouble() ?? 0.0;
          final double fats = (nutriments['fat_100g'] as num?)?.toDouble() ?? 0.0;

          return {
            'id': cleanBarcode,
            'name': name,
            'category': 'Código de Barras (Open Food Facts)',
            'energy_kcal': energy.roundToDouble(),
            'proteins': proteins,
            'carbs': carbs,
            'fats': fats,
            'is_barcode': true,
            'source': 'off',
          };
        }
      }
    } catch (e) {
      debugPrint('Excepción al consultar Open Food Facts: $e');
    }
    return null;
  }
}