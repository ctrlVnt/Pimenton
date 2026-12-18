import 'package:material_ui/material_ui.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/recipe.dart';
import '../models/recipe_book.dart';
import '../services/file_import_service.dart';
import '../services/mealie_service.dart';
import '../services/storage_service.dart';
import 'recipe_detail_screen.dart';
import 'recipe_edit_screen.dart';
import 'web_import_screen.dart';

class BookDetailScreen extends StatefulWidget {
  final RecipeBook book;

  const BookDetailScreen({Key? key, required this.book}) : super(key: key);

  @override
  State<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends State<BookDetailScreen> {
  List<Recipe> _recipes = [];
  bool _isLoading = true;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadRecipes();
  }

  Future<void> _loadRecipes() async {
    setState(() {
      _isLoading = true;
    });
    final list = await StorageService.instance.getRecipesForBook(widget.book.id);
    setState(() {
      _recipes = list;
      _isLoading = false;
    });
  }

  void _openCreateRecipe() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RecipeEditScreen(bookId: widget.book.id),
      ),
    );
    if (result == true) _loadRecipes();
  }

  void _openWebImport() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => WebImportScreen(bookId: widget.book.id),
      ),
    );
    if (result == true) _loadRecipes();
  }

  void _importFiles() async {
    final count = await FileImportService.pickAndImportRecipes(widget.book.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported $count recipe(s)')),
      );
    }
    _loadRecipes();
  }

  void _showMealieImportDialog() async {
    final serverUrlController = TextEditingController(
      text: await StorageService.instance.getMealieServerUrl(),
    );
    final apiTokenController = TextEditingController(
      text: await StorageService.instance.getMealieApiToken(),
    );
    final recipeSlugController = TextEditingController();

    bool isImporting = false;
    String statusMessage = '';

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.dns, color: Colors.deepOrange),
                  SizedBox(width: 8),
                  Text('Import from Mealie'),
                ],
              ),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.85,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Connect to your self-hosted Mealie instance:',
                        style: TextStyle(fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: serverUrlController,
                        enabled: !isImporting,
                        decoration: const InputDecoration(
                          labelText: 'Mealie Server URL',
                          hintText: 'e.g. https://mealie.local or http://192.168.1.100:9000',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: apiTokenController,
                        enabled: !isImporting,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'API Token (Optional)',
                          hintText: 'Leave empty if instance is public',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Divider(),
                      const SizedBox(height: 8),
                      const Text(
                        'Import Specific Recipe (Optional):',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      TextField(
                        controller: recipeSlugController,
                        enabled: !isImporting,
                        decoration: const InputDecoration(
                          labelText: 'Recipe Slug or Full Mealie URL',
                          hintText: 'e.g. chocolate-chip-cookies',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      if (statusMessage.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          statusMessage,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                      if (isImporting) ...[
                        const SizedBox(height: 16),
                        const Center(child: CircularProgressIndicator()),
                      ],
                    ],
                  ),
                ),
              ),
              actions: isImporting
                  ? []
                  : [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogCtx),
                        child: const Text('Cancel'),
                      ),
                      FilledButton.tonal(
                        onPressed: () async {
                          final serverUrl = serverUrlController.text.trim();
                          final apiToken = apiTokenController.text.trim();
                          final slug = recipeSlugController.text.trim();

                          if (serverUrl.isEmpty) {
                            setDialogState(() {
                              statusMessage = 'Please enter a valid Mealie Server URL.';
                            });
                            return;
                          }

                          await StorageService.instance.saveMealieServerUrl(serverUrl);
                          await StorageService.instance.saveMealieApiToken(apiToken);

                          setDialogState(() {
                            isImporting = true;
                            statusMessage = 'Fetching from Mealie...';
                          });

                          if (slug.isNotEmpty) {
                            final recipe = await MealieService.fetchFromMealieUrl(
                              serverUrl: serverUrl,
                              recipeSlugOrId: slug,
                              apiToken: apiToken,
                              targetBookId: widget.book.id,
                            );
                            if (recipe != null) {
                              await StorageService.instance.saveRecipe(recipe);
                              if (!mounted) return;
                              Navigator.pop(dialogCtx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Imported "${recipe.title}" from Mealie!')),
                              );
                              _loadRecipes();
                            } else {
                              setDialogState(() {
                                isImporting = false;
                                statusMessage = 'Could not find or parse recipe "$slug". Check URL and Token.';
                              });
                            }
                          } else {
                            final recipes = await MealieService.fetchAllFromMealieServer(
                              serverUrl: serverUrl,
                              apiToken: apiToken,
                              targetBookId: widget.book.id,
                            );
                            if (recipes.isNotEmpty) {
                              for (var r in recipes) {
                                await StorageService.instance.saveRecipe(r);
                              }
                              if (!mounted) return;
                              Navigator.pop(dialogCtx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Imported ${recipes.length} recipe(s) from Mealie!')),
                              );
                              _loadRecipes();
                            } else {
                              setDialogState(() {
                                isImporting = false;
                                statusMessage = 'No recipes found or connection failed. Check URL & Token.';
                              });
                            }
                          }
                        },
                        child: const Text('Import'),
                      ),
                    ],
            );
          },
        );
      },
    );
  }

  void _showAddRecipeOptions() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Text(
                  'Add Recipe',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                    child: Icon(
                      Icons.edit,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ),
                  title: const Text('Add Manually'),
                  subtitle: const Text('Create a new recipe from scratch'),
                  onTap: () {
                    Navigator.pop(context);
                    _openCreateRecipe();
                  },
                ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
                    child: Icon(
                      Icons.language,
                      color: Theme.of(context).colorScheme.onSecondaryContainer,
                    ),
                  ),
                  title: const Text('Import from Web'),
                  subtitle: const Text('Search and extract recipe from website'),
                  onTap: () {
                    Navigator.pop(context);
                    _openWebImport();
                  },
                ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.surfaceVariant,
                    child: Icon(
                      Icons.file_open,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  title: const Text('Import File'),
                  subtitle: const Text('Import .json or .paprika file'),
                  onTap: () {
                    Navigator.pop(context);
                    _importFiles();
                  },
                ),
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.tertiaryContainer,
                    child: Icon(
                      Icons.dns,
                      color: Theme.of(context).colorScheme.onTertiaryContainer,
                    ),
                  ),
                  title: const Text('Import from Mealie'),
                  subtitle: const Text('Connect to self-hosted Mealie instance'),
                  onTap: () {
                    Navigator.pop(context);
                    _showMealieImportDialog();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _exportBookToMealie() async {
    final serverUrlController = TextEditingController(
      text: await StorageService.instance.getMealieServerUrl(),
    );
    final apiTokenController = TextEditingController(
      text: await StorageService.instance.getMealieApiToken(),
    );

    bool isExporting = false;
    String statusMessage = '';

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Row(
                children: [
                  Icon(Icons.dns, color: Colors.deepOrange),
                  SizedBox(width: 8),
                  Text('Export Book to Mealie'),
                ],
              ),
              content: SizedBox(
                width: MediaQuery.of(context).size.width * 0.85,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Export ${_recipes.length} recipe(s) from "${widget.book.name}" to Mealie:'),
                      const SizedBox(height: 12),
                      TextField(
                        controller: serverUrlController,
                        enabled: !isExporting,
                        decoration: const InputDecoration(
                          labelText: 'Mealie Server URL',
                          hintText: 'https://mealie.local',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: apiTokenController,
                        enabled: !isExporting,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'API Token (Optional)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      if (statusMessage.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          statusMessage,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                      if (isExporting) ...[
                        const SizedBox(height: 16),
                        const Center(child: CircularProgressIndicator()),
                      ],
                    ],
                  ),
                ),
              ),
              actions: isExporting
                  ? []
                  : [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogCtx),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () async {
                          final serverUrl = serverUrlController.text.trim();
                          final apiToken = apiTokenController.text.trim();

                          if (serverUrl.isEmpty) {
                            setDialogState(() {
                              statusMessage = 'Please enter a valid Mealie Server URL.';
                            });
                            return;
                          }

                          await StorageService.instance.saveMealieServerUrl(serverUrl);
                          await StorageService.instance.saveMealieApiToken(apiToken);

                          setDialogState(() {
                            isExporting = true;
                            statusMessage = 'Exporting ${_recipes.length} recipes to Mealie...';
                          });

                          final count = await MealieService.exportBookToMealie(
                            recipes: _recipes,
                            serverUrl: serverUrl,
                            apiToken: apiToken,
                          );

                          if (!mounted) return;
                          Navigator.pop(dialogCtx);

                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Successfully exported $count / ${_recipes.length} recipe(s) to Mealie!'),
                            ),
                          );
                        },
                        child: const Text('Export All'),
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
    final filteredRecipes = _recipes
        .where((r) => r.title.toLowerCase().contains(_searchQuery.toLowerCase()))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.book.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.dns_outlined),
            tooltip: 'Export Book to Mealie',
            onPressed: _exportBookToMealie,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search recipes...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (val) {
                setState(() {
                  _searchQuery = val;
                });
              },
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : filteredRecipes.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.restaurant_menu, size: 64, color: Colors.grey),
                            const SizedBox(height: 12),
                            Text(
                              'No recipes found',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: filteredRecipes.length,
                        itemBuilder: (context, index) {
                          final recipe = filteredRecipes[index];
                          return Card(
                            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: ListTile(
                              leading: recipe.imageUrl.isNotEmpty
                                  ? ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: CachedNetworkImage(
                                        imageUrl: recipe.imageUrl,
                                        width: 50,
                                        height: 50,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) =>
                                            const Icon(Icons.fastfood),
                                      ),
                                    )
                                  : const CircleAvatar(child: Icon(Icons.restaurant)),
                              title: Text(recipe.title),
                              subtitle: Text(
                                recipe.description.isNotEmpty
                                    ? recipe.description
                                    : '${recipe.ingredients.length} ingredients',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                final res = await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => RecipeDetailScreen(recipe: recipe),
                                  ),
                                );
                                if (res == true) _loadRecipes();
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddRecipeOptions,
        icon: const Icon(Icons.add),
        label: const Text('Add Recipe'),
      ),
    );
  }
}
