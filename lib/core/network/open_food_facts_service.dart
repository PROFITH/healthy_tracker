import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class OpenFoodFactsService {
  /// Consulta el producto por su código de barras (EAN-13, UPC) en Open Food Facts
  static Future<Map<String, dynamic>?> fetchProductByBarcode(String barcode) async {
    try {
      final cleanBarcode = barcode.trim();
      final url = Uri.parse('https://world.openfoodfacts.org/api/v2/product/$cleanBarcode.json');

      final response = await http.get(
        url,
        headers: {
          'User-Agent': 'HealthyTracker_UGR - Research App - Version 1.0',
        },
      );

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
          final double energy = (nutriments['energy-kcal_100g'] as num?)?.toDouble() ??
              (nutriments['energy-kcal'] as num?)?.toDouble() ??
              (((nutriments['energy_100g'] as num?)?.toDouble() ?? 0.0) / 4.184); // Conversión si viene en kJ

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
          };
        }
      }
    } catch (e) {
      debugPrint('Excepción al consultar Open Food Facts: $e');
    }
    return null;
  }
}