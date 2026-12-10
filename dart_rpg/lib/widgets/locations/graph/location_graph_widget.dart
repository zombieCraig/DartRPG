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

/// A widget for displaying a graph of locations
class LocationGraphWidget extends StatefulWidget {
  /// The list of locations to display
  final List<Location> locations;

  /// Callback when a location is tapped
  final Function(String locationId) onLocationTap;

  /// Callback when a location is double-tapped for editing
  final Function(String locationId) onLocationEdit;

  /// Callback when a location is moved
  final Function(String locationId, double x, double y) onLocationMoved;

  /// Callback when several locations are moved at once (one save). When
  /// null, [onLocationMoved] is called for each.
  final void Function(Map<String, Offset> positions)? onLocationsMoved;

  /// Callback when the zoom level changes
  final Function(double scale)? onScaleChanged;

  /// The search query to highlight matching locations
  final String? searchQuery;

  /// The ID of the location to focus on
  final String? focusLocationId;

  /// The game instance
  final Game? game;

  const LocationGraphWidget({
    super.key,
    required this.locations,
    required this.onLocationTap,
    required this.onLocationEdit,
    required this.onLocationMoved,
    this.onLocationsMoved,
    this.onScaleChanged,
    this.searchQuery,
    this.focusLocationId,
    this.game,
  });

  @override
  LocationGraphWidgetState createState() => LocationGraphWidgetState();
}

class LocationGraphWidgetState extends State<LocationGraphWidget>
    with TickerProviderStateMixin {
  late final LocationGraphController _controller;
  late final LocationInteractionHandler _interactionHandler;

  /// Rig node glow, 0 to 1.
  late final AnimationController _rigPulse;

  /// Grid background brightness pulse and travelling data packets.
  late final AnimationController _gridPulse;
  late final AnimationController _dataFlow;
  late final Animation<double> _gridPulseCurve;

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
      final size = _viewportSize;
      if (widget.focusLocationId != null) {
        _controller.focusOnLocation(widget.focusLocationId!, context, size);
      } else if (widget.locations.isNotEmpty) {
        _controller.fitToScreen(context, size, widget.locations);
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

    if (widget.focusLocationId != null &&
        widget.focusLocationId != oldWidget.focusLocationId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _controller.focusOnLocation(widget.focusLocationId!, context, _viewportSize);
      });
    }
  }

  @override
  void dispose() {
    _rigPulse.dispose();
    _gridPulse.dispose();
    _dataFlow.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The size of the visible graph area.
  Size get _viewportSize => _graphKey.currentContext?.size ?? Size.zero;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildToolbar(),
        Expanded(
          key: _graphKey,
          child: _buildGraphView(),
        ),
      ],
    );
  }

  Widget _buildToolbar() {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.all(8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            icon: const Icon(Icons.zoom_in),
            onPressed: () => _interactionHandler.zoomIn(_viewportSize),
            tooltip: 'Zoom in',
          ),
          IconButton(
            icon: const Icon(Icons.zoom_out),
            onPressed: () => _interactionHandler.zoomOut(_viewportSize),
            tooltip: 'Zoom out',
          ),
          IconButton(
            icon: const Icon(Icons.fit_screen),
            onPressed: () => _interactionHandler.fitToScreen(
                context, _viewportSize, widget.locations),
            tooltip: 'Fit to screen',
          ),
          IconButton(
            icon: const Icon(Icons.auto_fix_high),
            onPressed: widget.locations.length < 2 ? null : _tidy,
            tooltip: 'Tidy layout',
          ),
          IconButton(
            icon: const Icon(Icons.grid_3x3),
            color: _showHackerGrid ? primary : null,
            onPressed: () {
              setState(() => _showHackerGrid = !_showHackerGrid);
              _updateAnimations();
            },
            tooltip: _showHackerGrid
                ? 'Hide grid background'
                : 'Show grid background',
          ),
        ],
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
              RepaintBoundary(
                child: _showHackerGrid
                    ? CustomPaint(
                        size: canvas,
                        painter: HackerGridPainter(
                          pulseAnimation: _reduceMotion ? null : _gridPulseCurve,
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

              // Edges and nodes rebuild only when the controller reports
              // moved nodes.
              Positioned.fill(
                child: RepaintBoundary(
                  child: ListenableBuilder(
                    listenable: _controller,
                    builder: (context, _) => Stack(
                      children: [
                        Positioned.fill(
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

      nodes.add(Positioned(
        key: ValueKey(location.id),
        left: position.dx + LocationGraphStyle.canvasHalf,
        top: position.dy + LocationGraphStyle.canvasHalf,
        child: GestureDetector(
          onTap: () => _interactionHandler.handleNodeTap(location.id),
          onDoubleTap: () => _interactionHandler.handleNodeDoubleTap(location.id),
          onPanStart: (_) => _interactionHandler.handleNodeDragStart(location.id),
          onPanUpdate: (details) =>
              _interactionHandler.handleNodeDragUpdate(location.id, details),
          onPanEnd: (details) =>
              _interactionHandler.handleNodeDragEnd(location.id, details),
          child: LocationNodeWidget(
            location: location,
            isHighlighted: isHighlighted,
            isFocused: widget.focusLocationId == location.id,
            isRig: isRig,
            pulse: _reduceMotion ? null : _rigPulse,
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
    _controller.fitToScreen(context, _viewportSize, widget.locations);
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
