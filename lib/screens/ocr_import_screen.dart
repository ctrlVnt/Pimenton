import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../models/recipe.dart';
import '../services/ocr_service.dart';
import '../services/storage_service.dart';
import 'recipe_edit_screen.dart';

class OcrImportScreen extends StatefulWidget {
  final String bookId;
  final String? initialImagePath;

  const OcrImportScreen({
    Key? key,
    required this.bookId,
    this.initialImagePath,
  }) : super(key: key);

  @override
  State<OcrImportScreen> createState() => _OcrImportScreenState();
}

class _OcrImportScreenState extends State<OcrImportScreen>
    with SingleTickerProviderStateMixin {
  final ImagePicker _picker = ImagePicker();
  late TabController _tabController;

  File? _selectedImage;
  bool _isProcessing = false;
  String _rawText = '';
  String? _errorMessage;

  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  final TextEditingController _prepCtrl = TextEditingController();
  final TextEditingController _cookCtrl = TextEditingController();
  final TextEditingController _servingsCtrl = TextEditingController();

  List<String> _ingredients = [];
  List<String> _instructions = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    if (widget.initialImagePath != null && widget.initialImagePath!.isNotEmpty) {
      _selectedImage = File(widget.initialImagePath!);
      _processImage(_selectedImage!);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _prepCtrl.dispose();
    _cookCtrl.dispose();
    _servingsCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        imageQuality: 90,
      );
      if (pickedFile != null) {
        final file = File(pickedFile.path);
        setState(() {
          _selectedImage = file;
        });
        await _processImage(file);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to pick image: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _processImage(File imageFile) async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final recognizedText =
          await OcrService.recognizeTextFromImage(imageFile.path);

      if (recognizedText.trim().isEmpty) {
        setState(() {
          _errorMessage =
              'No text was detected in the image. Please try taking a clearer photo.';
          _isProcessing = false;
        });
        return;
      }

      final parsedRecipe = OcrService.parseOcrTextToRecipe(
        recognizedText,
        widget.bookId,
        imagePath: imageFile.path,
      );

      setState(() {
        _rawText = recognizedText;
        _titleCtrl.text = parsedRecipe.title;
        _descCtrl.text = parsedRecipe.description;
        _prepCtrl.text = parsedRecipe.prepTime;
        _cookCtrl.text = parsedRecipe.cookTime;
        _servingsCtrl.text = parsedRecipe.servings;
        _ingredients = List.from(parsedRecipe.ingredients);
        _instructions = List.from(parsedRecipe.instructions);
        _isProcessing = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'OCR processing failed: $e';
        _isProcessing = false;
      });
    }
  }

  Recipe _buildCurrentRecipe() {
    return Recipe(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      bookId: widget.bookId,
      title: _titleCtrl.text.trim().isNotEmpty
          ? _titleCtrl.text.trim()
          : 'Scanned Recipe',
      description: _descCtrl.text.trim(),
      prepTime: _prepCtrl.text.trim(),
      cookTime: _cookCtrl.text.trim(),
      servings: _servingsCtrl.text.trim(),
      ingredients: _ingredients.where((i) => i.trim().isNotEmpty).toList(),
      instructions: _instructions.where((s) => s.trim().isNotEmpty).toList(),
      imageUrl: _selectedImage?.path ?? '',
    );
  }

  void _openInFullEditor() async {
    final recipe = _buildCurrentRecipe();
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RecipeEditScreen(
          bookId: widget.bookId,
          initialRecipe: recipe,
        ),
      ),
    );

    if (result == true && mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _saveDirectly() async {
    final recipe = _buildCurrentRecipe();
    await StorageService.instance.saveRecipe(recipe);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Recipe "${recipe.title}" saved!'),
        backgroundColor: Colors.green,
      ),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Recipe (OCR)'),
        centerTitle: true,
        bottom: _selectedImage != null && !_isProcessing
            ? TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(icon: Icon(Icons.auto_fix_high), text: 'Parsed Recipe'),
                  Tab(icon: Icon(Icons.text_snippet), text: 'Raw Scanned Text'),
                ],
              )
            : null,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildImagePickerHeader(theme),
                const SizedBox(height: 16),
                if (_isProcessing) ...[
                  const SizedBox(height: 32),
                  const Center(
                    child: Column(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text(
                          'Recognizing text with ML Kit...',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                ] else if (_errorMessage != null) ...[
                  Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline,
                              color: theme.colorScheme.onErrorContainer),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: TextStyle(
                                  color: theme.colorScheme.onErrorContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else if (_selectedImage != null) ...[
                  SizedBox(
                    height: 550,
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildParsedRecipeForm(theme),
                        _buildRawTextTab(theme),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openInFullEditor,
                          icon: const Icon(Icons.edit),
                          label: const Text('Edit in Full Editor'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _saveDirectly,
                          icon: const Icon(Icons.check),
                          label: const Text('Save Recipe'),
                        ),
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

  Widget _buildImagePickerHeader(ThemeData theme) {
    if (_selectedImage == null) {
      return Card(
        elevation: 0,
        color: theme.colorScheme.primaryContainer.withOpacity(0.4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: theme.colorScheme.primary,
                child: Icon(
                  Icons.document_scanner,
                  size: 36,
                  color: theme.colorScheme.onPrimary,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Scan a Recipe from Photo',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Take a photo of a cookbook page, handwritten recipe, or card to automatically extract ingredients and steps.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: () => _pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Take Photo'),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: () => _pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Gallery'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Stack(
        alignment: Alignment.bottomRight,
        children: [
          Container(
            height: 180,
            width: double.infinity,
            decoration: BoxDecoration(
              image: DecorationImage(
                image: FileImage(_selectedImage!),
                fit: BoxFit.cover,
              ),
            ),
          ),
          Container(
            height: 180,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Colors.transparent, Colors.black.withOpacity(0.7)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                FilledButton.icon(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt, size: 18),
                  label: const Text('Retake'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.gallery),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white),
                  ),
                  icon: const Icon(Icons.photo_library, size: 18),
                  label: const Text('Gallery'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParsedRecipeForm(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _titleCtrl,
            decoration: const InputDecoration(
              labelText: 'Recipe Title',
              border: OutlineInputBorder(),
              isDense: true,
              prefixIcon: Icon(Icons.restaurant),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _descCtrl,
            decoration: const InputDecoration(
              labelText: 'Description (Optional)',
              border: OutlineInputBorder(),
              isDense: true,
              prefixIcon: Icon(Icons.description),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _prepCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Prep Time',
                    hintText: '15 mins',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.timer_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _cookCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Cook Time',
                    hintText: '30 mins',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.local_fire_department_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _servingsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Servings',
                    hintText: '4',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.people_outline),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Ingredients (${_ingredients.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: 'Add Ingredient',
                onPressed: () {
                  setState(() {
                    _ingredients.add('');
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          ..._ingredients.asMap().entries.map((entry) {
            final idx = entry.key;
            final item = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      initialValue: item,
                      decoration: InputDecoration(
                        hintText: 'Ingredient ${idx + 1}',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        _ingredients[idx] = val;
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () {
                      setState(() {
                        _ingredients.removeAt(idx);
                      });
                    },
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Instructions / Steps (${_instructions.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add),
                tooltip: 'Add Step',
                onPressed: () {
                  setState(() {
                    _instructions.add('');
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          ..._instructions.asMap().entries.map((entry) {
            final idx = entry.key;
            final step = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8.0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10.0, right: 8.0),
                    child: CircleAvatar(
                      radius: 12,
                      child: Text(
                        '${idx + 1}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TextFormField(
                      initialValue: step,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Step ${idx + 1}',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (val) {
                        _instructions[idx] = val;
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline),
                    onPressed: () {
                      setState(() {
                        _instructions.removeAt(idx);
                      });
                    },
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRawTextTab(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recognized Text',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.copy, size: 20),
                tooltip: 'Copy all text',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _rawText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Raw text copied to clipboard!')),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12.0),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.colorScheme.outlineVariant),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _rawText,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
