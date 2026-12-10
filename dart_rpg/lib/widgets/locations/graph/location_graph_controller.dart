import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:collection/collection.dart';
import '../../../models/location.dart';
import '../../../models/game.dart';
import '../location_edge_painter.dart';
import 'location_graph_style.dart';
import 'tidy_layout.dart';

/// Holds the location graph's node positions, edges and view transform.
///
/// Notifies listeners whenever node positions change (dragging, tidying),
/// so only the parts of the graph that draw nodes and edges need to
/// rebuild. [buildGraph] does not notify: it runs while the widget builds.
class LocationGraphController extends ChangeNotifier {
  /// Smallest zoom level, shared with the InteractiveViewer.
  static const double minScale = 0.1;

  /// Largest zoom level, shared with the InteractiveViewer.
  static const double maxScale = 3.0;

  /// Node positions by location id: the top-left corner of each node, in
  /// graph coordinates with (0, 0) at the centre of the canvas.
  final Map<String, Offset> positions = {};

  /// Connections between locations, one per connected pair.
  final List<LocationEdge> edges = [];

  /// The transformation controller for the interactive viewer
  final TransformationController transformationController =
      TransformationController();

  /// The game instance
  Game? game;

  /// Callback when a location is tapped
  final Function(String locationId)? onLocationTap;

  /// Callback when a location is double-tapped for editing
  final Function(String locationId)? onLocationEdit;

  /// Callback when a location is moved
  final Function(String locationId, double x, double y)? onLocationMoved;

  /// Callback when several locations are moved at once; saves them in one
  /// go. When null, [onLocationMoved] is called for each one instead.
  final void Function(Map<String, Offset> positions)? onLocationsMoved;

  /// Callback when the scale is changed
  final Function(double scale)? onScaleChanged;

  final TickerProvider _tickerProvider;

  /// The running move started by [moveNodesTo], if any.
  _Arrangement? _arrangement;

  /// Positions changed by dragging, waiting to be saved when the drag ends.
  final Map<String, Offset> _pendingSavePositions = {};

  bool _disposed = false;

