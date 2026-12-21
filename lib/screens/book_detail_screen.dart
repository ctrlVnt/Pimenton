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
import 'ocr_import_screen.dart';

/// Maximum width of the whole page content on large screens.
const double _kMaxContentWidth = 1100;

/// Maximum width of the banner card and the search field.
const double _kMaxBannerWidth = 640;

/// Maximum width of a recipe card in the grid.
const double _kMaxRecipeCardWidth = 240;

/// Fixed height of a recipe card in the grid.
const double _kRecipeCardHeight = 240;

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

  // Multi-selection state
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};
  bool _isMealieOnline = false;

  @override
  void initState() {
    super.initState();
    _loadRecipes();
    _checkMealieServerStatus();
  }

  Future<void> _loadRecipes() async {
    setState(() {
      _isLoading = true;
    });
    final list = await StorageService.instance.getRecipesForBook(widget.book.id);
    if (!mounted) return;
    setState(() {
      _recipes = list;
      _isLoading = false;
    });
  }

  Future<void> _checkMealieServerStatus() async {
    final url = await StorageService.instance.getMealieServerUrl();
    final isOnline = url.isNotEmpty && await MealieService.isMealieOnline(url);
    if (!mounted) return;
    setState(() => _isMealieOnline = isOnline);
  }

  /// Builds the online/offline status indicator for the AppBar.
  /// Shows a green dot when the Mealie server is reachable,
  /// and a red dot otherwise.
  Widget _buildServerStatusIcon() {
    final isMealieBook = widget.book.id == 'mealie_book';
    if (!isMealieBook) return const SizedBox.shrink();
    final online = _isMealieOnline;
    return IconButton(
      tooltip: online ? 'Mealie server online' : 'Mealie server offline',
      icon: online
          ? const Icon(Icons.check_circle, size: 24, color: Colors.green)
          : const Icon(Icons.cancel, size: 24, color: Colors.red),
      onPressed: null,
    );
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

  void _openOcrImport() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => OcrImportScreen(bookId: widget.book.id),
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

  void _openRecipe(Recipe recipe) async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RecipeDetailScreen(recipe: recipe),
      ),
    );
    if (res == true) _loadRecipes();
  }

  // ---------------------------------------------------------------------------
  // Multi-selection
  // ---------------------------------------------------------------------------

  void _enterSelectionMode(Recipe recipe) {
    setState(() {
      _isSelectionMode = true;
      _selectedIds.clear();
      _selectedIds.add(recipe.id);
    });
  }

  void _toggleSelection(Recipe recipe) {
    setState(() {
      if (_selectedIds.contains(recipe.id)) {
        _selectedIds.remove(recipe.id);
        if (_selectedIds.isEmpty) _isSelectionMode = false;
      } else {
        _selectedIds.add(recipe.id);
      }
    });
  }

  void _exitSelectionMode() {
    setState(() {
      _isSelectionMode = false;
      _selectedIds.clear();
    });
  }

  void _setAllSelected(List<Recipe> recipes, bool selected) {
    setState(() {
      if (selected) {
        _selectedIds.addAll(recipes.map((r) => r.id));
      } else {
        _selectedIds.clear();
      }
    });
  }

  Future<void> _copySelectedToBook() async {
    final selectedRecipes =
        _recipes.where((r) => _selectedIds.contains(r.id)).toList();
    if (selectedRecipes.isEmpty) return;

    final books = await StorageService.instance.getBooks();
    final otherBooks = books.where((b) => b.id != widget.book.id).toList();
    if (!mounted) return;

    if (otherBooks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No other recipe books available. Create one first.'),
        ),
      );
      return;
    }

    String? targetBookId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Copy ${selectedRecipes.length} recipe(s)'),
              content: SizedBox(
                width: (MediaQuery.of(context).size.width * 0.85).clamp(0.0, 480.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Choose the destination book:'),
                    const SizedBox(height: 8),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: otherBooks.length,
                        itemBuilder: (context, index) {
                          final book = otherBooks[index];
                          return RadioListTile<String>(
                            title: Text(book.name),
                            value: book.id,
                            groupValue: targetBookId,
                            onChanged: (value) {
                              setDialogState(() => targetBookId = value);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed:
                      targetBookId == null ? null : () => Navigator.pop(dialogCtx, true),
                  child: const Text('Copy'),
                ),
              ],
            );
          },
        );
      },
    );

    if (confirmed != true || targetBookId == null || !mounted) return;

    final destinationBookId = targetBookId!;
    int copied = 0;
    for (final r in selectedRecipes) {
      final copy = Recipe(
        id: '${DateTime.now().millisecondsSinceEpoch}_$copied',
        bookId: destinationBookId,
        title: r.title,
        description: r.description,
        ingredients: List<String>.from(r.ingredients),
        instructions: List<String>.from(r.instructions),
        prepTime: r.prepTime,
        cookTime: r.cookTime,
        servings: r.servings,
        imageUrl: r.imageUrl,
        sourceUrl: r.sourceUrl,
      );
      await StorageService.instance.saveRecipe(copy);
      copied++;
    }

    if (!mounted) return;
    final targetName = books
        .firstWhere((b) => b.id == destinationBookId, orElse: () => otherBooks.first)
        .name;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied $copied recipe(s) to "$targetName"')),
    );
    _exitSelectionMode();
  }

  Future<void> _deleteSelected() async {
    final count = _selectedIds.length;
    if (count == 0) return;

    bool deleteFromServer = false;
    final isMealieBook = widget.book.id == 'mealie_book';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Delete recipes?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'This will permanently delete $count selected recipe(s) from "${widget.book.name}".',
                ),
                if (isMealieBook) ...[
                  const SizedBox(height: 16),
                  CheckboxListTile(
                    value: deleteFromServer,
                    onChanged: (val) => setDialogState(() => deleteFromServer = val ?? false),
                    title: const Text('Also delete from Mealie server'),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogCtx).colorScheme.error,
                  foregroundColor: Theme.of(dialogCtx).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(dialogCtx, true),
                child: const Text('Delete'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;

    for (final id in List<String>.from(_selectedIds)) {
      await StorageService.instance.deleteRecipe(id, deleteFromServer: deleteFromServer);
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Deleted $count recipe(s)')),
    );
    _exitSelectionMode();
    _loadRecipes();
  }

  // ---------------------------------------------------------------------------
  // Dialogs
  // ---------------------------------------------------------------------------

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
              title: Row(
                children: [
                  Icon(Icons.dns, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  const Text('Import from Mealie'),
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
                FilledButton(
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
              title: Row(
                children: [
                  Icon(Icons.dns, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  const Text('Export Book to Mealie'),
                ],
              ),
              content: SizedBox(
                width: (MediaQuery.of(context).size.width * 0.85).clamp(0.0, 480.0),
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

  void _showAddRecipeOptions() {
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      // On desktop the sheet stays a readable column instead of full width.
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 16.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                'Add Recipe',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(Icons.edit, color: scheme.onPrimaryContainer),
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
                  backgroundColor: scheme.primaryContainer,
                  child: Icon(Icons.document_scanner, color: scheme.onPrimaryContainer),
                ),
                title: const Text('Scan Recipe (OCR / Camera)'),
                subtitle: const Text('Extract recipe from photo or camera'),
                onTap: () {
                  Navigator.pop(context);
                  _openOcrImport();
                },
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: scheme.secondaryContainer,
                  child: Icon(Icons.language, color: scheme.onSecondaryContainer),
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
                  backgroundColor: scheme.surfaceContainerHighest,
                  child: Icon(Icons.file_open, color: scheme.onSurfaceVariant),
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
                  backgroundColor: scheme.tertiaryContainer,
                  child: Icon(Icons.dns, color: scheme.onTertiaryContainer),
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
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // UI building blocks
  // ---------------------------------------------------------------------------

  /// Banner card with the book info (same look as the home banners).
  Widget _buildBookBanner() {
    final theme = Theme.of(context);
    final count = _recipes.length;
    final isMealieBook = widget.book.id == 'mealie_book';
    final isOnline = isMealieBook ? _isMealieOnline : true;

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _kMaxBannerWidth),
        child: Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: theme.colorScheme.primaryContainer.withOpacity(0.5),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor:
                      isMealieBook
                          ? theme.colorScheme.secondary
                          : theme.colorScheme.primary,
                  child: Icon(
                    isMealieBook ? Icons.sync : Icons.book,
                    color: theme.colorScheme.onPrimary,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.book.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.book.description.isNotEmpty
                            ? widget.book.description
                            : 'Recipe collection',
                        style: theme.textTheme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (!_isLoading) ...[
                  const SizedBox(width: 12),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$count',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      Text(
                        count == 1 ? 'recipe' : 'recipes',
                        style: theme.textTheme.labelSmall,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _kMaxBannerWidth),
        child: TextField(
          decoration: InputDecoration(
            hintText: 'Search recipes...',
            prefixIcon: const Icon(Icons.search),
            isDense: true,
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
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.restaurant_menu, size: 64, color: Colors.grey),
            const SizedBox(height: 16),
            Text(
              'No recipes found',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecipeCard(Recipe recipe, bool isSelected) {
    final theme = Theme.of(context);
    final placeholderColor = theme.colorScheme.surfaceContainerHighest;

    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: isSelected ? 6 : 2,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isSelected
            ? BorderSide(color: theme.colorScheme.primary, width: 3)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: () {
          if (_isSelectionMode) {
            _toggleSelection(recipe);
            return;
          }
          _openRecipe(recipe);
        },
        onLongPress: () => _enterSelectionMode(recipe),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: recipe.imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                    imageUrl: recipe.imageUrl,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    errorWidget: (_, __, ___) => Container(
                      color: placeholderColor,
                      child: const Center(child: Icon(Icons.fastfood, size: 36)),
                    ),
                  )
                      : Container(
                    color: placeholderColor,
                    child: const Center(child: Icon(Icons.restaurant, size: 36)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(10.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        recipe.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        recipe.description.isNotEmpty
                            ? recipe.description
                            : '${recipe.ingredients.length} ingredients',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_isSelectionMode)
              Positioned(
                top: 8,
                right: 8,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isSelected
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surface.withOpacity(0.85),
                    border: Border.all(
                      color: isSelected
                          ? theme.colorScheme.primary
                          : theme.colorScheme.outline,
                      width: 2,
                    ),
                  ),
                  child: isSelected
                      ? Icon(Icons.check, size: 18, color: theme.colorScheme.onPrimary)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final filteredRecipes = _recipes
        .where((r) => r.title.toLowerCase().contains(_searchQuery.toLowerCase()))
        .toList();

    final isAllSelected = filteredRecipes.isNotEmpty &&
        filteredRecipes.every((r) => _selectedIds.contains(r.id));

    return Scaffold(
      appBar: _isSelectionMode
          ? AppBar(
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: 'Exit selection',
                onPressed: _exitSelectionMode,
              ),
              title: Text('${_selectedIds.length} selected'),
              actions: [
                IconButton(
                  icon: Icon(isAllSelected ? Icons.deselect : Icons.select_all),
                  tooltip: isAllSelected ? 'Deselect all' : 'Select all',
                  onPressed: () => _setAllSelected(filteredRecipes, !isAllSelected),
                ),
                IconButton(
                  icon: const Icon(Icons.folder_copy_outlined),
                  tooltip: 'Copy to another book',
                  onPressed: _selectedIds.isEmpty ? null : _copySelectedToBook,
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Delete selected',
                  onPressed: _selectedIds.isEmpty ? null : _deleteSelected,
                ),
                _buildServerStatusIcon(),
              ],
            )
          : AppBar(
              title: Text(widget.book.name),
              actions: [
                IconButton(
                  icon: const Icon(Icons.upload),
                  tooltip: 'Export Book to Mealie',
                  onPressed: _exportBookToMealie,
                ),
                _buildServerStatusIcon(),
              ],
            ),
      // The scroll view fills the window (so the scrollbar stays at the edge),
      // while the content is centered with a maximum width via side padding.
      body: LayoutBuilder(
        builder: (context, constraints) {
          final side = ((constraints.maxWidth - _kMaxContentWidth) / 2)
              .clamp(0.0, double.infinity) +
              16.0;

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildBookBanner(),
                      const SizedBox(height: 12),
                      _buildSearchField(),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Icon(Icons.menu_book, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            'Recipes',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
              if (_isLoading)
                const SliverToBoxAdapter(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (filteredRecipes.isEmpty)
                SliverToBoxAdapter(child: _buildEmptyState())
              else
                SliverPadding(
                  // Bottom padding leaves room for the floating action button.
                  padding: EdgeInsets.fromLTRB(side, 8, side, 80),
                  // Cards never grow beyond _kMaxRecipeCardWidth: on wide
                  // screens the grid adds columns instead of stretching.
                  sliver: SliverGrid(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: _kMaxRecipeCardWidth,
                      mainAxisExtent: _kRecipeCardHeight,
                      crossAxisSpacing: 16,
                      mainAxisSpacing: 16,
                    ),
                    delegate: SliverChildBuilderDelegate(
                          (context, index) {
                        final recipe = filteredRecipes[index];
                        return _buildRecipeCard(
                          recipe,
                          _selectedIds.contains(recipe.id),
                        );
                      },
                      childCount: filteredRecipes.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      floatingActionButton: _isSelectionMode
          ? null
          : FloatingActionButton.extended(
              onPressed: _showAddRecipeOptions,
              icon: const Icon(Icons.add),
              label: const Text('Add Recipe'),
            ),
    );
  }
}