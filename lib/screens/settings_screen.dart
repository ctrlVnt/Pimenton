import 'package:material_ui/material_ui.dart';
import '../main.dart';
import '../services/storage_service.dart';
import '../services/mealie_service.dart';
import '../models/recipe_book.dart';

/// Maximum width of the settings content on large screens.
const double _kMaxContentWidth = 640;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late ThemeMode _selectedThemeMode;
  final TextEditingController _mealieUrlController = TextEditingController();
  final TextEditingController _mealieTokenController = TextEditingController();
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _selectedThemeMode = themeModeNotifier.value;
    _loadMealieSettings();
  }

  void _loadMealieSettings() async {
    final url = await StorageService.instance.getMealieServerUrl();
    final token = await StorageService.instance.getMealieApiToken();
    if (!mounted) return;
    setState(() {
      _mealieUrlController.text = url;
      _mealieTokenController.text = token;
    });
  }

  @override
  void dispose() {
    _mealieUrlController.dispose();
    _mealieTokenController.dispose();
    super.dispose();
  }

  void _updateThemeMode(ThemeMode mode) {
    setState(() {
      _selectedThemeMode = mode;
    });
    themeModeNotifier.value = mode;
    StorageService.instance.saveThemeMode(mode);
  }

  Future<void> _connectToMealie() async {
    final url = _mealieUrlController.text.trim();
    final token = _mealieTokenController.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a server URL first')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Use a 40s timeout for the full sync process
      final syncResult = await MealieService.syncWithMealieServer(
        serverUrl: url,
        apiToken: token.isEmpty ? null : token,
      ).timeout(const Duration(seconds: 40));

      if (syncResult.hasError) {
        throw Exception(syncResult.errorLog);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Successfully connected and synchronized recipes!'),
        backgroundColor: Colors.green,
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Connection failed: ${e.toString()}'),
        backgroundColor: Colors.red,
      ));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Section title: icon + bold titleLarge (same as "Suggested & Seasonal").
  Widget _buildSectionHeader(IconData icon, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 8),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  /// Card header: colored avatar + title + subtitle (same as the home banners).
  Widget _buildCardHeader({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color avatarColor,
    required Color iconColor,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        CircleAvatar(
          backgroundColor: avatarColor,
          child: Icon(icon, color: iconColor),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        centerTitle: true,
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
                  // ---------------------------------------------------------
                  // Appearance
                  // ---------------------------------------------------------
                  _buildSectionHeader(Icons.palette_outlined, 'Appearance'),
                  Card(
                    elevation: 0,
                    margin: EdgeInsets.zero,
                    color: theme.colorScheme.primaryContainer.withOpacity(0.5),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildCardHeader(
                            icon: Icons.brightness_6_outlined,
                            title: 'Theme',
                            subtitle: 'Choose how Pimenton looks',
                            avatarColor: theme.colorScheme.primary,
                            iconColor: theme.colorScheme.onPrimary,
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: SegmentedButton<ThemeMode>(
                              segments: const [
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.system,
                                  label: Text('System'),
                                  icon: Icon(Icons.brightness_auto),
                                ),
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.light,
                                  label: Text('Light'),
                                  icon: Icon(Icons.light_mode),
                                ),
                                ButtonSegment<ThemeMode>(
                                  value: ThemeMode.dark,
                                  label: Text('Dark'),
                                  icon: Icon(Icons.dark_mode),
                                ),
                              ],
                              selected: {_selectedThemeMode},
                              onSelectionChanged: (Set<ThemeMode> newSelection) {
                                _updateThemeMode(newSelection.first);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ---------------------------------------------------------
                  // Integrations
                  // ---------------------------------------------------------
                  _buildSectionHeader(Icons.extension_outlined, 'Integrations'),
                  Card(
                    elevation: 0,
                    margin: EdgeInsets.zero,
                    color: theme.colorScheme.tertiaryContainer.withOpacity(0.5),
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildCardHeader(
                            icon: Icons.dns,
                            title: 'Mealie Server',
                            subtitle: 'Sync your recipes with your self-hosted Mealie server',
                            avatarColor: theme.colorScheme.tertiary,
                            iconColor: theme.colorScheme.onTertiary,
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _mealieUrlController,
                            decoration: const InputDecoration(
                              labelText: 'Server URL',
                              hintText: 'https://mealie.local',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (val) {
                              StorageService.instance.saveMealieServerUrl(val);
                            },
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: _mealieTokenController,
                            obscureText: true,
                            decoration: const InputDecoration(
                              labelText: 'API Token (Optional)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            onChanged: (val) {
                              StorageService.instance.saveMealieApiToken(val);
                            },
                          ),
                          const SizedBox(height: 16),
                          _isLoading
                              ? const Center(child: CircularProgressIndicator())
                              : FilledButton.icon(
                                  onPressed: _connectToMealie,
                                  icon: const Icon(Icons.link),
                                  label: const Text('Connect'),
                                ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // ---------------------------------------------------------
                  // About
                  // ---------------------------------------------------------
                  _buildSectionHeader(Icons.info_outline, 'About'),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    elevation: 2,
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: _buildCardHeader(
                        icon: Icons.restaurant_menu,
                        title: 'Pimenton',
                        subtitle: 'Version 1.0.0',
                        avatarColor: theme.colorScheme.primaryContainer,
                        iconColor: theme.colorScheme.onPrimaryContainer,
                      ),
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
}