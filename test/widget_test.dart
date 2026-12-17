import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pimenton/main.dart';
import 'package:pimenton/screens/settings_screen.dart';

void main() {
  testWidgets('RecipeApp builds and displays HomeScreen title', (WidgetTester tester) async {
    await tester.pumpWidget(const RecipeApp());
    expect(find.text('My Recipe Books'), findsOneWidget);
  });

  testWidgets('SettingsScreen displays theme choice options', (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsScreen(),
      ),
    );

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
  });
}
