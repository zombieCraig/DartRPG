import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/game_provider.dart';
import '../models/location.dart';
import '../widgets/locations/graph/index.dart';
import '../widgets/locations/location_service.dart';
import '../widgets/locations/location_dialog.dart';
import '../widgets/locations/location_details_panel.dart';
import '../widgets/locations/location_list_view.dart';
import '../widgets/common/app_snackbar.dart';
import '../widgets/common/empty_state_widget.dart';
import '../widgets/common/search_text_field.dart';

class LocationScreen extends StatefulWidget {
  final String gameId;

  const LocationScreen({super.key, required this.gameId});

  @override
  LocationScreenState createState() => LocationScreenState();
}

class LocationScreenState extends State<LocationScreen> {
  bool _showListView = false;
  String _searchQuery = '';

  /// The location whose details panel is open.
  String? _selectedId;

  /// While set, the next location tapped is connected to this one.
  String? _connectFromId;

  /// A location to centre on when the map next opens (e.g. after picking
  /// one in the list view).
  String? _pendingFocusId;

  final TextEditingController _searchController = TextEditingController();
  final GlobalKey<LocationGraphWidgetState> _graphKey = GlobalKey();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  LocationService get _service =>
      LocationService(gameProvider: context.read<GameProvider>());

  @override
  Widget build(BuildContext context) {
    return Selector<GameProvider, int>(
      selector: (_, gp) => gp.currentGame?.locations.length ?? 0,
      builder: (context, locationCount, _) {
        final gameProvider = context.read<GameProvider>();
        final currentGame = gameProvider.currentGame;

        if (currentGame == null) {
          return const Center(child: Text('No game selected'));
        }

        final locationService = LocationService(gameProvider: gameProvider);
        final filteredLocations =
            locationService.getFilteredLocations(_searchQuery);

        return Scaffold(
          body: Column(
            children: [
              _buildHeader(locationService),
              if (_searchQuery.isNotEmpty)
                _buildSearchSummary(filteredLocations),
              Expanded(
                child: currentGame.locations.isEmpty
                    ? EmptyStateWidget(
                        message: 'No locations yet',
                        actionLabel: 'Create Location',
                        onAction: () => _createLocation(locationService),
                      )
                    : _showListView
                        ? LocationListView(
                            locations: filteredLocations,
                            locationService: locationService,
                            onLocationSelected: (location) {
                              setState(() {
                                _showListView = false;
                                _selectedId = location.id;
                                _pendingFocusId = location.id;
                              });
                            },
                            onLocationUpdated: () => setState(() {}),
                          )
                        : _buildMap(
                            locationService,
                            currentGame.locations,
                            filteredLocations,
                          ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Search, map/list toggle and add button, on one row.
  Widget _buildHeader(LocationService locationService) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: SearchTextField(
              controller: _searchController,
              hintText: 'Search locations...',
              onChanged: (value) => _onSearchChanged(value, locationService),
            ),
          ),
          const SizedBox(width: 8),
          ToggleButtons(
            isSelected: [!_showListView, _showListView],
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            onPressed: (index) => setState(() {
              _showListView = index == 1;
              _connectFromId = null;
            }),
            children: const [
              Tooltip(message: 'Map', child: Icon(Icons.account_tree)),
              Tooltip(message: 'List', child: Icon(Icons.list)),
            ],
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            icon: const Icon(Icons.add),
            tooltip: 'Add location',
            onPressed: () => _createLocation(locationService),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchSummary(List<Location> matches) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        children: [
          Text(
            'Found ${matches.length} location${matches.length == 1 ? '' : 's'}',
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
          const Spacer(),
          if (matches.isNotEmpty && !_showListView)
            TextButton.icon(
              icon: const Icon(Icons.center_focus_strong, size: 16),
              label: Text(matches.length == 1
                  ? 'Focus on match'
                  : 'Focus on matches'),
              onPressed: () => _graphKey.currentState?.fitTo(matches),
            ),
        ],
      ),
    );
  }

  Widget _buildMap(
    LocationService locationService,
    List<Location> allLocations,
    List<Location> filteredLocations,
  ) {
    final selected = _selectedId == null
        ? null
        : locationService.getLocationById(_selectedId!);
    final connectFrom = _connectFromId == null
        ? null
        : locationService.getLocationById(_connectFromId!);

    // Fade what doesn't matter right now: invalid targets while connecting,
    // otherwise search misses.
    final Set<String> dimmed;
    if (connectFrom != null) {
      final valid = locationService
          .getValidConnectionsForLocation(connectFrom.id)
          .map((l) => l.id)
          .toSet();
      dimmed = {
        for (final l in allLocations)
          if (l.id != connectFrom.id && !valid.contains(l.id)) l.id,
      };
    } else if (_searchQuery.isNotEmpty) {
      final matches = filteredLocations.map((l) => l.id).toSet();
      dimmed = {
        for (final l in allLocations)
          if (!matches.contains(l.id)) l.id,
      };
    } else {
      dimmed = const {};
    }

    final focusId = _pendingFocusId;
    _pendingFocusId = null;

    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        children: [
          Positioned.fill(
            child: LocationGraphWidget(
              key: _graphKey,
              locations: allLocations,
              game: locationService.gameProvider.currentGame,
              searchQuery: _searchQuery,
              selectedLocationId: connectFrom?.id ?? selected?.id,
              dimmedLocationIds: dimmed,
              initialFocusLocationId: focusId,
              onLocationTap: (id) => _onLocationTap(id, locationService),
              onLocationEdit: (id) => _editLocation(id, locationService),
              onLocationLongPress: _startConnecting,
              onBackgroundTap: () => setState(() {
                _selectedId = null;
                _connectFromId = null;
              }),
              onLocationMoved: locationService.updateLocationPosition,
              onLocationsMoved: locationService.updateLocationPositions,
            ),
          ),
          if (connectFrom != null)
            Positioned(
              top: 8,
              left: 8,
              right: 64, // clear of the map controls
              child: _ConnectBanner(
                sourceName: connectFrom.name,
                onCancel: () => setState(() => _connectFromId = null),
              ),
            ),
          if (selected != null && connectFrom == null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 520,
                    maxHeight: constraints.maxHeight * 0.5,
                  ),
                  child: LocationDetailsPanel(
                    location: selected,
                    isRig: locationService.isRigLocation(selected.id),
                    connections: [
                      for (final id in selected.connectedLocationIds)
                        if (locationService.getLocationById(id) case final l?) l,
                    ],
                    onClose: () => setState(() => _selectedId = null),
                    onEdit: () => _editLocation(selected.id, locationService),
                    onConnect: () => _startConnecting(selected.id),
                    onCenter: () => _graphKey.currentState?.centerOn(selected.id),
                    onSelectConnection: (id) {
                      setState(() => _selectedId = id);
                      _graphKey.currentState?.centerOn(id);
                    },
                    onDisconnect: (id) =>
                        _disconnect(selected.id, id, locationService),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _onSearchChanged(String value, LocationService locationService) {
    setState(() {
      _searchQuery = value;
      _connectFromId = null;
    });
    if (value.isEmpty) return;
    final matches = locationService.getFilteredLocations(value);
    if (matches.length == 1) {
      setState(() => _selectedId = matches.single.id);
      _graphKey.currentState?.centerOn(matches.single.id);
    }
  }

  void _onLocationTap(String id, LocationService locationService) {
    final fromId = _connectFromId;
    if (fromId == null) {
      setState(() => _selectedId = id);
      return;
    }
    if (id == fromId) {
      setState(() => _connectFromId = null);
      return;
    }
    _connect(fromId, id, locationService);
  }

  void _startConnecting(String id) {
    setState(() {
      _connectFromId = id;
      _selectedId = id;
    });
  }

  Future<void> _connect(
      String fromId, String toId, LocationService locationService) async {
    final from = locationService.getLocationById(fromId);
    final to = locationService.getLocationById(toId);
    if (from == null || to == null) return;

    if (from.isConnectedTo(toId)) {
      showAppSnackBar(context, '${from.name} and ${to.name} are already connected');
      return;
    }
    if (!locationService.areSegmentsAdjacent(from.segment, to.segment)) {
      showAppSnackBar(
        context,
        "${from.segment.displayName} can't connect to "
        '${to.segment.displayName}. Pick a location in the same or a '
        'neighbouring segment.',
        type: SnackType.warning,
      );
      return;
    }

    final ok = await locationService.connectLocations(fromId, toId);
    if (!mounted) return;
    setState(() {
      _connectFromId = null;
      _selectedId = fromId;
    });
    if (!ok) {
      showAppSnackBar(context, 'Could not connect the locations',
          type: SnackType.error);
      return;
    }
    showAppSnackBar(
      context,
      'Connected ${from.name} and ${to.name}',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await _service.disconnectLocations(fromId, toId);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Future<void> _disconnect(
      String fromId, String toId, LocationService locationService) async {
    final from = locationService.getLocationById(fromId);
    final to = locationService.getLocationById(toId);
    if (from == null || to == null) return;

    final ok = await locationService.disconnectLocations(fromId, toId);
    if (!mounted) return;
    setState(() {});
    if (!ok) {
      showAppSnackBar(context, 'Could not disconnect the locations',
          type: SnackType.error);
      return;
    }
    showAppSnackBar(
      context,
      'Disconnected ${from.name} and ${to.name}',
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          await _service.connectLocations(fromId, toId);
          if (mounted) setState(() {});
        },
      ),
    );
  }

  Future<void> _createLocation(LocationService locationService) async {
    final location =
        await LocationDialog.showCreateDialog(context, locationService);
    if (!mounted || location == null) return;
    setState(() {
      _selectedId = location.id;
      _pendingFocusId = location.id;
    });
    // When the map is already open, centre on the new location once it has
    // been laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _graphKey.currentState?.centerOn(location.id);
    });
  }

  Future<void> _editLocation(String id, LocationService locationService) async {
    final location = locationService.getLocationById(id);
    if (location == null) return;
    await LocationDialog.showEditDialog(context, locationService, location);
    // Rebuild even when nothing was saved: the dialog may have changed
    // connections, or deleted the location.
    if (mounted) setState(() {});
  }
}

/// Shown over the map while picking a location to connect to.
class _ConnectBanner extends StatelessWidget {
  final String sourceName;
  final VoidCallback onCancel;

  const _ConnectBanner({required this.sourceName, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primaryContainer,
      elevation: 4,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        child: Row(
          children: [
            Icon(Icons.link, color: scheme.onPrimaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Tap a location to connect to $sourceName',
                style: TextStyle(color: scheme.onPrimaryContainer),
              ),
            ),
            TextButton(onPressed: onCancel, child: const Text('Cancel')),
          ],
        ),
      ),
    );
  }
}
