import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/recipe.dart';
import '../models/recipe_book.dart';
import 'mealie_service.dart';

class StorageService {
  static const String _booksKey = 'recipe_books_key';
  static const String _recipesKey = 'recipes_key';
  static const String _themeModeKey = 'theme_mode_key';
  static const String _mealieServerUrlKey = 'mealie_server_url_key';
  static const String _mealieApiTokenKey = 'mealie_api_token_key';
  static const String _mealieBannerDismissedKey = 'mealie_banner_dismissed_key';

  static final StorageService instance = StorageService._internal();
  StorageService._internal();

  Future<bool> isMealieBannerDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_mealieBannerDismissedKey) ?? false;
  }

  Future<void> setMealieBannerDismissed(bool dismissed) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_mealieBannerDismissedKey, dismissed);
  }

  Future<String> getMealieServerUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_mealieServerUrlKey) ?? '';
  }

  Future<void> saveMealieServerUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mealieServerUrlKey, url.trim());
  }

  Future<String> getMealieApiToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_mealieApiTokenKey) ?? '';
  }

  Future<void> saveMealieApiToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mealieApiTokenKey, token.trim());
  }

  Future<ThemeMode> getThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    final String? value = prefs.getString(_themeModeKey);
    if (value == 'light') return ThemeMode.light;
    if (value == 'dark') return ThemeMode.dark;
    return ThemeMode.system;
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_themeModeKey, mode.name);
  }

  Future<List<RecipeBook>> getBooks() async {
    final prefs = await SharedPreferences.getInstance();
    final String? data = prefs.getString(_booksKey);
    if (data == null) {
      final defaultBook = RecipeBook(
        id: 'default',
        name: 'My Favorites',
        description: 'Default collection of favorite recipes',
      );
      await saveBooks([defaultBook]);
      return [defaultBook];
    }
    final List<dynamic> list = jsonDecode(data);
    return list.map((e) => RecipeBook.fromJson(e)).toList();
  }

  Future<void> saveBooks(List<RecipeBook> books) async {
    final prefs = await SharedPreferences.getInstance();
    final String data = jsonEncode(books.map((e) => e.toJson()).toList());
    await prefs.setString(_booksKey, data);
  }

  Future<void> saveBook(RecipeBook book) async {
    final books = await getBooks();
    final index = books.indexWhere((b) => b.id == book.id);
    if (index >= 0) {
      books[index] = book;
    } else {
      books.add(book);
    }
    await saveBooks(books);
  }

  Future<void> deleteBook(String bookId) async {
    final books = await getBooks();
    books.removeWhere((b) => b.id == bookId);
    await saveBooks(books);

    // Also remove recipes in this book
    final recipes = await getRecipes();
    recipes.removeWhere((r) => r.bookId == bookId);
    await saveRecipes(recipes);
  }

  Future<List<Recipe>> getRecipes() async {
    final prefs = await SharedPreferences.getInstance();
    final String? data = prefs.getString(_recipesKey);
    if (data == null) return [];
    final List<dynamic> list = jsonDecode(data);
    return list.map((e) => Recipe.fromJson(e)).toList();
  }

  Future<List<Recipe>> getRecipesForBook(String bookId) async {
    final recipes = await getRecipes();
    return recipes.where((r) => r.bookId == bookId).toList();
  }

  Future<void> saveRecipes(List<Recipe> recipes) async {
    final prefs = await SharedPreferences.getInstance();
    final String data = jsonEncode(recipes.map((e) => e.toJson()).toList());
    await prefs.setString(_recipesKey, data);
  }

  Future<void> saveRecipe(Recipe recipe, {bool uploadToMealie = true}) async {
    final recipes = await getRecipes();
    final index = recipes.indexWhere((r) => r.id == recipe.id);
    if (index >= 0) {
      recipes[index] = recipe;
    } else {
      recipes.add(recipe);
    }
    await saveRecipes(recipes);

    if (uploadToMealie) {
      _tryUploadToMealie(recipe);
    }
  }

  void _tryUploadToMealie(Recipe recipe) async {
    // ONLY auto-upload if the recipe belongs to the Mealie book
    if (recipe.bookId != 'mealie_book') return;
    try {
      final url = await getMealieServerUrl();
      if (url.isNotEmpty) {
        final token = await getMealieApiToken();
        await MealieService.exportRecipeToMealie(
          recipe: recipe,
          serverUrl: url,
          apiToken: token,
        );
      }
    } catch (_) {}
  }

  Future<void> deleteRecipe(String recipeId, {bool deleteFromServer = false}) async {
    final recipes = await getRecipes();
    final index = recipes.indexWhere((r) => r.id == recipeId);
    if (index >= 0) {
      final recipeToDelete = recipes[index];
      recipes.removeAt(index);
      await saveRecipes(recipes);

      if (recipeToDelete.bookId == 'mealie_book' && deleteFromServer) {
        _tryDeleteFromMealie(recipeToDelete);
      }
    }
  }

  void _tryDeleteFromMealie(Recipe recipe) async {
    if (recipe.bookId != 'mealie_book') return;
    try {
      final url = await getMealieServerUrl();
      if (url.isNotEmpty) {
        final token = await getMealieApiToken();
        await MealieService.deleteRecipeFromMealie(
          recipe: recipe,
          serverUrl: url,
          apiToken: token,
        );
      }
    } catch (_) {}
  }
}
