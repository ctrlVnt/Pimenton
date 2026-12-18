import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import '../models/recipe.dart';
import '../models/recipe_book.dart';
import 'storage_service.dart';

class MealieSyncResult {
  final int uploaded;
  final int downloaded;
  final String? errorLog;

  bool get hasError => errorLog != null && errorLog!.trim().isNotEmpty;

  MealieSyncResult({
    required this.uploaded,
    required this.downloaded,
    this.errorLog,
  });
}

class MealieService {
  static const _uuid = Uuid();

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static String _cleanBaseUrl(String serverUrl) {
    var cleanBase = serverUrl.trim();
    if (!cleanBase.startsWith('http://') && !cleanBase.startsWith('https://')) {
      cleanBase = 'http://$cleanBase';
    }
    if (cleanBase.endsWith('/')) {
      cleanBase = cleanBase.substring(0, cleanBase.length - 1);
    }
    return cleanBase;
  }

  static Map<String, String> _headers(String? apiToken, {bool json = false}) {
    final headers = <String, String>{'Accept': 'application/json'};
    if (json) headers['Content-Type'] = 'application/json';
    if (apiToken != null && apiToken.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${apiToken.trim()}';
    }
    return headers;
  }

  /// Checks whether the Mealie server is reachable and responding.
  static Future<bool> isMealieOnline(String serverUrl) async {
    try {
      final cleanBase = _cleanBaseUrl(serverUrl);
      if (cleanBase.isEmpty) return false;
      final response = await http
          .get(Uri.parse('$cleanBase/api/about'), headers: _headers(null))
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Approximates the slug Mealie generates from a recipe name.
  static String _slugify(String title) {
    const accents = {
      'à': 'a', 'á': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
      'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
      'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i',
      'ò': 'o', 'ó': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
      'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
      'ñ': 'n', 'ç': 'c',
    };
    final buffer = StringBuffer();
    for (final ch in title.toLowerCase().split('')) {
      buffer.write(accents[ch] ?? ch);
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
  }

  // ---------------------------------------------------------------------------
  // Import: Mealie -> Pimenton
  // ---------------------------------------------------------------------------

  /// Parses a Mealie JSON object into a Pimenton [Recipe] instance.
  static Recipe parseMealieJson(Map<String, dynamic> json, String targetBookId, {String baseUrl = ''}) {
    final title = json['name'] ?? json['title'] ?? 'Mealie Recipe';
    final description = json['description'] ?? json['summary'] ?? '';

    // Servings / Yield
    String servingsStr = '';
    if (json['recipeYield'] != null) {
      servingsStr = json['recipeYield'].toString();
    } else if (json['servings'] != null) {
      servingsStr = json['servings'].toString();
    } else if (json['yield'] != null) {
      servingsStr = json['yield'].toString();
    }

    // Ingredients
    final List<String> ingredients = [];
    final rawIngredients = json['recipeIngredient'] ?? json['ingredients'];
    if (rawIngredients is List) {
      for (var item in rawIngredients) {
        if (item is String && item.trim().isNotEmpty) {
          ingredients.add(item.trim());
        } else if (item is Map<String, dynamic>) {
          final text = item['originalText'] ?? item['note'] ?? item['display'] ?? item['title'];
          if (text != null && text.toString().trim().isNotEmpty) {
            ingredients.add(text.toString().trim());
          } else {
            final qty = item['quantity'] != null ? '${item['quantity']} ' : '';
            final unit = item['unit'] is Map ? (item['unit']['name'] ?? '') : (item['unit'] ?? '');
            final food = item['food'] is Map ? (item['food']['name'] ?? '') : (item['food'] ?? '');
            final combined = '$qty$unit $food'.trim();
            if (combined.isNotEmpty) ingredients.add(combined);
          }
        }
      }
    } else if (rawIngredients is String) {
      ingredients.addAll(
        rawIngredients.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty),
      );
    }

    // Instructions
    final List<String> instructions = [];
    final rawInstructions = json['recipeInstructions'] ?? json['instructions'] ?? json['directions'];
    if (rawInstructions is List) {
      for (var item in rawInstructions) {
        if (item is String && item.trim().isNotEmpty) {
          instructions.add(item.trim());
        } else if (item is Map<String, dynamic>) {
          final text = item['text'] ?? item['title'] ?? item['step'];
          if (text != null && text.toString().trim().isNotEmpty) {
            instructions.add(text.toString().trim());
          }
        }
      }
    } else if (rawInstructions is String) {
      instructions.addAll(
        rawInstructions.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty),
      );
    }

    // Times
    final prepTime = _formatTime(json['prepTime']?.toString() ?? '');
    final cookTime = _formatTime(json['cookTime']?.toString() ?? '');

    // Image URL
    String imageUrl = json['image']?.toString() ?? json['imageUrl']?.toString() ?? json['image_url']?.toString() ?? '';
    if (imageUrl.isNotEmpty && !imageUrl.startsWith('http') && baseUrl.isNotEmpty) {
      final cleanBase = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
      final cleanImg = imageUrl.startsWith('/') ? imageUrl : '/$imageUrl';
      imageUrl = '$cleanBase$cleanImg';
    }

    // Source URL
    final sourceUrl = json['orgURL']?.toString() ?? json['sourceUrl']?.toString() ?? json['url']?.toString() ?? '';

    return Recipe(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      bookId: targetBookId,
      title: title.toString().trim(),
      description: description.toString().trim(),
      ingredients: ingredients,
      instructions: instructions,
      prepTime: prepTime,
      cookTime: cookTime,
      servings: servingsStr.trim(),
      imageUrl: imageUrl,
      sourceUrl: sourceUrl,
    );
  }

  /// Format ISO-8601 duration string (e.g. PT15M, PT1H30M) or return string as-is.
  static String _formatTime(String raw) {
    if (raw.isEmpty) return '';
    if (raw.startsWith('P') || raw.startsWith('PT')) {
      final duration = _parseIsoDuration(raw);
      if (duration != null) {
        final hours = duration.inHours;
        final mins = duration.inMinutes.remainder(60);
        if (hours > 0 && mins > 0) return '${hours}h ${mins}m';
        if (hours > 0) return '${hours}h';
        if (mins > 0) return '${mins}m';
      }
    }
    return raw;
  }

  static Duration? _parseIsoDuration(String iso) {
    try {
      final match = RegExp(r'PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?').firstMatch(iso);
      if (match != null) {
        final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
        final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
        final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
        return Duration(hours: hours, minutes: minutes, seconds: seconds);
      }
    } catch (_) {}
    return null;
  }

  /// Fetches a recipe by slug or ID from a self-hosted Mealie API endpoint.
  static Future<Recipe?> fetchFromMealieUrl({
    required String serverUrl,
    required String recipeSlugOrId,
    String? apiToken,
    required String targetBookId,
  }) async {
    try {
      final cleanBase = _cleanBaseUrl(serverUrl);

      // Handle if recipeSlugOrId is a full Mealie URL like https://mealie.local/g/group/r/recipe-slug
      String slug = recipeSlugOrId.trim();
      if (slug.contains('/r/')) {
        slug = slug.split('/r/').last.split('?').first.split('#').first;
      } else if (slug.contains('/recipes/')) {
        slug = slug.split('/recipes/').last.split('?').first.split('#').first;
      }

      final endpoint = Uri.parse('$cleanBase/api/recipes/$slug');
      final response = await http
          .get(endpoint, headers: _headers(apiToken))
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200) {
        final map = jsonDecode(utf8.decode(response.bodyBytes));
        if (map is Map<String, dynamic>) {
          return parseMealieJson(map, targetBookId, baseUrl: cleanBase);
        }
      }
    } catch (e) {
      print('Error fetching from Mealie API: $e');
    }
    return null;
  }

