import 'package:material_ui/material_ui.dart';

enum SnackType { info, success, warning, error }

/// Shows a theme-aware SnackBar. Use this instead of building SnackBars with
/// hardcoded colors so messages stay readable in both light and dark themes.
void showAppSnackBar(
  BuildContext context,
  String message, {
  SnackType type = SnackType.info,
  Duration duration = const Duration(seconds: 4),
  SnackBarAction? action,
}) {
  final scheme = Theme.of(context).colorScheme;
  final (Color? background, Color? foreground) = switch (type) {
    SnackType.info => (null, null),
    SnackType.success => (scheme.primaryContainer, scheme.onPrimaryContainer),
    SnackType.warning => (scheme.tertiaryContainer, scheme.onTertiaryContainer),
    SnackType.error => (scheme.error, scheme.onError),
  };

  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        message,
        style: foreground != null ? TextStyle(color: foreground) : null,
      ),
      backgroundColor: background,
      duration: duration,
      action: action,
    ),
  );
}