  /// Runs [action] after the current frame, unless this controller has
  /// been disposed by then (the map can close within a frame).
  void _afterFrame(VoidCallback action) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) action();
    });
  }

  LocationGraphController({
    this.onLocationTap,
    this.onLocationEdit,
    this.onLocationMoved,
    this.onLocationsMoved,
    this.onScaleChanged,
    this.game,
    required TickerProvider tickerProvider,
  }) : _tickerProvider = tickerProvider;

  /// The current zoom level, read from the view so it stays in step with
  /// pinch zooming. Uses the x axis: getMaxScaleOnAxis would also count z.
  double get scale {
    final m = transformationController.value;
    return math.sqrt(m.entry(0, 0) * m.entry(0, 0) + m.entry(1, 0) * m.entry(1, 0));
  }

  /// Whether nodes are gliding to new positions right now.
  bool get isArranging => _arrangement != null;

  /// Rebuilds positions and edges from [locations]. Saved positions are
  /// kept; locations without one are laid out on a circle and saved after
  /// the frame.
  void buildGraph(List<Location> locations) {
    // Land any glide first; this runs mid-build, so save after the frame.
    _finishArrangement(duringBuild: true);
    positions.clear();
    edges.clear();

    for (final location in locations) {
      if (location.x != null && location.y != null) {
        positions[location.id] = Offset(location.x!, location.y!);
      }
    }
    _placeUnplacedOnCircle(locations);

    final seen = <LocationEdge>{};
    for (final location in locations) {
      for (final targetId in location.connectedLocationIds) {
        if (!positions.containsKey(targetId)) continue;
        final edge = LocationEdge(location.id, targetId);
        if (seen.add(edge)) edges.add(edge);
      }
    }
  }

  /// Tidies the layout of [locations] (see [tidyLayout]): nodes glide to
  /// their new places, or jump there when [animate] is false, and are saved
  /// in one batch. Completes with the previous positions, for undo.
  Future<Map<String, Offset>> tidy(List<Location> locations,
      {bool animate = true}) {
    final placed = locations.where((l) => positions.containsKey(l.id)).toList();
    return moveNodesTo(tidyLayout(placed, positions), animate: animate);
  }

  /// Moves nodes to [targets] (ids without a node are ignored), gliding
  /// unless [animate] is false, then saves them in one batch. A move still
  /// running is landed first. Completes with the positions the nodes had
  /// before, once the nodes arrive (or the move is cut short).
  Future<Map<String, Offset>> moveNodesTo(Map<String, Offset> targets,
      {bool animate = true}) async {
    _finishArrangement();

    final to = {
      for (final e in targets.entries)
        if (positions.containsKey(e.key)) e.key: e.value,
    };
    final from = {for (final id in to.keys) id: positions[id]!};
    if (to.isEmpty) return from;

    if (!animate) {
      positions.addAll(to);
      _commit(to);
      notifyListeners();
      return from;
    }

    final animation = AnimationController(
      vsync: _tickerProvider,
      duration: const Duration(milliseconds: 700),
    );
    final curve = CurvedAnimation(parent: animation, curve: Curves.easeInOutCubic);
    final arrangement = _arrangement = _Arrangement(animation, to);
    animation.addListener(() {
      for (final id in to.keys) {
        positions[id] = Offset.lerp(from[id], to[id], curve.value)!;
      }
      notifyListeners();
    });

    try {
      await animation.forward().orCancel;
    } on TickerCanceled {
      // Cut short: _finishArrangement has already landed the nodes.
    }
    if (identical(_arrangement, arrangement)) _finishArrangement();
    return from;
  }

  /// Lands a running [moveNodesTo] at its targets and saves them.
  void _finishArrangement({bool duringBuild = false}) {
    final arrangement = _arrangement;
    if (arrangement == null) return;
    _arrangement = null;
    arrangement.animation.dispose();
    positions.addAll(arrangement.targets);
    if (duringBuild) {
      // Saving notifies the GameProvider, which isn't allowed mid-build.
      _updateGameLocations(arrangement.targets);
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _reportMoved(arrangement.targets));
    } else {
      _commit(arrangement.targets);
      if (!_disposed) notifyListeners();
    }
  }

  /// Writes [moved] onto the game's locations and saves it.
  void _commit(Map<String, Offset> moved) {
    _updateGameLocations(moved);
    _reportMoved(moved);
  }

  /// Fits the graph to the screen
  void fitToScreen(BuildContext context, Size size, List<Location> locations) {
    if (size.width <= 0 || size.height <= 0 || locations.isEmpty) return;

    final rects = locations
        .map((l) => positions[l.id])
        .whereType<Offset>()
        .map((p) => p & const Size.square(LocationGraphStyle.nodeSize));
    if (rects.isEmpty) return;
    var bounds = rects.reduce((a, b) => a.expandToInclude(b));

    // Keep a lone node (or a tight cluster) from being zoomed right in.
    const minSpan = 400.0;
    bounds = Rect.fromCenter(
      center: bounds.center,
      width: math.max(bounds.width * 1.2, minSpan),
      height: math.max(bounds.height * 1.2, minSpan),
    );

    final newScale =
        (math.min(size.width / bounds.width, size.height / bounds.height) * 0.9)
            .clamp(minScale, maxScale);
    final centre = bounds.center.translate(
      LocationGraphStyle.canvasHalf,
      LocationGraphStyle.canvasHalf,
    );
    final matrix = _viewMatrix(size, centre, newScale);

    _afterFrame(() {
      transformationController.value = matrix;
      onScaleChanged?.call(newScale);
    });
  }

  /// Centres the view on a location, keeping the zoom level.
  void focusOnLocation(String locationId, BuildContext context, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final position = positions[locationId];
    if (position == null) return;

    final matrix = _viewMatrix(
      size,
      LocationGraphStyle.nodeCentreOnCanvas(position),
      scale,
    );
    _afterFrame(() => transformationController.value = matrix);
  }

  /// A view transform that shows canvas point [centre] in the middle of a
  /// viewport of [size], zoomed to [scale]. InteractiveViewer scales all
  /// three axes and reads its zoom with getMaxScaleOnAxis, so z is scaled
  /// too.
  static Matrix4 _viewMatrix(Size size, Offset centre, double scale) {
    return Matrix4.identity()
      ..setEntry(0, 0, scale)
      ..setEntry(1, 1, scale)
      ..setEntry(2, 2, scale)
      ..setEntry(0, 3, size.width / 2 - centre.dx * scale)
      ..setEntry(1, 3, size.height / 2 - centre.dy * scale);
  }

  /// Zooms by [factor] around the centre of the visible area, keeping the
  /// result between [minScale] and [maxScale].
  void zoomBy(double factor, Size viewportSize) {
    final current = scale;
    if (current <= 0) return;
    final target = (current * factor).clamp(minScale, maxScale);
    final step = target / current;
    if (step == 1.0) return;

    final focal = viewportSize.center(Offset.zero);
    final zoom = Matrix4.translationValues(focal.dx, focal.dy, 0)
      ..multiply(Matrix4.diagonal3Values(step, step, step))
      ..multiply(Matrix4.translationValues(-focal.dx, -focal.dy, 0));
    transformationController.value =
        zoom..multiply(transformationController.value);

    onScaleChanged?.call(target);
  }

  /// Checks if a location is the rig location
  bool isRigLocation(String locationId) =>
      game?.rigLocation?.id == locationId;

  /// Moves a node by [delta] (graph units) without saving; call
  /// [saveCurrentPositions] when the drag ends.
  void moveNodeBy(String locationId, Offset delta) {
    // Grabbing a node mid-glide lands the glide first.
    _finishArrangement();
    final position = positions[locationId];
    if (position == null) return;
    final moved = LocationGraphStyle.clampPosition(position + delta);
    positions[locationId] = moved;
    _pendingSavePositions[locationId] = moved;
    notifyListeners();
  }

  /// Saves positions changed by dragging, in one batch.
  void saveCurrentPositions() {
    if (_pendingSavePositions.isEmpty) return;
    final moved = Map<String, Offset>.of(_pendingSavePositions);
    _pendingSavePositions.clear();
    _commit(moved);
  }

  /// Writes positions straight onto the game's Location objects, so the
  /// graph agrees with them even before the save lands.
  void _updateGameLocations(Map<String, Offset> moved) {
    final locations = game?.locations;
    if (locations == null) return;
    moved.forEach((id, position) {
      final location = locations.firstWhereOrNull((l) => l.id == id);
      location?.updatePosition(position.dx, position.dy);
    });
  }

  /// Reports moved locations: in one batch when [onLocationsMoved] is set,
  /// otherwise one [onLocationMoved] call each.
  void _reportMoved(Map<String, Offset> moved) {
    if (moved.isEmpty) return;
    final batch = onLocationsMoved;
    if (batch != null) {
      batch(moved);
      return;
    }
    final single = onLocationMoved;
    if (single == null) return;
    moved.forEach((id, position) => single(id, position.dx, position.dy));
  }

  /// Places locations that have no position yet on a circle, grouped by
  /// segment, and saves those positions after the frame (this runs while
  /// the graph widget builds, when saving may not notify listeners).
  void _placeUnplacedOnCircle(List<Location> locations) {
    final unplaced =
        locations.where((l) => !positions.containsKey(l.id)).toList();
    if (unplaced.isEmpty) return;

    final bySegment = <LocationSegment, List<Location>>{};
    for (final location in unplaced) {
      bySegment.putIfAbsent(location.segment, () => []).add(location);
    }

    final radius = math.min(800.0, math.max(300.0, locations.length * 30.0));
    const segmentSpacing = 0.2; // radians between segments
    const minLocationSpacing = 0.3; // radians between locations
    final segmentAngle =
        (2 * math.pi - segmentSpacing * bySegment.length) / bySegment.length;

    final moved = <String, Offset>{};
    var segmentStart = 0.0;
    for (final segmentLocations in bySegment.values) {
      final count = segmentLocations.length;
      final step = math.max(segmentAngle / count, minLocationSpacing);
      final spiral = step * count > segmentAngle;

      for (var i = 0; i < count; i++) {
        // Spiral outwards when the segment's arc is too crowded.
        final angle = spiral
            ? segmentStart + i * segmentAngle / count
            : segmentStart + i * step;
        final r = spiral ? radius * (0.7 + 0.3 * i / count) : radius;
        final position = LocationGraphStyle.clampPosition(
          Offset(r * math.cos(angle), r * math.sin(angle)),
        );
        positions[segmentLocations[i].id] = position;
        moved[segmentLocations[i].id] = position;
      }
      segmentStart += segmentAngle;
    }

    // Saving still matters if the map closed meanwhile, so no _afterFrame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportMoved(moved));
  }

  @override
  void dispose() {
    // A glide cut short by closing the map still saves where it was going.
    _finishArrangement();
    _disposed = true;
    transformationController.dispose();
    super.dispose();
  }
}

/// A [LocationGraphController.moveNodesTo] in progress.
class _Arrangement {
  final AnimationController animation;
  final Map<String, Offset> targets;

  _Arrangement(this.animation, this.targets);
}