  /// Fetches all recipes from a self-hosted Mealie server.
  static Future<List<Recipe>> fetchAllFromMealieServer({
    required String serverUrl,
    String? apiToken,
    required String targetBookId,
  }) async {
    final List<Recipe> recipes = [];
    try {
      final cleanBase = _cleanBaseUrl(serverUrl);

      final endpoint = Uri.parse('$cleanBase/api/recipes?perPage=100');
      final response = await http
          .get(endpoint, headers: _headers(apiToken))
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        List items = [];
        if (data is List) {
          items = data;
        } else if (data is Map && data['items'] is List) {
          items = data['items'];
        }

        for (var item in items) {
          if (item is Map<String, dynamic>) {
            final slug = item['slug'] ?? item['id'];
            if (slug != null) {
              final fullRecipe = await fetchFromMealieUrl(
                serverUrl: cleanBase,
                recipeSlugOrId: slug.toString(),
                apiToken: apiToken,
                targetBookId: targetBookId,
              );
              if (fullRecipe != null) {
                recipes.add(fullRecipe);
              } else {
                recipes.add(parseMealieJson(item, targetBookId, baseUrl: cleanBase));
              }
            }
          }
        }
      } else {
        print('Mealie list failed: ${response.statusCode} - ${response.body}');
      }
    } catch (e) {
      print('Error fetching recipes from Mealie server: $e');
    }
    return recipes;
  }

  // ---------------------------------------------------------------------------
  // Export: Pimenton -> Mealie
  // ---------------------------------------------------------------------------

  /// Exports a single Pimenton [Recipe] to a self-hosted Mealie server.
  ///
  /// Flow: (reuse existing slug or POST name) -> GET template -> PUT full recipe.
  static Future<bool> exportRecipeToMealie({
    required Recipe recipe,
    required String serverUrl,
    String? apiToken,
  }) async {
    try {
      final cleanBase = _cleanBaseUrl(serverUrl);
      final headers = _headers(apiToken, json: true);

      // 1. If a recipe with the same slug already exists, update it instead of
      //    creating a duplicate.
      String? slug;
      final guessedSlug = _slugify(recipe.title);
      if (guessedSlug.isNotEmpty) {
        final existing = await http
            .get(Uri.parse('$cleanBase/api/recipes/${Uri.encodeComponent(guessedSlug)}'),
            headers: headers)
            .timeout(const Duration(seconds: 8));
        if (existing.statusCode == 200) {
          slug = guessedSlug;
        }
      }

      // 2. Otherwise create it (POST with name only -> returns the slug)
      if (slug == null) {
        final createResponse = await http
            .post(
          Uri.parse('$cleanBase/api/recipes'),
          headers: headers,
          body: jsonEncode({'name': recipe.title}),
        )
            .timeout(const Duration(seconds: 8));

        if (createResponse.statusCode != 200 && createResponse.statusCode != 201) {
          print('Mealie POST failed: ${createResponse.statusCode} - ${createResponse.body}');
          return false;
        }

        String created = createResponse.body.trim();
        try {
          final decoded = jsonDecode(createResponse.body);
          if (decoded is String) {
            created = decoded;
          } else if (decoded is Map && decoded['slug'] != null) {
            created = decoded['slug'].toString();
          }
        } catch (_) {}
        slug = created.replaceAll('"', '').trim();
      }

      final encodedSlug = Uri.encodeComponent(slug);

      // 3. GET the recipe generated by Mealie (used as template for the PUT)
      final getResponse = await http
          .get(Uri.parse('$cleanBase/api/recipes/$encodedSlug'), headers: headers)
          .timeout(const Duration(seconds: 8));

      if (getResponse.statusCode != 200) {
        print('Mealie GET failed: ${getResponse.statusCode} - ${getResponse.body}');
        return false;
      }

      final Map<String, dynamic> mealieData =
      jsonDecode(utf8.decode(getResponse.bodyBytes)) as Map<String, dynamic>;

      // 4. Populate fields
      mealieData['name'] = recipe.title;
      mealieData['description'] = recipe.description;
      mealieData['recipeYield'] = recipe.servings;
      mealieData['prepTime'] = recipe.prepTime;
      mealieData['cookTime'] = recipe.cookTime;
      mealieData['orgURL'] = recipe.sourceUrl;

      // Ingredients as free text
      mealieData['recipeIngredient'] = [
        for (final ing in recipe.ingredients)
          {
            'referenceId': _uuid.v4(),
            'quantity': 0,
            'unit': null,
            'food': null,
            'note': ing,
            'display': ing,
            'originalText': ing,
            'title': null,
            'disableAmount': true,
          }
      ];

      // Instructions
      mealieData['recipeInstructions'] = [
        for (final step in recipe.instructions)
          {
            'id': _uuid.v4(),
            'title': '',
            'summary': '',
            'text': step,
            'ingredientReferences': [],
          }
      ];

      final updateEndpoint = Uri.parse('$cleanBase/api/recipes/$encodedSlug');
      final updateBody = jsonEncode(mealieData);

      // 5. PUT (fallback to PATCH), logging errors so they are visible
      final putResponse = await http
          .put(updateEndpoint, headers: headers, body: updateBody)
          .timeout(const Duration(seconds: 10));

      if (putResponse.statusCode == 200 || putResponse.statusCode == 201) {
        return true;
      }
      print('Mealie PUT failed: ${putResponse.statusCode} - ${putResponse.body}');

      final patchResponse = await http
          .patch(updateEndpoint, headers: headers, body: updateBody)
          .timeout(const Duration(seconds: 10));

      if (patchResponse.statusCode == 200 || patchResponse.statusCode == 201) {
        return true;
      }
      print('Mealie PATCH failed: ${patchResponse.statusCode} - ${patchResponse.body}');
      return false;
    } catch (e) {
      print('Error exporting recipe to Mealie: $e');
    }
    return false;
  }

  /// Exports a list of recipes to a self-hosted Mealie server.
  static Future<int> exportBookToMealie({
    required List<Recipe> recipes,
    required String serverUrl,
    String? apiToken,
  }) async {
    int count = 0;
    for (final recipe in recipes) {
      final success = await exportRecipeToMealie(
        recipe: recipe,
        serverUrl: serverUrl,
        apiToken: apiToken,
      );
      if (success) count++;
    }
    return count;
  }

  /// Deletes a recipe from the Mealie server via DELETE /api/recipes/{slug}.
  static Future<bool> deleteRecipeFromMealie({
    required Recipe recipe,
    required String serverUrl,
    String? apiToken,
  }) async {
    try {
      final cleanBase = _cleanBaseUrl(serverUrl);
      final slug = Uri.encodeComponent(_slugify(recipe.title));

      final endpoint = Uri.parse('$cleanBase/api/recipes/$slug');
      final response = await http
          .delete(endpoint, headers: _headers(apiToken))
          .timeout(const Duration(seconds: 8));

      if (response.statusCode == 200 || response.statusCode == 204) {
        return true;
      }
      print('Mealie DELETE failed: ${response.statusCode} - ${response.body}');
    } catch (e) {
      print('Error deleting recipe from Mealie: $e');
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------------

  /// Performs sync with Mealie for the Mealie book:
  /// 1. Creates/ensures a "Mealie" RecipeBook exists in Pimenton.
  /// 2. Uploads recipes from the "Mealie" book to Mealie server.
  /// 3. Downloads all recipes from Mealie server into the "Mealie" RecipeBook in Pimenton.
  static Future<MealieSyncResult> syncWithMealieServer({
    required String serverUrl,
    String? apiToken,
  }) async {
    int uploadedCount = 0;
    int downloadedCount = 0;
    final StringBuffer logBuffer = StringBuffer();

    if (serverUrl.trim().isEmpty) {
      return MealieSyncResult(
        uploaded: 0,
        downloaded: 0,
        errorLog: 'No Mealie Server URL specified. Please set your server address in Settings.',
      );
    }

    try {
      // 1. Get or create "Mealie" cookbook
      final books = await StorageService.instance.getBooks();
      RecipeBook mealieBook = books.firstWhere(
        (b) => b.id == 'mealie_book' || b.name.toLowerCase() == 'mealie',
        orElse: () => RecipeBook(
          id: 'mealie_book',
          name: 'Mealie',
          description: 'Synced with self-hosted Mealie server',
        ),
      );

      await StorageService.instance.saveBook(mealieBook);

      // 2. Upload recipes ONLY from the Mealie book to Mealie server
      final mealieBookRecipes = await StorageService.instance.getRecipesForBook(mealieBook.id);
      for (final recipe in mealieBookRecipes) {
        try {
          final success = await exportRecipeToMealie(
            recipe: recipe,
            serverUrl: serverUrl,
            apiToken: apiToken,
          );
          if (success) {
            uploadedCount++;
          } else {
            logBuffer.writeln('• Failed to upload "${recipe.title}" to Mealie.');
          }
        } catch (e) {
          logBuffer.writeln('• Error uploading "${recipe.title}": $e');
        }
      }

      // 3. Download all recipes from Mealie into Mealie book
      try {
        final mealieRecipes = await fetchAllFromMealieServer(
          serverUrl: serverUrl,
          apiToken: apiToken,
          targetBookId: mealieBook.id,
        );

        for (final r in mealieRecipes) {
          await StorageService.instance.saveRecipe(r, uploadToMealie: false);
          downloadedCount++;
        }
      } catch (e) {
        logBuffer.writeln('• Error fetching recipes from Mealie: $e');
      }

      final errorText = logBuffer.toString().trim();
      return MealieSyncResult(
        uploaded: uploadedCount,
        downloaded: downloadedCount,
        errorLog: errorText.isNotEmpty ? errorText : null,
      );
    } catch (e, stack) {
      return MealieSyncResult(
        uploaded: uploadedCount,
        downloaded: downloadedCount,
        errorLog: 'Critical Sync Error: $e\n$stack',
      );
    }
  }
}