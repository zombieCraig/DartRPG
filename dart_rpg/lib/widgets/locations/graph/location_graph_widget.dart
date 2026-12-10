import 'package:material_ui/material_ui.dart';
import '../../../models/location.dart';
import '../../../models/game.dart';
import '../../common/app_snackbar.dart';
import '../../hacker_grid_painter.dart';
import '../location_edge_painter.dart';
import '../location_node_widget.dart';
import 'location_graph_controller.dart';
import 'location_graph_style.dart';
import 'location_interaction_handler.dart';

/// A pannable, zoomable map of locations and their connections.
///
/// Selecting a location only highlights it; the view moves only when asked
/// to, through [LocationGraphWidgetState.centerOn] and
/// [LocationGraphWidgetState.fitTo] (reach them with a GlobalKey).
class LocationGraphWidget extends StatefulWidget {
  /// The list of locations to display
  final List<Location> locations;

  /// Called when a location is tapped
  final Function(String locationId) onLocationTap;

  /// Called when a location is tapped twice in quick succession (after
  /// [onLocationTap] for the first tap)
  final Function(String locationId) onLocationEdit;

  /// Called when a location is long-pressed
  final Function(String locationId)? onLocationLongPress;

  /// Called when empty map is tapped
  final VoidCallback? onBackgroundTap;

  /// Callback when a location is moved
  final Function(String locationId, double x, double y) onLocationMoved;

  /// Callback when several locations are moved at once (one save). When
  /// null, [onLocationMoved] is called for each.
  final void Function(Map<String, Offset> positions)? onLocationsMoved;

  /// Callback when the zoom level changes
  final Function(double scale)? onScaleChanged;

  /// The search query; matching locations get a bright border
  final String? searchQuery;

  /// The selected location, drawn highlighted
  final String? selectedLocationId;

  /// Locations drawn faded (search misses, invalid connection targets)
  final Set<String> dimmedLocationIds;

  /// A location to centre on when the map first opens; otherwise the whole
  /// graph is fitted to the screen
  final String? initialFocusLocationId;

  /// The game instance
  final Game? game;

  const LocationGraphWidget({
    super.key,
    required this.locations,
    required this.onLocationTap,
    required this.onLocationEdit,
    required this.onLocationMoved,
    this.onLocationLongPress,
    this.onBackgroundTap,
    this.onLocationsMoved,
    this.onScaleChanged,
    this.searchQuery,
    this.selectedLocationId,
    this.dimmedLocationIds = const {},
    this.initialFocusLocationId,
    this.game,
  });

  @override
  LocationGraphWidgetState createState() => LocationGraphWidgetState();
}

