import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import '../models/recipe.dart';
import '../services/storage_service.dart';

class RecipeEditScreen extends StatefulWidget {
  final String bookId;
  final Recipe? initialRecipe;

  const RecipeEditScreen({
    Key? key,
    required this.bookId,
    this.initialRecipe,
  }) : super(key: key);

  @override
  State<RecipeEditScreen> createState() => _RecipeEditScreenState();
}

/// One editable row (an ingredient or a step) with a stable key, so rows
/// keep their text and focus when reordered or removed.
class _Entry {
  _Entry([String text = ''])
      : controller = TextEditingController(text: text),
        focusNode = FocusNode(),
        key = UniqueKey();

  final TextEditingController controller;
  final FocusNode focusNode;
  final Key key;

  void dispose() {
    controller.dispose();
    focusNode.dispose();
  }
}

class _RecipeEditScreenState extends State<RecipeEditScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _prepCtrl;
  late final TextEditingController _cookCtrl;
  late final TextEditingController _servingsCtrl;
  late final TextEditingController _sourceCtrl;
  late final TextEditingController _imageCtrl;

  final _titleFocus = FocusNode();
  final _sourceFocus = FocusNode();
  final _imageFocus = FocusNode();

  late final List<_Entry> _ingredients;
  late final List<_Entry> _steps;

  /// Rows removed by the user, kept alive so "Undo" can bring them back.
  final List<_Entry> _removed = [];

  String _imagePreview = '';
  bool _dirty = false;
  bool _saving = false;

  bool get _isEditing =>
      widget.initialRecipe != null && widget.initialRecipe!.id.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final r = widget.initialRecipe;

    _titleCtrl = TextEditingController(text: r?.title ?? '');
    _descCtrl = TextEditingController(text: r?.description ?? '');
    _prepCtrl = TextEditingController(text: r?.prepTime ?? '');
    _cookCtrl = TextEditingController(text: r?.cookTime ?? '');
    _servingsCtrl = TextEditingController(text: r?.servings ?? '');
    _sourceCtrl = TextEditingController(text: r?.sourceUrl ?? '');
    _imageCtrl = TextEditingController(text: r?.imageUrl ?? '');
    _imagePreview = _imageCtrl.text.trim();

    _ingredients = (r?.ingredients.isNotEmpty == true)
        ? r!.ingredients.map((i) => _Entry(i)).toList()
        : [_Entry()];
    _steps = (r?.instructions.isNotEmpty == true)
        ? r!.instructions.map((i) => _Entry(i)).toList()
        : [_Entry()];

    // Refresh the photo preview when the user leaves the link field,
    // instead of loading the image on every keystroke.
    _imageFocus.addListener(() {
      if (!_imageFocus.hasFocus) _refreshPreview();
    });
  }

  @override
  void dispose() {
    for (final c in [
      _titleCtrl,
      _descCtrl,
      _prepCtrl,
      _cookCtrl,
      _servingsCtrl,
      _sourceCtrl,
      _imageCtrl,
    ]) {
      c.dispose();
    }
    _titleFocus.dispose();
    _sourceFocus.dispose();
    _imageFocus.dispose();
    for (final e in [..._ingredients, ..._steps, ..._removed]) {
      e.dispose();
    }
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // State helpers
  // ---------------------------------------------------------------------------

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  void _refreshPreview() {
    final value = _imageCtrl.text.trim();
    if (value != _imagePreview) setState(() => _imagePreview = value);
  }

  Future<void> _pickImageFromGallery() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    setState(() {
      _imageCtrl.text = picked.path;
      _imagePreview = picked.path;
      _dirty = true;
    });
  }

  void _removeImage() {
    setState(() {
      _imageCtrl.clear();
      _imagePreview = '';
      _dirty = true;
    });
  }

  void _addEntry(List<_Entry> list) {
    final entry = _Entry();
    setState(() {
      list.add(entry);
      _dirty = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) entry.focusNode.requestFocus();
    });
  }

  void _removeEntry(List<_Entry> list, int index, String label) {
    final removed = list[index];
    setState(() {
      list.removeAt(index);
      _removed.add(removed);
      _dirty = true;
    });
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text('$label removed'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (!mounted) return;
              setState(() {
                _removed.remove(removed);
                list.insert(index > list.length ? list.length : index, removed);
              });
            },
          ),
        ),
      );
  }

  void _reorder(List<_Entry> list, int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex -= 1;
      final item = list.removeAt(oldIndex);
      list.insert(newIndex, item);
      _dirty = true;
    });
  }

  void _onIngredientSubmitted(int index) {
    if (index == _ingredients.length - 1) {
      // Pressing "next" on the last row adds a new one, unless it's empty.
      if (_ingredients[index].controller.text.trim().isNotEmpty) {
        _addEntry(_ingredients);
      }
    } else {
      _ingredients[index + 1].focusNode.requestFocus();
    }
  }

  // ---------------------------------------------------------------------------
  // Validation, saving, leaving
  // ---------------------------------------------------------------------------

  String? _validateTitle(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Add a title to save this recipe' : null;

  String? _validateUrl(String? v) {
    final text = v?.trim() ?? '';
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text);
    final ok = uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
    return ok ? null : 'Enter a full link, starting with https://';
  }

  Future<void> _saveRecipe() async {
    if (_saving) return;

    if (!_formKey.currentState!.validate()) {
      // Bring the first invalid field into view.
      if (_validateTitle(_titleCtrl.text) != null) {
        _titleFocus.requestFocus();
      } else {
        _sourceFocus.requestFocus();
      }
      return;
    }

    List<String> collect(List<_Entry> list) => list
        .map((e) => e.controller.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    final recipe = Recipe(
      id: widget.initialRecipe?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      bookId: widget.bookId,
      title: _titleCtrl.text.trim(),
      description: _descCtrl.text.trim(),
      ingredients: collect(_ingredients),
      instructions: collect(_steps),
      prepTime: _prepCtrl.text.trim(),
      cookTime: _cookCtrl.text.trim(),
      servings: _servingsCtrl.text.trim(),
      imageUrl: _imageCtrl.text.trim(),
      sourceUrl: _sourceCtrl.text.trim(),
      createdAt: widget.initialRecipe?.createdAt,
    );

    setState(() => _saving = true);
    try {
      await StorageService.instance.saveRecipe(recipe);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save the recipe. Try again.")),
      );
    }
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text("Your edits to this recipe won't be saved."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    OutlineInputBorder border(Color? color, [double width = 0]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: color == null
              ? BorderSide.none
              : BorderSide(color: color, width: width),
        );

    // Field style applies to this screen only, not to the whole app.
    final formTheme = theme.copyWith(
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding:
        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: border(null),
        enabledBorder: border(null),
        focusedBorder: border(scheme.primary, 2),
        errorBorder: border(scheme.error, 1),
        focusedErrorBorder: border(scheme.error, 2),
      ),
    );

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final discard = await _confirmDiscard();
        if (discard && mounted) Navigator.pop(context);
      },
      child: Theme(
        data: formTheme,
        child: Scaffold(
          appBar: AppBar(
            title: Text(_isEditing ? 'Edit recipe' : 'New recipe'),
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Form(
                key: _formKey,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: _markDirty,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  keyboardDismissBehavior:
                  ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    _buildPhoto(scheme),
                    const SizedBox(height: 12),
                    _buildImageField(),
                    const SizedBox(height: 28),
                    _buildBasics(),
                    const SizedBox(height: 32),
                    _buildDetails(),
                    const SizedBox(height: 32),
                    _buildIngredients(theme),
                    const SizedBox(height: 32),
                    _buildSteps(theme),
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: SafeArea(
            child: Align(
              heightFactor: 1,
              alignment: Alignment.bottomCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton(
                    onPressed: _saving ? null : _saveRecipe,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                    ),
                    child: _saving
                        ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                        : Text(_isEditing ? 'Save changes' : 'Save recipe'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- Photo -----------------------------------------------------------------

  Widget _buildPhoto(ColorScheme scheme) {
    final hasImage = _imagePreview.isNotEmpty;

    return Semantics(
      button: true,
      label: hasImage ? 'Change photo' : 'Add photo',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Material(
            color: scheme.surfaceContainerHigh,
            child: InkWell(
              onTap: _pickImageFromGallery,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasImage)
                    _buildImage(_imagePreview, scheme)
                  else
                    _photoMessage(
                      scheme,
                      Icons.add_photo_alternate_outlined,
                      'Add a photo',
                    ),
                  if (hasImage)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: IconButton.filledTonal(
                        onPressed: _removeImage,
                        icon: const Icon(Icons.close),
                        tooltip: 'Remove photo',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildImage(String src, ColorScheme scheme) {
    final fallback = _photoMessage(
      scheme,
      Icons.broken_image_outlined,
      "Can't load this photo",
    );
    final isRemote = src.startsWith('http://') || src.startsWith('https://');
    return isRemote
        ? Image.network(
      src,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    )
        : Image.file(
      File(src),
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => fallback,
    );
  }

  Widget _photoMessage(ColorScheme scheme, IconData icon, String text) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: scheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(text, style: TextStyle(color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildImageField() {
    return TextFormField(
      controller: _imageCtrl,
      focusNode: _imageFocus,
      keyboardType: TextInputType.url,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _refreshPreview(),
      decoration: InputDecoration(
        labelText: 'Photo link (optional)',
        hintText: 'https://…',
        suffixIcon: IconButton(
          onPressed: _pickImageFromGallery,
          icon: const Icon(Icons.photo_library_outlined),
          tooltip: 'Choose from gallery',
        ),
      ),
    );
  }

  // --- Basics ----------------------------------------------------------------

  Widget _buildBasics() {
    return Column(
      children: [
        TextFormField(
          controller: _titleCtrl,
          focusNode: _titleFocus,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          validator: _validateTitle,
          decoration: const InputDecoration(
            labelText: 'Title (required)',
            hintText: 'e.g. Grandma’s lasagna',
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _descCtrl,
          textCapitalization: TextCapitalization.sentences,
          keyboardType: TextInputType.multiline,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Description (optional)',
            hintText: 'A short note about the dish',
          ),
        ),
      ],
    );
  }

  // --- Details ---------------------------------------------------------------

  Widget _buildDetails() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader('Details'),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: _prepCtrl,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Prep time',
                  hintText: '15 min',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _cookCtrl,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Cook time',
                  hintText: '1h 30m',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _servingsCtrl,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Servings',
            hintText: 'e.g. 4 servings',
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _sourceCtrl,
          focusNode: _sourceFocus,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          validator: _validateUrl,
          decoration: const InputDecoration(
            labelText: 'Source link',
            hintText: 'https://…',
          ),
        ),
      ],
    );
  }

  // --- Ingredients -----------------------------------------------------------

  Widget _buildIngredients(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          'Ingredients',
          subtitle: 'One per row. Press next on the keyboard to add another.',
        ),
        if (_ingredients.isEmpty)
          _emptyHint(theme, 'No ingredients yet.')
        else
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (o, n) => _reorder(_ingredients, o, n),
            children: [
              for (var i = 0; i < _ingredients.length; i++)
                _entryRow(_ingredients, i, isStep: false),
            ],
          ),
        TextButton.icon(
          onPressed: () => _addEntry(_ingredients),
          icon: const Icon(Icons.add),
          label: const Text('Add ingredient'),
        ),
      ],
    );
  }

  // --- Steps -----------------------------------------------------------------

  Widget _buildSteps(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          'Steps',
          subtitle: 'Drag the handle to change the order.',
        ),
        if (_steps.isEmpty)
          _emptyHint(theme, 'No steps yet.')
        else
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (o, n) => _reorder(_steps, o, n),
            children: [
              for (var i = 0; i < _steps.length; i++)
                _entryRow(_steps, i, isStep: true),
            ],
          ),
        TextButton.icon(
          onPressed: () => _addEntry(_steps),
          icon: const Icon(Icons.add),
          label: const Text('Add step'),
        ),
      ],
    );
  }

  Widget _emptyHint(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }

  /// A row for an ingredient or a step: drag handle, (step number), field,
  /// remove button. Steps are numbered because their order matters.
  Widget _entryRow(List<_Entry> list, int index, {required bool isStep}) {
    final entry = list[index];
    final scheme = Theme.of(context).colorScheme;
    final label = isStep ? 'Step' : 'Ingredient';

    return Padding(
      key: entry.key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ReorderableDragStartListener(
            index: index,
            child: Semantics(
              label: 'Reorder ${label.toLowerCase()} ${index + 1}',
              child: SizedBox(
                width: 36,
                height: 48,
                child: Icon(Icons.drag_indicator,
                    color: scheme.onSurfaceVariant),
              ),
            ),
          ),
          if (isStep)
            SizedBox(
              width: 24,
              height: 48,
              child: Center(
                child: Text(
                  '${index + 1}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
            ),
          Expanded(
            child: TextFormField(
              controller: entry.controller,
              focusNode: entry.focusNode,
              textCapitalization: TextCapitalization.sentences,
              keyboardType:
              isStep ? TextInputType.multiline : TextInputType.text,
              textInputAction:
              isStep ? TextInputAction.newline : TextInputAction.next,
              minLines: isStep ? 2 : 1,
              maxLines: isStep ? 6 : 3,
              onFieldSubmitted:
              isStep ? null : (_) => _onIngredientSubmitted(index),
              decoration: InputDecoration(
                floatingLabelBehavior: FloatingLabelBehavior.never,
                hintText: isStep
                    ? 'Describe this step'
                    : (index == 0 ? 'e.g. 200 g flour' : 'Ingredient'),
              ),
            ),
          ),
          IconButton(
            onPressed: () => _removeEntry(list, index, label),
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Remove ${label.toLowerCase()} ${index + 1}',
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, {this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                subtitle!,
                style: textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }
}
