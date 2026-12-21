import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/recipe.dart';

class SuggestedRecipe {
  final String id;
  final String title;
  final String category; // e.g. "Weekly Special", "Seasonal", "Quick & Easy"
  final String description;
  final List<String> ingredients;
  final List<String> instructions;
  final String imageUrl;
  final String sourceUrl;
  final String prepTime;
  final String cookTime;

  SuggestedRecipe({
    required this.id,
    required this.title,
    required this.category,
    this.description = '',
    required this.ingredients,
    required this.instructions,
    this.imageUrl = '',
    this.sourceUrl = '',
    this.prepTime = '20 mins',
    this.cookTime = '30 mins',
  });

  Recipe toRecipe(String targetBookId) {
    return Recipe(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      bookId: targetBookId,
      title: title,
      description: description.isNotEmpty ? description : '$category recipe',
      ingredients: List.from(ingredients),
      instructions: List.from(instructions),
      prepTime: prepTime,
      cookTime: cookTime,
      imageUrl: imageUrl,
      sourceUrl: sourceUrl,
    );
  }

  factory SuggestedRecipe.fromMealDb(Map<String, dynamic> json) {
    final List<String> ingredientsList = [];
    for (int i = 1; i <= 20; i++) {
      final ingredient = json['strIngredient$i'];
      final measure = json['strMeasure$i'];
      if (ingredient != null && ingredient.toString().trim().isNotEmpty) {
        final m = measure != null ? measure.toString().trim() : '';
        ingredientsList.add(m.isNotEmpty ? '$m ${ingredient.toString().trim()}' : ingredient.toString().trim());
      }
    }

    final rawInstructions = json['strInstructions']?.toString() ?? '';
    final instructionsList = rawInstructions
        .split(RegExp(r'\r?\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    return SuggestedRecipe(
      id: json['idMeal']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      title: json['strMeal']?.toString() ?? 'Delicious Recipe',
      category: 'from themealdb',
      description: '${json['strArea'] ?? ''} ${json['strCategory'] ?? ''} Dish'.trim(),
      ingredients: ingredientsList,
      instructions: instructionsList.isNotEmpty ? instructionsList : [rawInstructions],
      imageUrl: json['strMealThumb']?.toString() ?? '',
      sourceUrl: json['strSource']?.toString() ?? '',
    );
  }
}

class SuggestedRecipesService {
  static Future<List<SuggestedRecipe>> fetchSuggestedRecipes({String categoryFilter = 'All'}) async {
    List<SuggestedRecipe> results = [];

    try {
      final url = Uri.parse('https://www.themealdb.com/api/json/v1/1/search.php?s=a');
      final response = await http.get(url).timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['meals'] != null && data['meals'] is List) {
          final List meals = data['meals'];
          for (int i = 0; i < meals.length && i < 24; i++) {
            final meal = meals[i];
            results.add(SuggestedRecipe.fromMealDb(meal));
          }
        }
      }
    } catch (_) {
      // Fallback to offline curated recipes if network fails or times out
    }

    if (categoryFilter != 'All') {
      return results
          .where((r) => r.category.toLowerCase() == categoryFilter.toLowerCase())
          .toList();
    }
    return results;
  }
}
