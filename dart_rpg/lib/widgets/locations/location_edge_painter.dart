import 'package:material_ui/material_ui.dart';
import '../../models/location.dart';
import 'graph/location_graph_style.dart';

/// A connection between two locations on the graph. Undirected.
@immutable
class LocationEdge {
  final String sourceId;
  final String targetId;

  const LocationEdge(this.sourceId, this.targetId);

  @override
  bool operator ==(Object other) =>
      other is LocationEdge &&
      ((other.sourceId == sourceId && other.targetId == targetId) ||
          (other.sourceId == targetId && other.targetId == sourceId));

  @override
  int get hashCode => sourceId.hashCode ^ targetId.hashCode;
}

/// Draws the connections between location nodes, coloured by segment.
///
/// [nodePositions] is read at paint time and is usually updated in place;
/// pass the graph controller as [repaint] so moves repaint the edges.
class LocationEdgePainter extends CustomPainter {
  final List<LocationEdge> edges;
  final Map<String, Offset> nodePositions;
  final Map<String, Location> locationMap;
  final double strokeWidth;
  final bool useShadow;
  final bool enhancedGlow;

  LocationEdgePainter({
    required this.edges,
    required this.nodePositions,
    required this.locationMap,
    this.strokeWidth = 2.0,
    this.useShadow = true,
    this.enhancedGlow = false,
    super.repaint,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final shadowPaint = Paint()
      ..color = Colors.black.withAlpha(51)
      ..strokeWidth = strokeWidth + 1.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (final edge in edges) {
      final sourcePosition = nodePositions[edge.sourceId];
      final targetPosition = nodePositions[edge.targetId];
      final sourceLocation = locationMap[edge.sourceId];
      final targetLocation = locationMap[edge.targetId];
      if (sourcePosition == null ||
          targetPosition == null ||
          sourceLocation == null ||
          targetLocation == null) {
        continue;
      }

      final source = LocationGraphStyle.nodeCentreOnCanvas(sourcePosition);
      final target = LocationGraphStyle.nodeCentreOnCanvas(targetPosition);

      if (useShadow) {
        canvas.drawLine(
          source.translate(1, 1),
          target.translate(1, 1),
          shadowPaint,
        );
      }

      final color = LocationGraphStyle.edgeColor(
        sourceLocation.segment,
        targetLocation.segment,
      );
      paint.color = enhancedGlow ? Color.lerp(color, Colors.white, 0.2)! : color;
      canvas.drawLine(source, target, paint);
    }
  }

  @override
  bool shouldRepaint(LocationEdgePainter oldDelegate) {
    // Positions and locations change in place, so identity checks can't
    // see every change; repaint whenever the widget rebuilds.
    return true;
  }
}
