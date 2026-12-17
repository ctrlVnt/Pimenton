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

  factory SuggestedRecipe.fromMealDb(Map<String, dynamic> json, String categoryTag) {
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
      category: categoryTag,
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
          for (int i = 0; i < meals.length && i < 10; i++) {
            final meal = meals[i];
            final tag = (i % 2 == 0) ? 'Weekly Special' : 'Seasonal';
            results.add(SuggestedRecipe.fromMealDb(meal, tag));
          }
        }
      }
    } catch (_) {
      // Fallback to offline curated recipes if network fails or times out
    }

    if (results.isEmpty) {
      results = getFallbackRecipes();
    } else {
      // Append fallback recipes for variety
      final fallback = getFallbackRecipes();
      results.addAll(fallback);
    }

    if (categoryFilter != 'All') {
      return results
          .where((r) => r.category.toLowerCase() == categoryFilter.toLowerCase())
          .toList();
    }
    return results;
  }

  static List<SuggestedRecipe> getFallbackRecipes() {
    return [
      SuggestedRecipe(
        id: 's1',
        title: 'Mediterranean Lemon Herb Chicken',
        category: 'Weekly Special',
        description: 'Juicy chicken breast marinated in fresh lemon juice, garlic, and Mediterranean herbs.',
        ingredients: [
          '4 chicken breasts',
          '3 tbsp olive oil',
          '2 lemons (juiced and zested)',
          '4 cloves garlic (minced)',
          '1 tbsp dried oregano',
          '1 tsp fresh thyme',
          'Salt and black pepper to taste'
        ],
        instructions: [
          'In a bowl, mix olive oil, lemon juice, lemon zest, garlic, oregano, thyme, salt, and pepper.',
          'Marinate the chicken breasts in the mixture for at least 30 minutes.',
          'Heat a skillet over medium-high heat with a splash of olive oil.',
          'Cook chicken for 6-7 minutes per side until golden brown and internal temperature reaches 165°F (74°C).',
          'Garnish with fresh parsley and serve warm with roasted vegetables.'
        ],
        imageUrl: 'https://images.unsplash.com/photo-1532550907401-a500c9a57435?w=500&q=80',
        prepTime: '15 mins',
        cookTime: '20 mins',
      ),
      SuggestedRecipe(
        id: 's2',
        title: 'Spring Asparagus & Pea Risotto',
        category: 'Seasonal',
        description: 'Vibrant spring risotto cooked with fresh asparagus spears, sweet green peas, and Parmesan.',
        ingredients: [
          '1.5 cups Arborio rice',
          '4 cups vegetable broth (warm)',
          '1 bunch fresh asparagus (trimmed and chopped)',
          '1 cup green peas',
          '1 small yellow onion (finely diced)',
          '1/2 cup dry white wine',
          '1/2 cup grated Parmesan cheese',
          '2 tbsp butter'
        ],
        instructions: [
          'Sauté onion in butter over medium heat until translucent.',
          'Add Arborio rice and toast for 2 minutes.',
          'Pour in white wine and stir until completely absorbed.',
          'Add warm vegetable broth one ladle at a time, stirring constantly until absorbed before adding more.',
          'Stir in chopped asparagus and peas during the last 5 minutes of cooking.',
          'Remove from heat, stir in Parmesan cheese, season with salt and pepper, and serve immediately.'
        ],
        imageUrl: 'https://images.unsplash.com/photo-1633964913295-ceb43826e7c9?w=500&q=80',
        prepTime: '15 mins',
        cookTime: '25 mins',
      ),
      SuggestedRecipe(
        id: 's3',
        title: 'Autumn Roasted Pumpkin Soup',
        category: 'Seasonal',
        description: 'Rich and velvety seasonal pumpkin soup spiced with nutmeg, ginger, and coconut cream.',
        ingredients: [
          '1 kg pumpkin (peeled and diced)',
          '1 onion (chopped)',
          '2 cloves garlic',
          '3 cups vegetable stock',
          '1/2 cup coconut cream',
          '1/2 tsp nutmeg',
          '1/2 tsp fresh ginger (grated)',
          'Olive oil, salt, and pepper'
        ],
        instructions: [
          'Toss pumpkin cubes with olive oil, salt, and pepper. Roast at 200°C (400°F) for 25 minutes until tender.',
          'In a pot, sauté onion and garlic in olive oil until soft.',
          'Add roasted pumpkin, ginger, nutmeg, and vegetable stock. Simmer for 10 minutes.',
          'Blend with an immersion blender until smooth.',
          'Stir in coconut cream, adjust seasoning, and serve with toasted pumpkin seeds.'
        ],
        imageUrl: 'https://images.unsplash.com/photo-1547592166-23ac45744acd?w=500&q=80',
        prepTime: '20 mins',
        cookTime: '35 mins',
      ),
      SuggestedRecipe(
        id: 's4',
        title: 'Garlic Butter Shrimp Pan',
        category: 'Quick & Easy',
        description: 'Succulent shrimp pan-seared in garlic butter, finished with lemon and parsley in under 15 minutes.',
        ingredients: [
          '500g large shrimp (peeled and deveined)',
          '4 tbsp butter',
          '5 cloves garlic (minced)',
          '1 tbsp fresh lemon juice',
          '2 tbsp fresh parsley (chopped)',
          '1/4 tsp red pepper flakes'
        ],
        instructions: [
          'Melt 2 tbsp butter in a large skillet over medium-high heat.',
          'Add shrimp in a single layer, season with salt and pepper, and cook for 1-2 minutes per side until pink.',
          'Add remaining butter, garlic, and red pepper flakes. Sauté for 1 minute until fragrant.',
          'Remove from heat, drizzle with fresh lemon juice, sprinkle with parsley, and serve immediately.'
        ],
        imageUrl: 'https://images.unsplash.com/photo-1565680018434-b513d5e5fd47?w=500&q=80',
        prepTime: '10 mins',
        cookTime: '5 mins',
      ),
    ];
  }
}
