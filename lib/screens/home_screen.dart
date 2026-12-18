import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../models/recipe.dart';
import '../models/recipe_book.dart';
import '../services/recipe_parser_service.dart';
import '../services/sharing_service.dart';
import '../services/storage_service.dart';
import '../services/suggested_recipes_service.dart';
import 'book_detail_screen.dart';
import 'recipe_detail_screen.dart';
import 'recipe_edit_screen.dart';
import 'settings_screen.dart';
import 'web_import_screen.dart';
import 'package:google_fonts/google_fonts.dart';

/// Maximum width of the whole page content on large screens.
const double _kMaxContentWidth = 1100;

/// Maximum width of the banner cards (Mealie, No Waste Kitchen).
const double _kMaxBannerWidth = 640;

/// Maximum width of a recipe book card in the grid.
const double _kMaxBookCardWidth = 280;

/// Fixed height of a recipe book card in the grid.
const double _kBookCardHeight = 190;

class HomeScreen extends StatefulWidget {
  const HomeScreen({Key? key}) : super(key: key);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _platform = MethodChannel('com.example.pimenton/share');

  List<RecipeBook> _books = [];
  bool _isLoading = true;

  List<SuggestedRecipe> _suggestedRecipes = [];
  bool _isSuggestedLoading = true;
  String _selectedSuggestedCategory = 'All';
  bool _showMealieBanner = false;

  @override
  void initState() {
    super.initState();
    _checkMealieBannerStatus();
    _loadBooks();
    _loadSuggestedRecipes();
    _initShareIntentHandler();
  }

  Future<void> _checkMealieBannerStatus() async {
    final isDismissed = await StorageService.instance.isMealieBannerDismissed();
    final mealieUrl = await StorageService.instance.getMealieServerUrl();
    if (!mounted) return;
    setState(() {
      _showMealieBanner = !isDismissed && mealieUrl.isEmpty;
    });
  }

  void _dismissMealieBanner() {
    setState(() {
      _showMealieBanner = false;
    });
    StorageService.instance.setMealieBannerDismissed(true);
  }

  Future<void> _loadSuggestedRecipes([String category = 'All']) async {
    setState(() {
      _isSuggestedLoading = true;
      _selectedSuggestedCategory = category;
    });
    final suggestions =
    await SuggestedRecipesService.fetchSuggestedRecipes(categoryFilter: category);
    if (!mounted) return;
    setState(() {
      _suggestedRecipes = suggestions;
      _isSuggestedLoading = false;
    });
  }

  void _initShareIntentHandler() {
    _platform.setMethodCallHandler(_handleNativeMethodCall);
    _checkSharedText();
  }

  Future<void> _handleNativeMethodCall(MethodCall call) async {
    if (call.method == 'onSharedTextReceived') {
      final String? text = call.arguments as String?;
      if (text != null && text.isNotEmpty) {
        _processSharedText(text);
      }
    }
  }

  Future<void> _checkSharedText() async {
    try {
      final String? text = await _platform.invokeMethod('getSharedText');
      if (text != null && text.isNotEmpty) {
        _processSharedText(text);
      }
    } on PlatformException catch (e) {
      debugPrint("Failed to get shared text: ${e.message}");
    }
  }

  void _processSharedText(String text) {
    final regExp = RegExp(r'https?://[^\s]+');
    final match = regExp.firstMatch(text);
    final url = match?.group(0) ?? text.trim();

    if (url.isEmpty) return;

    _showBookSelectionDialog(url);
  }