class LocationGraphWidgetState extends State<LocationGraphWidget>
    with TickerProviderStateMixin {
  /// Below this zoom level the names under nodes are hidden.
  static const double labelMinScale = 0.45;

  /// Width of the name under a node.
  static const double labelWidth = 140.0;

  late final LocationGraphController _controller;
  late final LocationInteractionHandler _interactionHandler;

  /// Rig node glow, 0 to 1.
  late final AnimationController _rigPulse;

  /// Grid background brightness pulse and travelling data packets.
  late final AnimationController _gridPulse;
  late final AnimationController _dataFlow;
  late final Animation<double> _gridPulseCurve;

  /// Whether names under nodes are shown (zoomed in far enough).
  final ValueNotifier<bool> _labelsVisible = ValueNotifier(true);

  bool _showHackerGrid = true;

  /// Whether the platform asks for reduced motion.
  bool _reduceMotion = false;

  final GlobalKey _graphKey = GlobalKey();

  /// The location ids and connections the graph was last built from.
  String _builtSignature = '';

  @override
  void initState() {
    super.initState();

    _controller = LocationGraphController(
      onLocationTap: widget.onLocationTap,
      onLocationEdit: widget.onLocationEdit,
      onLocationMoved: widget.onLocationMoved,
      onLocationsMoved: widget.onLocationsMoved,
      onScaleChanged: widget.onScaleChanged,
      game: widget.game,
      tickerProvider: this,
    );
    _interactionHandler = LocationInteractionHandler(controller: _controller);
    _controller.transformationController.addListener(_updateLabelVisibility);

    _builtSignature = _graphSignature(widget.locations);
    _controller.buildGraph(widget.locations);

    _rigPulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _gridPulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
    _gridPulseCurve = CurvedAnimation(parent: _gridPulse, curve: Curves.easeInOut);
    _dataFlow = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final focusId = widget.initialFocusLocationId;
      if (focusId != null) {
        centerOn(focusId);
      } else {
        fitTo();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _updateAnimations();
  }

  /// Runs the decorative animations only when they are visible and the
  /// platform hasn't asked for reduced motion.
  void _updateAnimations() {
    void run(AnimationController c, bool on, {bool reverse = false}) {
      if (on && !c.isAnimating) {
        c.repeat(reverse: reverse);
      } else if (!on && c.isAnimating) {
        c.stop();
      }
    }

    final rigId = widget.game?.rigLocation?.id;
    final hasRig = rigId != null && widget.locations.any((l) => l.id == rigId);
    run(_rigPulse, hasRig && !_reduceMotion, reverse: true);
    run(_gridPulse, _showHackerGrid && !_reduceMotion, reverse: true);
    run(_dataFlow, _showHackerGrid && !_reduceMotion);
  }

  void _updateLabelVisibility() {
    _labelsVisible.value = _controller.scale >= labelMinScale;
  }

  /// Describes the locations and their connections, so a change to either
  /// can be spotted even when the same list object is passed again.
  static String _graphSignature(List<Location> locations) {
    final buffer = StringBuffer();
    for (final location in locations) {
      final connections = [...location.connectedLocationIds]..sort();
      buffer
        ..write(location.id)
        ..write(':')
        ..write(connections.join(','))
        ..write(';');
    }
    return buffer.toString();
  }

  @override
  void didUpdateWidget(LocationGraphWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.game = widget.game;
    _updateAnimations();

    // Rebuild the graph when locations or connections change. The caller
    // usually passes the same (mutated) list each time, so compare against
    // what the graph was last built from rather than oldWidget.locations.
    final signature = _graphSignature(widget.locations);
    if (signature != _builtSignature) {
      _builtSignature = signature;
      _controller.buildGraph(widget.locations);
    }
  }

  @override
  void dispose() {
    _controller.transformationController.removeListener(_updateLabelVisibility);
    _labelsVisible.dispose();
    _rigPulse.dispose();
    _gridPulse.dispose();
    _dataFlow.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The size of the visible graph area.
  Size get _viewportSize => _graphKey.currentContext?.size ?? Size.zero;

  /// Centres the view on a location, keeping the zoom level.
  void centerOn(String locationId) {
    _controller.focusOnLocation(locationId, context, _viewportSize);
  }

  /// Zooms the view to show [locations], or every location when null.
  void fitTo([Iterable<Location>? locations]) {
    final shown = (locations ?? widget.locations).toList();
    if (shown.isEmpty) return;
    _controller.fitToScreen(context, _viewportSize, shown);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          key: _graphKey,
          child: _buildGraphView(),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: _buildControls(),
        ),
      ],
    );
  }

  /// Map controls, floating over the top-right corner.
  Widget _buildControls() {
    final scheme = Theme.of(context).colorScheme;
    Widget button(IconData icon, String tooltip, VoidCallback? onPressed,
            {bool active = false}) =>
        IconButton(
          icon: Icon(icon),
          tooltip: tooltip,
          color: active ? scheme.primary : null,
          visualDensity: VisualDensity.compact,
          onPressed: onPressed,
        );

    return Material(
      color: scheme.surface.withAlpha(220),
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            button(Icons.zoom_in, 'Zoom in',
                () => _interactionHandler.zoomIn(_viewportSize)),
            button(Icons.zoom_out, 'Zoom out',
                () => _interactionHandler.zoomOut(_viewportSize)),
            button(Icons.fit_screen, 'Fit to screen', () => fitTo()),
            button(Icons.auto_fix_high, 'Tidy layout',
                widget.locations.length < 2 ? null : _tidy),
            button(
              Icons.grid_3x3,
              _showHackerGrid ? 'Hide grid background' : 'Show grid background',
              () {
                setState(() => _showHackerGrid = !_showHackerGrid);
                _updateAnimations();
              },
              active: _showHackerGrid,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGraphView() {
    const canvas = Size.square(LocationGraphStyle.canvasSize);

    return InteractiveViewer(
      constrained: false,
      boundaryMargin: const EdgeInsets.all(double.infinity),
      minScale: LocationGraphController.minScale,
      maxScale: LocationGraphController.maxScale,
      transformationController: _controller.transformationController,
      onInteractionEnd: (_) => _interactionHandler.handleScaleChanged(),
      child: SizedBox.fromSize(
        size: canvas,
        child: ClipRect(
          child: Stack(
            children: [
              // Background on its own layer: its animation repaints only it.
              // Tapping it (empty map) clears the selection.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onBackgroundTap,
                child: RepaintBoundary(
                  child: _showHackerGrid
                      ? CustomPaint(
                          size: canvas,
                          painter: HackerGridPainter(
                            pulseAnimation:
                                _reduceMotion ? null : _gridPulseCurve,
                            flowAnimation: _reduceMotion ? null : _dataFlow,
                            primaryColor: const Color(0xFF00FFFF),
                            secondaryColor: const Color(0xFF00FF88),
                            gridSpacing: 40.0,
                            showDataFlow: true,
                          ),
                        )
                      : ColoredBox(
                          color: Colors.black.withAlpha(217),
                          child: SizedBox.fromSize(size: canvas),
                        ),
                ),
              ),

              // Edges, names and nodes rebuild only when nodes move or the
              // names are shown or hidden.
              Positioned.fill(
                child: RepaintBoundary(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([_controller, _labelsVisible]),
                    builder: (context, _) => Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: LocationEdgePainter(
                                edges: _controller.edges,
                                nodePositions: _controller.positions,
                                locationMap: {
                                  for (final l in widget.locations) l.id: l,
                                },
                                strokeWidth: _showHackerGrid ? 2.5 : 3.5,
                                enhancedGlow: !_showHackerGrid,
                              ),
                            ),
                          ),
                        ),
                        if (_labelsVisible.value) ..._buildLabels(),
                        ..._buildNodes(),
                      ],
                    ),
                  ),
                ),
              ),

              // Marks graph position (0, 0) to help with orientation.
              Positioned(
                left: LocationGraphStyle.canvasHalf - 5,
                top: LocationGraphStyle.canvasHalf - 5,
                child: IgnorePointer(
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha(128),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Location names, centred under their nodes.
  List<Widget> _buildLabels() {
    final labels = <Widget>[];
    for (final location in widget.locations) {
      final position = _controller.positions[location.id];
      if (position == null) continue;
      final dimmed = widget.dimmedLocationIds.contains(location.id);
      final selected = widget.selectedLocationId == location.id;

      labels.add(Positioned(
        key: ValueKey('label-${location.id}'),
        left: position.dx +
            LocationGraphStyle.canvasHalf +
            LocationGraphStyle.nodeRadius -
            labelWidth / 2,
        top: position.dy +
            LocationGraphStyle.canvasHalf +
            LocationGraphStyle.nodeSize +
            4,
        width: labelWidth,
        child: IgnorePointer(
          child: Opacity(
            opacity: dimmed ? 0.3 : 1.0,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withAlpha(selected ? 220 : 160),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  location.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
    }
    return labels;
  }

  List<Widget> _buildNodes() {
    final query = widget.searchQuery?.toLowerCase() ?? '';
    final nodes = <Widget>[];

    for (final location in widget.locations) {
      final position = _controller.positions[location.id];
      if (position == null) continue;

      final isHighlighted = query.isNotEmpty &&
          (location.name.toLowerCase().contains(query) ||
              (location.description?.toLowerCase().contains(query) ?? false));
      final isRig = _controller.isRigLocation(location.id);
      final dimmed = widget.dimmedLocationIds.contains(location.id);

      Widget node = LocationNodeWidget(
        location: location,
        isHighlighted: isHighlighted,
        isFocused: widget.selectedLocationId == location.id,
        isRig: isRig,
        pulse: _reduceMotion ? null : _rigPulse,
      );
      if (dimmed) node = Opacity(opacity: 0.3, child: node);

      nodes.add(Positioned(
        key: ValueKey(location.id),
        left: position.dx + LocationGraphStyle.canvasHalf,
        top: position.dy + LocationGraphStyle.canvasHalf,
        child: GestureDetector(
          onTap: () => _interactionHandler.handleNodeTap(location.id),
          onLongPress: widget.onLocationLongPress == null
              ? null
              : () => widget.onLocationLongPress!(location.id),
          onPanStart: (_) => _interactionHandler.handleNodeDragStart(location.id),
          onPanUpdate: (details) =>
              _interactionHandler.handleNodeDragUpdate(location.id, details),
          onPanEnd: (details) =>
              _interactionHandler.handleNodeDragEnd(location.id, details),
          child: Semantics(
            button: true,
            label: location.name,
            child: node,
          ),
        ),
      ));
    }
    return nodes;
  }

  /// Tidies the layout, fits it on screen and offers to undo.
  Future<void> _tidy() async {
    if (_controller.isArranging) return;
    final previous =
        await _controller.tidy(widget.locations, animate: !_reduceMotion);
    if (!mounted) return;
    fitTo();
    showAppSnackBar(
      context,
      'Layout tidied',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => _restore(previous),
      ),
    );
  }

  /// Puts nodes back where they were before a tidy. Still saves if the map
  /// has closed since.
  void _restore(Map<String, Offset> previous) {
    if (mounted) {
      _controller.moveNodesTo(previous, animate: !_reduceMotion);
      return;
    }
    final batch = widget.onLocationsMoved;
    if (batch != null) {
      batch(previous);
    } else {
      previous.forEach((id, p) => widget.onLocationMoved(id, p.dx, p.dy));
    }
  }
}
