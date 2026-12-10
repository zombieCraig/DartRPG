import 'package:material_ui/material_ui.dart';
import '../../../models/location.dart';
import 'location_graph_controller.dart';

/// Turns user input on the location graph into controller calls.
class LocationInteractionHandler {
  /// The graph controller
  final LocationGraphController controller;

  /// How much one press of a zoom button zooms.
  static const double zoomStep = 1.25;

  bool _isDragging = false;

  LocationInteractionHandler({required this.controller});

  /// Zooms in around the centre of the visible area
  void zoomIn(Size viewportSize) => controller.zoomBy(zoomStep, viewportSize);

  /// Zooms out around the centre of the visible area
  void zoomOut(Size viewportSize) =>
      controller.zoomBy(1 / zoomStep, viewportSize);

  /// Handles fit to screen action
  void fitToScreen(BuildContext context, Size size, List<Location> locations) {
    controller.fitToScreen(context, size, locations);
  }

  /// Handles node drag start
  void handleNodeDragStart(String locationId) {
    _isDragging = true;
  }

  /// Handles node drag update. [details] is in graph coordinates: the
  /// gesture detector sits inside the InteractiveViewer.
  void handleNodeDragUpdate(String locationId, DragUpdateDetails details) {
    if (!_isDragging) handleNodeDragStart(locationId);
    controller.moveNodeBy(locationId, details.delta);
  }

  /// Handles node drag end: saves the moved node.
  void handleNodeDragEnd(String locationId, DragEndDetails details) {
    if (!_isDragging) return;
    _isDragging = false;
    controller.saveCurrentPositions();
  }

  /// Handles node tap
  void handleNodeTap(String locationId) {
    controller.onLocationTap?.call(locationId);
  }

  /// Handles node double tap for editing
  void handleNodeDoubleTap(String locationId) {
    controller.onLocationEdit?.call(locationId);
  }

  /// Handles the end of a pinch or pan
  void handleScaleChanged() {
    controller.onScaleChanged?.call(controller.scale);
  }
}