  void _showBookSelectionDialog(String url) async {
    final books = await StorageService.instance.getBooks();
    if (books.isEmpty) return;

    String selectedBookId = books.first.id;
    bool isImporting = false;

    if (!mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            return AlertDialog(
              title: const Text('Import Shared Recipe'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Shared URL:',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    url,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Colors.blue),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Select Recipe Book:',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: selectedBookId,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                    items: books.map((b) {
                      return DropdownMenuItem(
                        value: b.id,
                        child: Text(b.name),
                      );
                    }).toList(),
                    onChanged: isImporting
                        ? null
                        : (val) {
                      if (val != null) {
                        setDialogState(() {
                          selectedBookId = val;
                        });
                      }
                    },
                  ),
                  if (isImporting) ...[
                    const SizedBox(height: 20),
                    const Center(
                      child: Column(
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 8),
                          Text('Scraping recipe...'),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              actions: isImporting
                  ? []
                  : [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    setDialogState(() {
                      isImporting = true;
                    });

                    final recipe = await RecipeParserService.fetchAndParseUrl(url, selectedBookId);

                    if (!mounted) return;
                    Navigator.pop(dialogCtx);

                    if (recipe != null) {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => RecipeEditScreen(
                            bookId: selectedBookId,
                            initialRecipe: recipe,
                          ),
                        ),
                      );
                      _loadBooks();
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not automatically scrape recipe. Opening web import...'),
                        ),
                      );
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => WebImportScreen(
                            bookId: selectedBookId,
                            initialUrl: url,
                          ),
                        ),
                      );
                      _loadBooks();
                    }
                  },
                  child: const Text('Import Recipe'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _loadBooks() async {
    setState(() {
      _isLoading = true;
    });
    final books = await StorageService.instance.getBooks();
    // Keep the Mealie book (id == 'mealie_book') always in first position.
    books.sort((a, b) {
      final aIsMealie = a.id == 'mealie_book';
      final bIsMealie = b.id == 'mealie_book';
      if (aIsMealie != bIsMealie) return aIsMealie ? -1 : 1;
      return 0;
    });
    setState(() {
      _books = books;
      _isLoading = false;
    });
  }

  void _showCreateBookDialog() {
    final titleController = TextEditingController();
    final descController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create New Recipe Book'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(
                labelText: 'Book Name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: descController,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final name = titleController.text.trim();
              if (name.isNotEmpty) {
                final newBook = RecipeBook(
                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                  name: name,
                  description: descController.text.trim(),
                );
                await StorageService.instance.saveBook(newBook);
                if (mounted) Navigator.pop(ctx);
                _loadBooks();
              }
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _deleteBook(RecipeBook book) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Recipe Book'),
        content: Text('Are you sure you want to delete "${book.name}" and all its recipes?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await StorageService.instance.deleteBook(book.id);
      _loadBooks();
    }
  }

  void _showNoWasteDialog() {
    final ingredientController = TextEditingController();
    String selectedBookId = 'all';
    List<_RecipeSearchResult> matchingResults = [];
    bool hasSearched = false;
    bool isSearching = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.eco, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  const Text('No Waste Kitchen'),
                ],
              ),
              content: SizedBox(
                // 85% of the screen on phones, never wider than 480 on desktop.
                width: (MediaQuery.of(context).size.width * 0.85).clamp(0.0, 480.0),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Select Recipe Book:',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        initialValue: selectedBookId,
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          border: OutlineInputBorder(),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text('All Recipe Books'),
                          ),
                          ..._books.map((b) => DropdownMenuItem(
                            value: b.id,
                            child: Text(b.name),
                          )),
                        ],
                        onChanged: isSearching
                            ? null
                            : (val) {
                          if (val != null) {
                            setStateDialog(() {
                              selectedBookId = val;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Enter ingredients (separated by commas):',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: ingredientController,
                        enabled: !isSearching,
                        decoration: const InputDecoration(
                          labelText: 'e.g., tomatoes, garlic, basil',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.tonal(
                          onPressed: isSearching
                              ? null
                              : () async {
                            final input = ingredientController.text.trim();
                            if (input.isEmpty) return;

                            setStateDialog(() {
                              isSearching = true;
                            });

                            List<String> queryTerms = input
                                .split(RegExp(r'[,;\n]'))
                                .map((e) => e.trim().toLowerCase())
                                .where((e) => e.isNotEmpty)
                                .toList();
                            if (queryTerms.length == 1 && queryTerms.first.contains(' ')) {
                              queryTerms = queryTerms.first
                                  .split(RegExp(r'\s+'))
                                  .map((e) => e.trim().toLowerCase())
                                  .where((e) => e.isNotEmpty)
                                  .toList();
                            }

                            final allRecipes = await StorageService.instance.getRecipes();
                            final allBooks = await StorageService.instance.getBooks();
                            final bookMap = {for (var b in allBooks) b.id: b.name};

                            final targetRecipes = selectedBookId == 'all'
                                ? allRecipes
                                : allRecipes.where((r) => r.bookId == selectedBookId).toList();

                            final results = <_RecipeSearchResult>[];

                            for (final recipe in targetRecipes) {
                              final ingredientsText = recipe.ingredients.join(' ').toLowerCase();
                              final titleText = recipe.title.toLowerCase();
                              final descText = recipe.description.toLowerCase();
                              final instText = recipe.instructions.join(' ').toLowerCase();

                              final matchedIngredients = queryTerms
                                  .where((t) => ingredientsText.contains(t))
                                  .toList();
                              final matchedOther = queryTerms
                                  .where((t) =>
                              !matchedIngredients.contains(t) &&
                                  (titleText.contains(t) ||
                                      descText.contains(t) ||
                                      instText.contains(t)))
                                  .toList();

                              final allMatches = [...matchedIngredients, ...matchedOther];

                              if (allMatches.isNotEmpty) {
                                results.add(_RecipeSearchResult(
                                  recipe: recipe,
                                  bookName: bookMap[recipe.bookId] ?? 'Unknown Book',
                                  matchedTerms: allMatches,
                                  ingredientMatchCount: matchedIngredients.length,
                                ));
                              }
                            }

                            results.sort((a, b) {
                              final compIng = b.ingredientMatchCount.compareTo(a.ingredientMatchCount);
                              if (compIng != 0) return compIng;
                              return b.matchedTerms.length.compareTo(a.matchedTerms.length);
                            });

                            setStateDialog(() {
                              matchingResults = results;
                              hasSearched = true;
                              isSearching = false;
                            });
                          },
                          child: isSearching
                              ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                              : const Text('Find Recipes'),
                        ),
                      ),
                      if (hasSearched) ...[
                        const SizedBox(height: 16),
                        Text(
                          'Matching Recipes (${matchingResults.length}):',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 200,
                          child: matchingResults.isEmpty
                              ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16.0),
                              child: Text(
                                'No recipes found matching your ingredients.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                              : ListView.builder(
                            itemCount: matchingResults.length,
                            itemBuilder: (context, index) {
                              final res = matchingResults[index];
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                dense: true,
                                leading: CircleAvatar(
                                  radius: 16,
                                  backgroundColor:
                                  Theme.of(context).colorScheme.primaryContainer,
                                  child: Icon(
                                    Icons.menu_book,
                                    size: 16,
                                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                                  ),
                                ),
                                title: Text(
                                  res.recipe.title,
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                  'Book: ${res.bookName}\nMatches: ${res.matchedTerms.join(', ')}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                isThreeLine: true,
                                trailing: const Icon(Icons.chevron_right, size: 18),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) =>
                                          RecipeDetailScreen(recipe: res.recipe),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _saveSuggestedRecipeToBook(SuggestedRecipe suggested) async {
    final books = await StorageService.instance.getBooks();
    if (books.isEmpty) return;

    String targetBookId = books.first.id;

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Save to Recipe Book'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Select a book to save "${suggested.title}":',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: targetBookId,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                    items: books.map((b) {
                      return DropdownMenuItem(
                        value: b.id,
                        child: Text(b.name),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() {
                          targetBookId = val;
                        });
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final recipe = suggested.toRecipe(targetBookId);
                    await StorageService.instance.saveRecipe(recipe);
                    if (!mounted) return;
                    Navigator.pop(dialogCtx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Saved "${suggested.title}" to book!'),
                      ),
                    );
                    _loadBooks();
                  },
                  child: const Text('Save Recipe'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showSuggestedRecipeDetail(SuggestedRecipe recipe) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      // On desktop the sheet stays a readable column instead of full width.
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.85,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (context, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.all(20),
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.grey[400],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                if (recipe.imageUrl.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: CachedNetworkImage(
                      imageUrl: recipe.imageUrl,
                      height: 200,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorWidget: (context, url, error) => Container(
                        height: 200,
                        color: Theme.of(context).colorScheme.surfaceContainerHighest,
                        child: const Icon(Icons.restaurant, size: 48),
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Chip(
                      label: Text(recipe.category),
                      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                      labelStyle: TextStyle(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    if (recipe.prepTime.isNotEmpty) ...[
                      const Icon(Icons.timer_outlined, size: 16),
                      const SizedBox(width: 4),
                      Text(recipe.prepTime, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  recipe.title,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (recipe.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    recipe.description,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  'Ingredients',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                ...recipe.ingredients.map(
                      (ing) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                        Expanded(child: Text(ing)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'Instructions',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                ...recipe.instructions.asMap().entries.map(
                      (entry) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${entry.key + 1}. ',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        Expanded(child: Text(entry.value)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.bookmark_add),
                    label: const Text('Save to Recipe Book'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _saveSuggestedRecipeToBook(recipe);
                    },
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Pimenton',
          style: GoogleFonts.playfairDisplay(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.5,
            color: Colors.white, // viene sostituito dal gradiente
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => const SettingsScreen(),
                ),
              );
              _loadBooks();
            },
          ),
        ],
      ),
      // The scroll view fills the window (so the scrollbar stays at the edge),
      // while the content inside is centered with a maximum width.
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 80),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _kMaxContentWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_showMealieBanner)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: _kMaxBannerWidth),
                        child: Card(
                          elevation: 0,
                          color: Theme.of(context).colorScheme.tertiaryContainer.withOpacity(0.5),
                          child: Padding(
                            padding: const EdgeInsets.all(12.0),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: Theme.of(context).colorScheme.tertiary,
                                  child: Icon(
                                    Icons.dns,
                                    color: Theme.of(context).colorScheme.onTertiary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Connect to Mealie',
                                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Sync your recipes with your self-hosted Mealie server',
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => const SettingsScreen(),
                                      ),
                                    );
                                    _checkMealieBannerStatus();
                                    _loadBooks();
                                  },
                                  child: const Text('Connect'),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close, size: 18),
                                  onPressed: _dismissMealieBanner,
                                  tooltip: 'Dismiss',
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: _kMaxBannerWidth),
                      child: Card(
                        elevation: 0,
                        color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.5),
                        child: InkWell(
                          onTap: _showNoWasteDialog,
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(16.0),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: Theme.of(context).colorScheme.primary,
                                  child: Icon(
                                    Icons.eco,
                                    color: Theme.of(context).colorScheme.onPrimary,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'No Waste Kitchen',
                                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Find recipes based on ingredients you have',
                                        style: Theme.of(context).textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(Icons.chevron_right),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Suggested & Seasonal',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: ['All', 'Weekly Special', 'Seasonal', 'Quick & Easy'].map((cat) {
                      final isSelected = _selectedSuggestedCategory == cat;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8.0),
                        child: FilterChip(
                          selected: isSelected,
                          label: Text(cat),
                          onSelected: (_) => _loadSuggestedRecipes(cat),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 220,
                  child: _isSuggestedLoading
                      ? const Center(child: CircularProgressIndicator())
                      : _suggestedRecipes.isEmpty
                      ? const Center(child: Text('No suggested recipes available.'))
                      : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _suggestedRecipes.length,
                    itemBuilder: (context, index) {
                      final recipe = _suggestedRecipes[index];
                      return Container(
                        width: 170,
                        margin: const EdgeInsets.only(right: 12),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          elevation: 2,
                          child: InkWell(
                            onTap: () => _showSuggestedRecipeDetail(recipe),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: recipe.imageUrl.isNotEmpty
                                      ? CachedNetworkImage(
                                    imageUrl: recipe.imageUrl,
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                    errorWidget: (context, url, error) => Container(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .surfaceContainerHighest,
                                      child: const Icon(Icons.restaurant),
                                    ),
                                  )
                                      : Container(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    child: const Center(
                                      child: Icon(Icons.restaurant, size: 36),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(10.0),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        recipe.category,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall
                                            ?.copyWith(
                                          color: Theme.of(context).colorScheme.primary,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        recipe.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleSmall
                                            ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16.0),
                  child: Text(
                    'My Recipe Books',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _isLoading
                    ? const Center(child: CircularProgressIndicator())
                    : _books.isEmpty
                    ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.menu_book, size: 64, color: Colors.grey),
                        const SizedBox(height: 16),
                        Text(
                          'No recipe books found',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ),
                )
                    : GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  // Cards never grow beyond _kMaxBookCardWidth: on wide
                  // screens the grid adds columns instead of stretching.
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: _kMaxBookCardWidth,
                    mainAxisExtent: _kBookCardHeight,
                    crossAxisSpacing: 16,
                    mainAxisSpacing: 16,
                  ),
                  itemCount: _books.length,
                  itemBuilder: (context, index) {
                    final book = _books[index];
                    final isMealieBook = book.id == 'mealie_book';
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      elevation: 2,
                      color: isMealieBook
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: isMealieBook
                            ? const BorderSide(color: Colors.yellow, width: 2)
                            : BorderSide.none,
                      ),
                      margin: const EdgeInsets.all(0),
                      child: InkWell(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => BookDetailScreen(book: book),
                            ),
                          );
                          _loadBooks();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  CircleAvatar(
                                    backgroundColor:
                                        isMealieBook
                                            ? Theme.of(context).colorScheme.secondary
                                            : Theme.of(context).colorScheme.primaryContainer,
                                    child: Icon(
                                      isMealieBook
                                          ? Icons.sync
                                          : Icons.book,
                                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    icon: const Icon(Icons.more_vert),
                                    onSelected: (value) {
                                      if (value == 'share') {
                                        SharingService.shareRecipeBook(book);
                                      } else if (value == 'delete') {
                                        _deleteBook(book);
                                      }
                                    },
                                    itemBuilder: (context) => [
                                      const PopupMenuItem(
                                        value: 'share',
                                        child: Row(
                                          children: [
                                            Icon(Icons.share),
                                            SizedBox(width: 8),
                                            Text('Share Book'),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'delete',
                                        child: Row(
                                          children: [
                                            Icon(Icons.delete),
                                            SizedBox(width: 8),
                                            Text('Delete Book'),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              const Spacer(),
                              Text(
                                book.name,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                book.description.isNotEmpty
                                    ? book.description
                                    : 'Recipe collection',
                                style: Theme.of(context).textTheme.bodySmall,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showCreateBookDialog,
        icon: const Icon(Icons.add),
        label: const Text('New Book'),
      ),
    );
  }
}

class _RecipeSearchResult {
  final Recipe recipe;
  final String bookName;
  final List<String> matchedTerms;
  final int ingredientMatchCount;

  _RecipeSearchResult({
    required this.recipe,
    required this.bookName,
    required this.matchedTerms,
    required this.ingredientMatchCount,
  });
}
