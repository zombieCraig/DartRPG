import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Sizes dialog content to a preferred [width]/[height] but never larger than
/// the visible screen, so dialogs don't overflow on small phones, landscape
/// orientation, or when the on-screen keyboard is open.
class DialogBox extends StatelessWidget {
  final double width;
  final double height;
  final Widget child;

  const DialogBox({
    super.key,
    this.width = double.maxFinite,
    required this.height,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Leave room for the dialog title, actions and padding (~200px).
    final availableHeight =
        media.size.height - media.viewInsets.bottom - media.padding.vertical - 200;
    return SizedBox(
      width: width,
      height: math.max(160, math.min(height, availableHeight)),
      child: child,
    );
  }
}
