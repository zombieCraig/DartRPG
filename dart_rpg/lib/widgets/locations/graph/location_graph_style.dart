import 'package:material_ui/material_ui.dart';
import '../../../models/location.dart';

/// Sizes, colours and labels shared by the location graph's nodes and
/// edges, so the two always agree.
abstract final class LocationGraphStyle {
  /// Width and height of every node. A location's saved position is the
  /// top-left corner of its node; edges meet at the centre.
  static const double nodeSize = 48.0;

  /// Half of [nodeSize]: add to a position to get the node's centre.
  static const double nodeRadius = nodeSize / 2;

  /// Width and height of the canvas the graph is drawn on.
  static const double canvasSize = 2000.0;

  /// Half of [canvasSize]: graph position (0, 0) is drawn at this offset.
  static const double canvasHalf = canvasSize / 2;

  /// How far from (0, 0) a node may be placed on either axis.
  static const double positionLimit = 950.0;

  /// The centre of a node whose top-left corner is at [position], in
  /// canvas coordinates.
  static Offset nodeCentreOnCanvas(Offset position) => Offset(
        position.dx + canvasHalf + nodeRadius,
        position.dy + canvasHalf + nodeRadius,
      );

  /// Keeps a graph position within [positionLimit].
  static Offset clampPosition(Offset position) => Offset(
        position.dx.clamp(-positionLimit, positionLimit),
        position.dy.clamp(-positionLimit, positionLimit),
      );

  /// Edge colour for a segment. Brighter than [LocationSegment.color] so
  /// GovNet and DarkNet stay visible against the dark background.
  static Color segmentEdgeColor(LocationSegment segment) {
    switch (segment) {
      case LocationSegment.core:
        return Colors.green.shade400.withAlpha(204);
      case LocationSegment.corpNet:
        return Colors.yellow.shade600.withAlpha(204);
      case LocationSegment.govNet:
        return Colors.blue.shade300.withAlpha(204);
      case LocationSegment.darkNet:
        return Colors.purple.shade300.withAlpha(204);
    }
  }

  /// Colour of an edge between two segments: the segment's colour, or an
  /// even blend when they differ.
  static Color edgeColor(LocationSegment a, LocationSegment b) {
    if (a == b) return segmentEdgeColor(a);
    return Color.lerp(segmentEdgeColor(a), segmentEdgeColor(b), 0.5)!;
  }

  /// Short label for a node: the first two letters of a one-word name, or
  /// the initials of up to three words.
  static String initials(String name) {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (words.isEmpty) return '';
    if (words.length == 1) {
      final word = words.first;
      return word.substring(0, word.length < 2 ? word.length : 2);
    }
    return words.take(3).map((w) => w[0]).join();
  }

  /// Black or white, whichever reads better on [background].
  static Color textColorOn(Color background) =>
      background.computeLuminance() > 0.5 ? Colors.black : Colors.white;
}
