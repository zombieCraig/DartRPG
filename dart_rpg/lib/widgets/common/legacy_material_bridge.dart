// flutter_markdown_plus still builds on package:flutter/material.dart, whose
// ThemeData is a different type from material_ui's. This file is the one
// place the app touches the legacy library. Remove it once
// flutter_markdown_plus moves to material_ui.
// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart' as legacy show Theme;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:material_ui/material_ui.dart';

/// Gives widgets that still use package:flutter/material.dart (Markdown) the
/// app's theme and Material localizations. Wraps the whole app, so dialogs
/// and every route get it too.
class LegacyMaterialBridge extends StatelessWidget {
  const LegacyMaterialBridge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      MaterialUiCompatibilityBridge(child: child);
}

/// The app theme as a Markdown style sheet.
///
/// Reads the legacy theme that [LegacyMaterialBridge] provides, so it follows
/// light and dark mode.
MarkdownStyleSheet markdownStyleSheetOf(BuildContext context) =>
    MarkdownStyleSheet.fromTheme(legacy.Theme.of(context));
