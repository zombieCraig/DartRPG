import 'package:dart_rpg/widgets/common/legacy_material_bridge.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// flutter_markdown_plus still uses package:flutter/material.dart, whose theme
// is a separate type from material_ui's. The bridge must hand it the app's
// theme so Markdown text follows light and dark mode.
void main() {
  Future<Color?> markdownTextColor(WidgetTester tester, ThemeMode mode,
      {bool selectable = false}) async {
    MarkdownStyleSheet? sheet;
    final light = ThemeData(brightness: Brightness.light);
    final dark = ThemeData(brightness: Brightness.dark);
    await tester.pumpWidget(MaterialApp(
      theme: light,
      darkTheme: dark,
      themeMode: mode,
      builder: (context, child) => LegacyMaterialBridge(child: child!),
      home: Scaffold(
        body: Builder(
          builder: (context) => MarkdownBody(
            data: 'Hello **world**',
            styleSheet: sheet = markdownStyleSheetOf(context),
            selectable: selectable,
          ),
        ),
      ),
    ));
    return sheet!.p!.color;
  }

  testWidgets('Markdown text uses the dark theme in dark mode',
      (tester) async {
    final color = await markdownTextColor(tester, ThemeMode.dark);
    expect(color, ThemeData(brightness: Brightness.dark).colorScheme.onSurface);
  });

  testWidgets('Markdown text uses the light theme in light mode',
      (tester) async {
    final color = await markdownTextColor(tester, ThemeMode.light);
    expect(
        color, ThemeData(brightness: Brightness.light).colorScheme.onSurface);
  });

  testWidgets('selectable Markdown can open its text menu', (tester) async {
    await markdownTextColor(tester, ThemeMode.dark, selectable: true);
    await tester.longPress(find.byType(EditableText).first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
