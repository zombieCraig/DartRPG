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

  /// Two taps on the same node within this time count as a double tap.
  static const Duration doubleTapWindow = Duration(milliseconds: 350);

  String? _lastTapId;
  DateTime? _lastTapTime;

  /// Handles a node tap: selects at once, and a second quick tap on the
  /// same node edits it. Detected here rather than with onDoubleTap, which
  /// would hold back every single tap until the double-tap time ran out.
  void handleNodeTap(String locationId, {DateTime? now}) {
    final time = now ?? DateTime.now();
    final last = _lastTapTime;
    if (_lastTapId == locationId &&
        last != null &&
        time.difference(last) <= doubleTapWindow) {
      _lastTapId = null;
      _lastTapTime = null;
      controller.onLocationEdit?.call(locationId);
      return;
    }
    _lastTapId = locationId;
    _lastTapTime = time;
    controller.onLocationTap?.call(locationId);
  }

  /// Handles the end of a pinch or pan
  void handleScaleChanged() {
    controller.onScaleChanged?.call(controller.scale);
  }
}
