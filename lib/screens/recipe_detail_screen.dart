import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/recipe.dart';
import '../services/mealie_service.dart';
import '../services/sharing_service.dart';
import '../services/storage_service.dart';
import 'recipe_edit_screen.dart';

/// Maximum width of the whole page content on large screens.
const double _kMaxContentWidth = 1100;

/// Maximum width of the compact cards (timer).
const double _kMaxBannerWidth = 640;

/// Width from which ingredients and instructions are shown side by side.
const double _kTwoColumnBreakpoint = 800;

class RecipeDetailScreen extends StatefulWidget {
  final Recipe recipe;

  const RecipeDetailScreen({Key? key, required this.recipe}) : super(key: key);

  @override
  State<RecipeDetailScreen> createState() => _RecipeDetailScreenState();
}

class _RecipeDetailScreenState extends State<RecipeDetailScreen> {
  late Recipe _currentRecipe;
  late double _baseServings;
  late double _currentServings;

  // Timer state
  Timer? _countdownTimer;
  int _remainingSeconds = 0;
  int _totalTimerSeconds = 0;
  bool _isTimerRunning = false;
  final TextEditingController _timerMinutesController = TextEditingController(text: '5');

  @override
  void initState() {
    super.initState();
    _currentRecipe = widget.recipe;
    _baseServings = _parseBaseServings(_currentRecipe.servings);
    _currentServings = _baseServings;
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _timerMinutesController.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Timer
  // ---------------------------------------------------------------------------

  void _startTimer() {
    final minutes = int.tryParse(_timerMinutesController.text) ?? 0;
    if (minutes <= 0) return;

    final totalSeconds = minutes * 60;
    setState(() {
      _totalTimerSeconds = totalSeconds;
      _remainingSeconds = totalSeconds;
      _isTimerRunning = true;
    });
    _runCountdown();
  }

  void _resumeTimer() {
    setState(() {
      _isTimerRunning = true;
    });
    _runCountdown();
  }

  void _runCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds > 0) {
        setState(() {
          _remainingSeconds--;
        });
      } else {
        timer.cancel();
        setState(() {
          _isTimerRunning = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Timer finished!')),
          );
        }
      }
    });
  }

  void _pauseTimer() {
    _countdownTimer?.cancel();
    setState(() {
      _isTimerRunning = false;
    });
  }

  void _resetTimer() {
    _countdownTimer?.cancel();
    setState(() {
      _isTimerRunning = false;
      _remainingSeconds = 0;
      _totalTimerSeconds = 0;
    });
  }

  // ---------------------------------------------------------------------------
  // Servings / ingredient scaling
  // ---------------------------------------------------------------------------

  double _parseBaseServings(String servingsStr) {
    if (servingsStr.trim().isEmpty) return 1.0;
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(servingsStr);
    if (match != null) {
      final val = double.tryParse(match.group(1)!);
      if (val != null && val > 0) return val;
    }
    return 1.0;
  }

  String _formatNumber(double val) {
    if ((val - val.round()).abs() < 0.01) {
      return val.round().toString();
    }

    final whole = val.floor();
    final remainder = val - whole;

    String fractionStr = '';
    if ((remainder - 0.125).abs() < 0.03) {
      fractionStr = '1/8';
    } else if ((remainder - 0.25).abs() < 0.04) {
      fractionStr = '1/4';
    } else if ((remainder - 0.333).abs() < 0.04) {
      fractionStr = '1/3';
    } else if ((remainder - 0.375).abs() < 0.03) {
      fractionStr = '3/8';
    } else if ((remainder - 0.5).abs() < 0.04) {
      fractionStr = '1/2';
    } else if ((remainder - 0.625).abs() < 0.03) {
      fractionStr = '5/8';
    } else if ((remainder - 0.666).abs() < 0.04) {
      fractionStr = '2/3';
    } else if ((remainder - 0.75).abs() < 0.04) {
      fractionStr = '3/4';
    } else if ((remainder - 0.875).abs() < 0.03) {
      fractionStr = '7/8';
    }

    if (fractionStr.isNotEmpty) {
      return whole > 0 ? '$whole $fractionStr' : fractionStr;
    }

    final formatted = val.toStringAsFixed(2);
    return formatted.replaceAll(RegExp(r'\.?0+$'), '');
  }

  String _scaleIngredient(String ingredient, double ratio) {
    if (ratio == 1.0) return ingredient;

    final regex = RegExp(r'(\d+\s+[1-9]\d*/[1-9]\d*)|([1-9]\d*/[1-9]\d*)|(\d+(?:\.\d+)?)');

    return ingredient.replaceAllMapped(regex, (match) {
      final text = match.group(0)!;
      final matchStart = match.start;
      final matchEnd = match.end;

      final precedingText = ingredient.substring(0, matchStart);
      final followingText = ingredient.substring(matchEnd);

      // Do not scale non-quantity numbers:
      // A. Temperatures (e.g. 350°F, 180°C, 350 deg, 350 degrees)
      if (RegExp(r'^\s*(?:°|deg|degree|f\b|c\b)', caseSensitive: false).hasMatch(followingText)) {
        return text;
      }

      // B. Dimensions / Thickness (e.g. 1/2 inch, 1 cm, 2 mm, 1/4")
      if (RegExp(r'^\s*(?:inch|in\b|cm\b|mm\b|")', caseSensitive: false).hasMatch(followingText)) {
        return text;
      }

      // C. Cooking time (e.g. 20 mins, 1 hour, 30 sec)
      if (RegExp(r'^\s*(?:hr|hour|min|minute|sec|second)', caseSensitive: false).hasMatch(followingText)) {
        return text;
      }

      // D. Labels/Identifiers (e.g. Grade 1, Option 2, Type 00, Step 3, #1)
      if (RegExp(r'(?:grade|option|type|no\.?|#|step)\s*$', caseSensitive: false).hasMatch(precedingText)) {
        return text;
      }

      // E. Container size in parentheses when preceded by a container count (e.g. 1 can (15 oz))
      final insideParen = precedingText.contains('(') && followingText.contains(')');
      if (insideParen) {
        final hasContainerWord = RegExp(
          r'\b(?:can|cans|pkg|pkgs|package|packages|box|boxes|tin|tins|jar|jars|bottle|bottles|bag|bags|envelope|envelopes|stick|sticks|slice|slices)\b',
          caseSensitive: false,
        ).hasMatch(precedingText);
        if (hasContainerWord) {
          return text;
        }
      }

      // 1. Mixed fraction: e.g. "1 1/2"
      if (text.contains(' ') && text.contains('/')) {
        final parts = text.split(' ');
        final whole = double.tryParse(parts[0]) ?? 0;
        final fracParts = parts[1].split('/');
        final num = double.tryParse(fracParts[0]) ?? 0;
        final den = double.tryParse(fracParts[1]) ?? 1;
        final value = (whole + (num / den)) * ratio;
        return _formatNumber(value);
      }

      // 2. Simple fraction: e.g. "1/2"
      if (text.contains('/')) {
        final fracParts = text.split('/');
        final num = double.tryParse(fracParts[0]) ?? 0;
        final den = double.tryParse(fracParts[1]) ?? 1;
        final value = (num / den) * ratio;
        return _formatNumber(value);
      }

      // 3. Decimal or integer: e.g. "2.5", "3"
      final val = double.tryParse(text);
      if (val != null) {
        return _formatNumber(val * ratio);
      }

      return text;
    });
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  void _exportToMealie() async {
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
                  const Text('Export to Mealie'),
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
                      Text('Export "${_currentRecipe.title}" to your Mealie server:'),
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
                      statusMessage = 'Exporting recipe to Mealie...';
                    });

                    final success = await MealieService.exportRecipeToMealie(
                      recipe: _currentRecipe,
                      serverUrl: serverUrl,
                      apiToken: apiToken,
                    );

                    if (!mounted) return;
                    Navigator.pop(dialogCtx);

                    if (success) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Exported "${_currentRecipe.title}" to Mealie!'),
                        ),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Export to Mealie failed. Check Server URL and Token.'),
                        ),
                      );
                    }
                  },
                  child: const Text('Export Recipe'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _editRecipe() async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RecipeEditScreen(
          bookId: _currentRecipe.bookId,
          initialRecipe: _currentRecipe,
        ),
      ),
    );

    if (result == true) {
      final updatedList = await StorageService.instance.getRecipes();
      final updated = updatedList.firstWhere(
            (r) => r.id == _currentRecipe.id,
        orElse: () => _currentRecipe,
      );
      setState(() {
        _currentRecipe = updated;
        _baseServings = _parseBaseServings(_currentRecipe.servings);
        _currentServings = _baseServings;
      });
    }
  }

  void _deleteRecipe() async {
    bool deleteFromServer = false;
    final isMealieBook = _currentRecipe.bookId == 'mealie_book';

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Delete Recipe'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Are you sure you want to delete this recipe?'),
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
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                  foregroundColor: Theme.of(ctx).colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete'),
              ),
            ],
          );
        },
      ),
    );

    if (confirm == true) {
      await StorageService.instance.deleteRecipe(_currentRecipe.id, deleteFromServer: deleteFromServer);
      if (mounted) Navigator.pop(context, true);
    }
  }

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      debugPrint('Impossibile aprire $url');
    }
  }

  // ---------------------------------------------------------------------------
  // UI building blocks
  // ---------------------------------------------------------------------------

  /// Section title: icon + bold titleLarge (same as "Suggested & Seasonal").
  Widget _buildSectionHeader(IconData icon, String title, {Widget? trailing}) {
    return Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _buildHeroImage() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: CachedNetworkImage(
        imageUrl: _currentRecipe.imageUrl,
        width: double.infinity,
        height: 260,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  Widget _buildServingsSelector() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.people, size: 20),
          const SizedBox(width: 8),
          Text(
            'Servings:',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: _currentServings > 1
                ? () {
              setState(() {
                _currentServings -= 1;
              });
            }
                : null,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              _formatNumber(_currentServings),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: _currentServings != _baseServings
                    ? Theme.of(context).colorScheme.primary
                    : null,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline, size: 20),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () {
              setState(() {
                _currentServings += 1;
              });
            },
          ),
          if (_currentServings != _baseServings) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: () {
                setState(() {
                  _currentServings = _baseServings;
                });
              },
              child: const Text('Reset', style: TextStyle(fontSize: 12)),
            )
          ],
        ],
      ),
    );
  }

  /// Timer styled like the banner cards of the home screen.
  Widget _buildTimerSection() {
    final theme = Theme.of(context);
    final minutes = (_remainingSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (_remainingSeconds % 60).toString().padLeft(2, '0');
    final isActive = _remainingSeconds > 0 || _isTimerRunning;

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _kMaxBannerWidth),
        child: Card(
          elevation: 0,
          margin: EdgeInsets.zero,
          color: theme.colorScheme.tertiaryContainer.withOpacity(0.5),
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: theme.colorScheme.tertiary,
                      child: Icon(
                        Icons.timer,
                        color: theme.colorScheme.onTertiary,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kitchen Timer',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isActive
                                ? 'Countdown in progress'
                                : 'Set the minutes and start cooking',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (isActive) ...[
                  Center(
                    child: Text(
                      '$minutes:$seconds',
                      style: theme.textTheme.headlineLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.tertiary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isTimerRunning)
                        FilledButton.icon(
                          onPressed: _pauseTimer,
                          icon: const Icon(Icons.pause),
                          label: const Text('Pause'),
                        )
                      else
                        FilledButton.icon(
                          onPressed: _resumeTimer,
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Resume'),
                        ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        onPressed: _resetTimer,
                        icon: const Icon(Icons.stop),
                        label: const Text('Reset'),
                      ),
                    ],
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _timerMinutesController,
                          decoration: const InputDecoration(
                            labelText: 'Minutes',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: _startTimer,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Start'),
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

  Widget _buildIngredientsSection(double ratio) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          Icons.shopping_basket_outlined,
          'Ingredients',
          trailing: ratio != 1.0
              ? Text(
            'Scaled (${_formatNumber(_currentServings)} servings)',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          )
              : null,
        ),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          elevation: 2,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_currentRecipe.ingredients.isEmpty)
                  const Text('No ingredients specified.'),
                ..._currentRecipe.ingredients.map(
                      (item) {
                    final scaledItem = _scaleIngredient(item, ratio);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4.0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '• ',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              scaledItem,
                              style: TextStyle(
                                fontWeight: ratio != 1.0 ? FontWeight.w500 : FontWeight.normal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInstructionsSection() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(Icons.format_list_numbered, 'Instructions'),
        const SizedBox(height: 8),
        Card(
          clipBehavior: Clip.antiAlias,
          elevation: 2,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_currentRecipe.instructions.isEmpty)
                  const Text('No instructions specified.'),
                ..._currentRecipe.instructions.asMap().entries.map(
                      (entry) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: theme.colorScheme.primaryContainer,
                          child: Text(
                            '${entry.key + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(entry.value),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ratio = _currentServings / _baseServings;

    return Scaffold(
      appBar: AppBar(
        title: Text(_currentRecipe.title),
        actions: [
          IconButton(
            icon: const Icon(Icons.dns_outlined),
            tooltip: 'Export to Mealie',
            onPressed: _exportToMealie,
          ),
          IconButton(
            icon: const Icon(Icons.share),
            tooltip: 'Share',
            onPressed: () => SharingService.shareRecipe(_currentRecipe),
          ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit',
            onPressed: _editRecipe,
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: 'Delete',
            onPressed: _deleteRecipe,
          ),
        ],
      ),
      // The scroll view fills the window (so the scrollbar stays at the edge),
      // while the content inside is centered with a maximum width.
      body: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 32),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _kMaxContentWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_currentRecipe.imageUrl.isNotEmpty) ...[
                    _buildHeroImage(),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    _currentRecipe.title,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (_currentRecipe.description.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      _currentRecipe.description,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_currentRecipe.prepTime.isNotEmpty)
                        Chip(
                          avatar: const Icon(Icons.timer_outlined, size: 18),
                          label: Text('Prep: ${_currentRecipe.prepTime}'),
                        ),
                      if (_currentRecipe.cookTime.isNotEmpty)
                        Chip(
                          avatar: const Icon(Icons.soup_kitchen, size: 18),
                          label: Text('Cook: ${_currentRecipe.cookTime}'),
                        ),
                      _buildServingsSelector(),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildTimerSection(),
                  const SizedBox(height: 24),
                  // Side by side on wide screens, stacked on phones.
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= _kTwoColumnBreakpoint;
                      if (isWide) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 2, child: _buildIngredientsSection(ratio)),
                            const SizedBox(width: 16),
                            Expanded(flex: 3, child: _buildInstructionsSection()),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildIngredientsSection(ratio),
                          const SizedBox(height: 24),
                          _buildInstructionsSection(),
                        ],
                      );
                    },
                  ),
                  if (_currentRecipe.sourceUrl.isNotEmpty) ...[
                    const SizedBox(height: 24),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: _kMaxBannerWidth),
                        child: SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () => _launchUrl(_currentRecipe.sourceUrl),
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('View Original Source'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(48),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}