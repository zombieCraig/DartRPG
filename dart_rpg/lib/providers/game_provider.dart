import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, Offset;
import 'package:collection/collection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:math' as math;

import '../models/game.dart';
import '../models/game_migrations.dart';
import '../services/api_key_store.dart';
import '../utils/file_export.dart';
import '../models/game_summary.dart';
import '../models/character.dart';
import '../models/location.dart';
import '../models/session.dart';
import '../models/journal_entry.dart';
import '../utils/logging_service.dart';
import 'datasworn_provider.dart';
import 'image_manager_provider.dart';
import 'clock_operations_mixin.dart';
import 'combat_operations_mixin.dart';
import 'quest_operations_mixin.dart';
import 'connection_operations_mixin.dart';
import 'faction_operations_mixin.dart';
import 'route_operations_mixin.dart';
import '../services/game_store.dart';
export '../services/game_store.dart' show StorageWriteException;

class GameProvider extends ChangeNotifier with ClockOperationsMixin, CombatOperationsMixin, QuestOperationsMixin, ConnectionOperationsMixin, FactionOperationsMixin, RouteOperationsMixin {

  List<GameSummary> _gameSummaries = [];
  Game? _currentGame;
  Session? _currentSession;
  bool _isLoading = false;
  String? _error;

  List<GameSummary> get gameSummaries => _gameSummaries;

  /// Backward-compatible getter. Returns only the current game (if loaded).
  List<Game> get games => _currentGame != null ? [_currentGame!] : [];

  Game? get currentGame => _currentGame;
  Session? get currentSession => _currentSession;
  bool get isLoading => _isLoading;
  String? get error => _error;

  // Public method to save games
  Future<void> saveGame() async {
    await _saveCurrentGame();
  }

  // Mixin interface for ClockOperationsMixin, CombatOperationsMixin, and QuestOperationsMixin
  @override
  Game? get clockGame => _currentGame;
  @override
  Session? get clockSession => _currentSession;
  @override
  Game? get combatGame => _currentGame;
  @override
  Session? get combatSession => _currentSession;
  @override
  Game? get questGame => _currentGame;
  @override
  Session? get questSession => _currentSession;
  /// Notifies listeners immediately and schedules a debounced save.
  ///
  /// Rapid edits (e.g. tapping a progress track several times) are coalesced
  /// into one write. Pending saves are flushed when the app is hidden or
  /// paused, when switching games, and on dispose.
  @override
  Future<void> persistAndNotify() async {
    notifyListeners();
    _scheduleSave();
  }

  static const Duration saveDebounce = Duration(milliseconds: 750);
  Timer? _saveTimer;
  AppLifecycleListener? _lifecycleListener;

  /// Non-null while the most recent save attempt failed. UI shows a banner.
  final ValueNotifier<String?> saveFailure = ValueNotifier<String?>(null);

  bool get hasPendingSave => _saveTimer?.isActive ?? false;

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDebounce, _saveCurrentGame);
  }

  /// Writes any pending debounced save right away.
  Future<void> flushPendingSave() async {
    if (hasPendingSave) {
      await _saveCurrentGame();
    }
  }

  /// Flush pending saves when the app goes to the background or the browser
  /// tab is hidden/closed. Call once after the binding is initialized.
  void attachLifecycleFlush() {
    _lifecycleListener ??= AppLifecycleListener(
      onHide: flushPendingSave,
      onPause: flushPendingSave,
      onDetach: flushPendingSave,
    );
  }

  // Reference to the ImageManagerProvider
  ImageManagerProvider? _imageManagerProvider;

  // Set the ImageManagerProvider reference
  void setImageManagerProvider(ImageManagerProvider provider) {
    _imageManagerProvider = provider;
  }

  /// [store] holds full game saves; tests pass an in-memory one.
  GameProvider({GameStore? store})
      : _store = store ?? GameStore.platformDefault() {
    _loadGames();
  }

  final GameStore _store;

  @override
  void dispose() {
    _disposed = true;
    _lifecycleListener?.dispose();
    _saveTimer?.cancel();
    // Write the latest state. The save finishes after this returns, so game
    // state is left in place for it rather than cleared here.
    if (_currentGame != null) {
      unawaited(_saveCurrentGame());
    }
    _imageManagerProvider = null;
    super.dispose();
  }

  bool _disposed = false;

  void _reportSaveResult(String? failure) {
    if (!_disposed) saveFailure.value = failure;
  }

  // Load images from the current game into the ImageManagerProvider
  Future<void> loadImagesFromGame() async {
    if (_currentGame == null || _imageManagerProvider == null) return;

    final loggingService = LoggingService();
    loggingService.info('Loading images from game: ${_currentGame!.name}', tag: 'GameProvider');

    // Load images from characters
    for (final character in _currentGame!.characters) {
      if (character.imageUrl != null && character.imageUrl!.isNotEmpty) {
        // Save the image from URL and get an imageId
        final image = await _imageManagerProvider!.addImageFromUrl(
          character.imageUrl!,
          metadata: {'usage': 'character', 'characterId': character.id},
        );

        if (image != null) {
          // Update the character with the imageId
          character.imageId = image.id;
          loggingService.debug(
            'Saved character image: ${character.name} (URL: ${character.imageUrl}, ID: ${image.id})',
            tag: 'GameProvider',
          );
        }
      }
    }

    // Load images from journal entries
    if (_currentSession != null) {
      for (final entry in _currentSession!.entries) {
        for (final imageUrl in entry.embeddedImages) {
          // Save the image from URL and get an imageId
          final image = await _imageManagerProvider!.addImageFromUrl(
            imageUrl,
            metadata: {'usage': 'journal', 'entryId': entry.id},
          );

          if (image != null) {
            // Add the imageId to the entry
            entry.addEmbeddedImageId(image.id);
            loggingService.debug(
              'Saved journal image: ${entry.id} (URL: $imageUrl, ID: ${image.id})',
              tag: 'GameProvider',
            );
          }
        }
      }
    }

    // Load Sentient AI image if available
    final ai = _currentGame!.aiConfig;
    if (ai.sentientAiEnabled &&
        ai.sentientAiImagePath != null &&
        ai.sentientAiImagePath!.isNotEmpty &&
        ai.sentientAiImagePath!.startsWith('http')) {

      final image = await _imageManagerProvider!.addImageFromUrl(
        ai.sentientAiImagePath!,
        metadata: {'usage': 'sentientAi', 'gameId': _currentGame!.id},
      );

      if (image != null) {
        ai.sentientAiImagePath = image.id;
        loggingService.debug(
          'Saved Sentient AI image: ${ai.sentientAiName ?? "AI"} (URL: ${ai.sentientAiImagePath}, ID: ${image.id})',
          tag: 'GameProvider',
        );
      }
    }

    // Load location images if they have imageUrl properties
    for (final location in _currentGame!.locations) {
      if (location.imageUrl != null && location.imageUrl!.isNotEmpty) {
        // Save the image from URL and get an imageId
        final image = await _imageManagerProvider!.addImageFromUrl(
          location.imageUrl!,
          metadata: {'usage': 'location', 'locationId': location.id},
        );

        if (image != null) {
          location.imageId = image.id;
          loggingService.debug(
            'Saved location image: ${location.name} (URL: ${location.imageUrl}, ID: ${image.id})',
            tag: 'GameProvider',
          );
        }
      }
    }

    // Save the game with updated imageIds
    await _saveCurrentGame();
  }

  // Load games from storage — only summaries at startup, full game for last-played
  Future<void> _loadGames() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();

      // Try loading cached summaries first (fast path)
      final summariesJson = prefs.getString('gameSummaries');
      if (summariesJson != null) {
        try {
          _gameSummaries = GameSummary.listFromJsonString(summariesJson);
          LoggingService().info(
            'Loaded ${_gameSummaries.length} game summaries from cache',
            tag: 'GameProvider',
          );
        } catch (e) {
          LoggingService().warning(
            'Failed to parse cached summaries, will rebuild from game data',
            tag: 'GameProvider',
          );
          _gameSummaries = [];
        }
      }

      // If no cached summaries, build them from individual game JSON (migration)
      if (_gameSummaries.isEmpty) {
        final gameIds = prefs.getStringList('gameIds') ?? [];
        for (final id in gameIds) {
          final gameJson = await _store.read(id);
          if (gameJson != null) {
            try {
              final json = jsonDecode(gameJson) as Map<String, dynamic>;
              _gameSummaries.add(GameSummary.fromGameJson(json));
            } catch (e) {
              LoggingService().error(
                'Failed to parse game JSON for summary (ID: $id)',
                tag: 'GameProvider',
                error: e,
                stackTrace: StackTrace.current,
              );
            }
          } else {
            LoggingService().warning(
              'Game data not found for ID: $id',
              tag: 'GameProvider',
            );
          }
        }
        // Save the newly built summaries
        if (_gameSummaries.isNotEmpty) {
          await _saveSummaries(prefs);
        }
      }

      await _migrateLegacyApiKeys(prefs);

      // Load the last-played game fully
      final lastPlayedId = prefs.getString('lastPlayedGameId');
      String? gameIdToLoad;

      if (lastPlayedId != null &&
          _gameSummaries.any((s) => s.id == lastPlayedId)) {
        gameIdToLoad = lastPlayedId;
      } else if (_gameSummaries.isNotEmpty) {
        gameIdToLoad = _gameSummaries.first.id;
      }

      if (gameIdToLoad != null) {
        await _loadFullGame(gameIdToLoad, prefs);
      }

      _isLoading = false;
      notifyListeners();
    } catch (e) {
      _isLoading = false;
      _error = 'Failed to load games: ${e.toString()}';
      LoggingService().error(
        'Failed to load games',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      notifyListeners();
    }
  }

  // Load a full game from storage by ID
  Future<void> _loadFullGame(String gameId, [SharedPreferences? prefsArg]) async {
    final prefs = prefsArg ?? await SharedPreferences.getInstance();
    final gameJson = await _store.read(gameId);

    if (gameJson == null) {
      LoggingService().warning(
        'Game data not found for ID: $gameId',
        tag: 'GameProvider',
      );
      return;
    }

    try {
      _currentGame = Game.fromJsonString(gameJson);
      await _applyStoredApiKeys(_currentGame!);

      // Log AI config info
      if (_currentGame!.aiConfig.aiImageGenerationEnabled &&
          _currentGame!.aiConfig.aiImageProvider != null) {
        LoggingService().info(
          'Loaded game with AI image generation enabled: ${_currentGame!.name} (Provider: ${_currentGame!.aiConfig.aiImageProvider})',
          tag: 'GameProvider',
        );
      }

      // Restore last session
      final lastSessionId = prefs.getString('lastSessionId_$gameId');
      if (lastSessionId != null && _currentGame!.sessions.isNotEmpty) {
        _currentSession = _currentGame!.sessions.firstWhere(
          (session) => session.id == lastSessionId,
          orElse: () => _currentGame!.sessions.first,
        );
      } else if (_currentGame!.sessions.isNotEmpty) {
        _currentSession = _currentGame!.sessions.first;
      } else {
        _currentSession = null;
      }
    } catch (e) {
      LoggingService().error(
        'Failed to parse game JSON',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current,
      );
    }
  }

  // Unload the current game from memory
  void _unloadCurrentGame() {
    _currentGame = null;
    _currentSession = null;
  }

  // Save only the current game (not all games)
  Future<void> _saveCurrentGame() async {
    // Any explicit save supersedes a pending debounced one.
    _saveTimer?.cancel();
    if (_currentGame == null) return;

    try {
      final prefs = await SharedPreferences.getInstance();

      // Save the current game's JSON (API keys are excluded by toJson)
      final jsonString = _currentGame!.toJsonString();

      await _store.write(_currentGame!.id, jsonString);
      await ApiKeyStore.save(_currentGame!.aiConfig.aiApiKeys);
      LoggingService().debug(
        'Saved game: ${_currentGame!.name} (ID: ${_currentGame!.id}) - JSON length: ${jsonString.length}',
        tag: 'GameProvider',
      );

      // Update the corresponding summary
      final summaryIndex = _gameSummaries.indexWhere(
        (s) => s.id == _currentGame!.id,
      );
      final updatedSummary = GameSummary.fromGame(_currentGame!);
      if (summaryIndex != -1) {
        _gameSummaries[summaryIndex] = updatedSummary;
      }

      // Save summaries and metadata
      await _saveSummaries(prefs);

      // Save last played game and session
      await prefs.setString('lastPlayedGameId', _currentGame!.id);
      if (_currentSession != null) {
        await prefs.setString(
          'lastSessionId_${_currentGame!.id}',
          _currentSession!.id,
        );
      }
      _reportSaveResult(null);
    } catch (e) {
      // Don't set _error here: the game list treats _error as fatal and
      // would hide every game. Report through saveFailure instead.
      _reportSaveResult(_describeSaveError(e));
      LoggingService().error(
        'Failed to save games',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
    }
  }

  /// SharedPreferences can report a failed write by returning false rather
  /// than throwing; turn that into an exception so callers can react.
  static Future<void> _checkedWrite(Future<bool> write, String key) async {
    if (!await write) {
      throw StorageWriteException(key);
    }
  }

  static String _describeSaveError(Object e) {
    final text = e.toString();
    if (text.contains('QuotaExceeded') || text.contains('quota')) {
      return 'Storage is full, so your latest changes could not be saved. '
          'Export a backup now, then free up space (e.g. delete old games or images).';
    }
    return 'Your latest changes could not be saved: $text';
  }

  /// Loads app-wide API keys into [game], moving any keys embedded in the
  /// game (older save format) into the key store.
  Future<void> _applyStoredApiKeys(Game game) async {
    final merged = await ApiKeyStore.mergeMissing(game.aiConfig.aiApiKeys);
    game.aiConfig.aiApiKeys
      ..clear()
      ..addAll(merged);
  }

  /// One-time cleanup: older saves stored API keys inside each game. Move
  /// them to the key store and rewrite the saves without them.
  Future<void> _migrateLegacyApiKeys(SharedPreferences prefs) async {
    for (final summary in _gameSummaries) {
      try {
        final raw = await _store.read(summary.id);
        if (raw == null || !raw.contains('"aiApiKeys"')) continue;
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final keys = GameMigrations.extractLegacyApiKeys(json);
        if (keys.isNotEmpty) await ApiKeyStore.mergeMissing(keys);
        json.remove('aiApiKeys');
        await _store.write(summary.id, jsonEncode(json));
      } catch (e) {
        LoggingService().warning(
          'Could not migrate API keys for game ${summary.id}: $e',
          tag: 'GameProvider',
        );
      }
    }
  }

  // Save the summaries list and gameIds
  Future<void> _saveSummaries([SharedPreferences? prefsArg]) async {
    final prefs = prefsArg ?? await SharedPreferences.getInstance();
    final gameIds = _gameSummaries.map((s) => s.id).toList();
    await _checkedWrite(prefs.setStringList('gameIds', gameIds), 'gameIds');
    await _checkedWrite(
      prefs.setString(
        'gameSummaries',
        GameSummary.listToJsonString(_gameSummaries),
      ),
      'gameSummaries',
    );
    LoggingService().debug(
      'Saved ${_gameSummaries.length} game summaries',
      tag: 'GameProvider',
    );
  }

  // Create a new game
  Future<Game> createGame(
    String name, {
    String? dataswornSource,
    bool tutorialsEnabled = true,
    bool sentientAiEnabled = false,
    String? sentientAiName,
    String? sentientAiPersona,
    String? sentientAiImagePath,
  }) async {
    // Save current game before switching
    if (_currentGame != null) {
      await _saveCurrentGame();
    }

    final game = Game(
      name: name,
      dataswornSource: dataswornSource,
      tutorialsEnabled: tutorialsEnabled,
      sentientAiEnabled: sentientAiEnabled,
      sentientAiName: sentientAiName,
      sentientAiPersona: sentientAiPersona,
      sentientAiImagePath: sentientAiImagePath,
    );
    await _applyStoredApiKeys(game);

    _gameSummaries.add(GameSummary.fromGame(game));
    _currentGame = game;
    _currentSession = null;

    notifyListeners();

    await _saveCurrentGame();

    // Load images from the game
    await loadImagesFromGame();

    return game;
  }

  // Switch to a different game
  Future<void> switchGame(String gameId) async {
    // Don't switch if already on this game
    if (_currentGame?.id == gameId) return;

    // Save and unload the current game
    if (_currentGame != null) {
      await _saveCurrentGame();
      _unloadCurrentGame();
    }

    // Load the new game
    await _loadFullGame(gameId);

    if (_currentGame == null) {
      LoggingService().warning('Game not found: $gameId', tag: 'GameProvider');
      return;
    }

    _currentGame!.updateLastPlayed();

    // Update the summary's lastPlayedAt
    final summaryIndex = _gameSummaries.indexWhere((s) => s.id == gameId);
    if (summaryIndex != -1) {
      _gameSummaries[summaryIndex].lastPlayedAt = _currentGame!.lastPlayedAt;
    }

    notifyListeners();
    await _saveCurrentGame();
  }

  // Delete a game
  Future<void> deleteGame(String gameId) async {
    // A pending debounced save would re-create the deleted game's data.
    if (_currentGame?.id == gameId) _saveTimer?.cancel();
    _gameSummaries.removeWhere((s) => s.id == gameId);

    // Remove the game data
    await _store.delete(gameId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('lastSessionId_$gameId');

    if (_currentGame?.id == gameId) {
      _unloadCurrentGame();

      // Load the next available game
      if (_gameSummaries.isNotEmpty) {
        await _loadFullGame(_gameSummaries.first.id, prefs);
      }
    }

    await _saveSummaries(prefs);
    notifyListeners();
  }

  // Update Base Rig assets for existing characters
  Future<void> updateBaseRigAssets(DataswornProvider dataswornProvider) async {
    final loggingService = LoggingService();

    // Skip if no game is loaded
    if (_currentGame == null) return;

    bool assetsUpdated = false;

    // Process all characters
    for (final character in _currentGame!.characters) {
      // Find any Base Rig assets
      for (int i = 0; i < character.assets.length; i++) {
        final asset = character.assets[i];

        // Check if this is a Base Rig asset without options (factory-created)
        if (asset.category == 'Base Rig' && asset.options.isEmpty) {
          loggingService.debug(
            'Found factory-created Base Rig asset for character: ${character.name}',
            tag: 'GameProvider',
          );

          // Try to find the Base Rig asset in the DataswornProvider by ID
          Asset? baseRig = dataswornProvider.findAssetById("base_rig");

          // If not found by ID, try to find it in the rig asset collection
          if (baseRig == null) {
            final assetsByCategory = dataswornProvider.getAssetsByCategory();
            if (assetsByCategory.containsKey('rig')) {
              final rigAssets = assetsByCategory['rig'];
              if (rigAssets != null && rigAssets.isNotEmpty) {
                baseRig = rigAssets.firstWhereOrNull(
                  (a) => a.id == "base_rig"
                );
                if (baseRig != null) {
                  loggingService.debug(
                    'Found Base Rig asset in rig category: ${baseRig.name} (ID: ${baseRig.id})',
                    tag: 'GameProvider',
                  );
                } else {
                  loggingService.warning(
                    'Base Rig asset not found in rig category',
                    tag: 'GameProvider',
                  );
                }
              }
            }
          } else {
            loggingService.debug(
              'Found Base Rig asset by ID: ${baseRig.name} (ID: ${baseRig.id})',
              tag: 'GameProvider',
            );
          }

          // If we found a proper Base Rig asset, replace the factory-created one
          if (baseRig != null) {
            loggingService.debug(
              'Replacing factory-created Base Rig with Datasworn version for character: ${character.name}',
              tag: 'GameProvider',
            );

            // Preserve enabled state of abilities if any
            if (asset.abilities.isNotEmpty && baseRig.abilities.isNotEmpty) {
              for (int j = 0; j < math.min(asset.abilities.length, baseRig.abilities.length); j++) {
                baseRig.abilities[j].enabled = asset.abilities[j].enabled;
              }
            }

            // Replace the asset
            character.assets[i] = baseRig;
            assetsUpdated = true;
          }
        }
      }
    }

    // Save changes if any assets were updated
    if (assetsUpdated) {
      await saveGame();
    }
  }

  // Create a new character
  Future<Character> createCharacter(String name, {bool isMainCharacter = false, String? handle}) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    final character = isMainCharacter
        ? Character.createMainCharacter(name, handle: handle)
        : Character(name: name, handle: handle);

    _currentGame!.addCharacter(character);

    notifyListeners();
    await _saveCurrentGame();

    return character;
  }

  // Create a new location
  Future<Location> createLocation(
    String name, {
    String? description,
    LocationSegment segment = LocationSegment.core,
    String? nodeType,
    String? connectToLocationId,
    double? x,
    double? y,
  }) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    final location = Location(
      name: name,
      description: description,
      segment: segment,
      nodeType: nodeType,
      x: x,
      y: y,
    );

    _currentGame!.addLocation(location);

    // If connectToLocationId is provided, create a connection
    if (connectToLocationId != null) {
      try {
        _currentGame!.connectLocations(connectToLocationId, location.id);
      } catch (e) {
        LoggingService().warning(
          'Failed to connect locations: ${e.toString()}',
          tag: 'GameProvider'
        );
      }
    }

    notifyListeners();
    await _saveCurrentGame();

    return location;
  }

  // Connect two locations
  Future<void> connectLocations(String sourceId, String targetId) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    try {
      _currentGame!.connectLocations(sourceId, targetId);
      notifyListeners();
      await _saveCurrentGame();
    } catch (e) {
      LoggingService().error(
        'Failed to connect locations',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  // Disconnect two locations
  Future<void> disconnectLocations(String sourceId, String targetId) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    try {
      _currentGame!.disconnectLocations(sourceId, targetId);
      notifyListeners();
      await _saveCurrentGame();
    } catch (e) {
      LoggingService().error(
        'Failed to disconnect locations',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  // Update location segment
  Future<void> updateLocationSegment(String locationId, LocationSegment segment) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    try {
      final location = _currentGame!.locations.firstWhere(
        (loc) => loc.id == locationId,
        orElse: () => throw Exception('Location not found'),
      );

      // Check if changing segment would violate connection rules
      for (final connectedId in location.connectedLocationIds) {
        final connectedLocation = _currentGame!.locations.firstWhere(
          (loc) => loc.id == connectedId,
          orElse: () => throw Exception('Connected location not found'),
        );

        if (!_currentGame!.areSegmentsAdjacent(segment, connectedLocation.segment)) {
          throw Exception('Cannot change segment: would violate connection rules with ${connectedLocation.name}');
        }
      }

      location.segment = segment;
      notifyListeners();
      await _saveCurrentGame();
    } catch (e) {
      LoggingService().error(
        'Failed to update location segment',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  // Update location position
  Future<void> updateLocationPosition(String locationId, double x, double y) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    try {
      final location = _currentGame!.locations.firstWhere(
        (loc) => loc.id == locationId,
        orElse: () => throw Exception('Location not found'),
      );

      location.updatePosition(x, y);
      notifyListeners();
      await _saveCurrentGame();
    } catch (e) {
      LoggingService().error(
        'Failed to update location position',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  /// Updates several location positions at once with a single save.
  /// Unknown location ids are skipped.
  Future<void> updateLocationPositions(Map<String, Offset> positions) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }
    if (positions.isEmpty) return;

    var changed = false;
    for (final location in _currentGame!.locations) {
      final position = positions[location.id];
      if (position == null) continue;
      location.updatePosition(position.dx, position.dy);
      changed = true;
    }
    if (!changed) return;

    notifyListeners();
    await _saveCurrentGame();
  }

  // Update location scale
  Future<void> updateLocationScale(String locationId, double scale) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    try {
      final location = _currentGame!.locations.firstWhere(
        (loc) => loc.id == locationId,
        orElse: () => throw Exception('Location not found'),
      );

      location.updateScale(scale);
      notifyListeners();
      await _saveCurrentGame();
    } catch (e) {
      LoggingService().error(
        'Failed to update location scale',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  // Get valid connections for a location
  List<Location> getValidConnectionsForLocation(String locationId) {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    try {
      return _currentGame!.getValidConnectionsForLocation(locationId);
    } catch (e) {
      LoggingService().error(
        'Failed to get valid connections',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      return [];
    }
  }

  // Create a new session
  Future<Session> createSession(String title) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    final session = _currentGame!.createNewSession(title);
    _currentSession = session;

    notifyListeners();
    await _saveCurrentGame();

    return session;
  }

  // Switch to a different session
  Future<void> switchSession(String sessionId) async {
    if (_currentGame == null) {
      throw Exception('No game selected');
    }

    final session = _currentGame!.sessions.firstWhereOrNull((s) => s.id == sessionId);
    if (session == null) {
      LoggingService().warning('Session not found: $sessionId', tag: 'GameProvider');
      return;
    }
    _currentSession = session;

    notifyListeners();
    await _saveCurrentGame();
  }

  // Create a new journal entry
  Future<JournalEntry> createJournalEntry(String content) async {
    if (_currentGame == null || _currentSession == null) {
      throw Exception('No game or session selected');
    }

    final entry = _currentSession!.createNewEntry(content);

    notifyListeners();
    await _saveCurrentGame();

    return entry;
  }

  // Update a journal entry
  Future<void> updateJournalEntry(String entryId, String content) async {
    if (_currentGame == null || _currentSession == null) {
      throw Exception('No game or session selected');
    }

    final entry = _currentSession!.entries.firstWhereOrNull((e) => e.id == entryId);
    if (entry == null) {
      LoggingService().warning('Journal entry not found: $entryId', tag: 'GameProvider');
      return;
    }
    entry.update(content);

    notifyListeners();
    await _saveCurrentGame();
  }

  // Quest-related methods are provided by QuestOperationsMixin

  // Sentient AI and AI Image Generation methods are provided by AiConfigProvider

  // Clock-related methods are provided by ClockOperationsMixin

  // --- Export / import -----------------------------------------------------

  static const String backupFormat = 'fe-runners-backup';
  static const int backupFormatVersion = 1;

  /// Returns a game's save JSON without any credentials, using the in-memory
  /// copy for the current game and stored data otherwise.
  Future<Map<String, dynamic>?> _exportableGameJson(String gameId) async {
    Map<String, dynamic> json;
    if (_currentGame != null && _currentGame!.id == gameId) {
      json = _currentGame!.toJson();
    } else {
      final stored = await _store.read(gameId);
      if (stored == null) return null;
      json = jsonDecode(stored) as Map<String, dynamic>;
    }
    json.remove('aiApiKeys');
    return json;
  }

  /// Exports one game as JSON. Returns null if the user cancelled or the
  /// export failed (see [error]).
  Future<FileExportResult?> exportGame(String gameId) async {
    try {
      final json = await _exportableGameJson(gameId);
      if (json == null) {
        throw Exception('Game data not found for ID: $gameId');
      }
      final gameName = json['name'] as String? ?? 'game';

      final result = await saveTextFile(
        fileName: '$gameName.json',
        content: const JsonEncoder.withIndent('  ').convert(json),
        dialogTitle: 'Save Game',
        allowedExtensions: ['json'],
      );
      return result.saved ? result : null;
    } catch (e) {
      LoggingService().error(
        'Failed to export game',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  /// Exports every game into a single backup file that [importGame] can
  /// restore. API keys are never included.
  Future<FileExportResult?> exportAllGames() async {
    try {
      await flushPendingSave();
      final games = <Map<String, dynamic>>[];
      for (final summary in _gameSummaries) {
        final json = await _exportableGameJson(summary.id);
        if (json != null) games.add(json);
      }
      if (games.isEmpty) {
        throw Exception('There are no games to back up');
      }

      final backup = {
        'format': backupFormat,
        'formatVersion': backupFormatVersion,
        'exportedAt': DateTime.now().toIso8601String(),
        'games': games,
      };
      final date = DateTime.now().toIso8601String().substring(0, 10);
      final result = await saveTextFile(
        fileName: 'fe-runners-backup-$date.json',
        content: jsonEncode(backup),
        dialogTitle: 'Save Backup',
        allowedExtensions: ['json'],
      );
      return result.saved ? result : null;
    } catch (e) {
      LoggingService().error(
        'Failed to export backup',
        tag: 'GameProvider',
        error: e,
        stackTrace: StackTrace.current
      );
      rethrow;
    }
  }

  /// Lets the user pick a game export or a full backup and imports it.
  /// Returns the game that is now current, or null if cancelled.
  Future<Game?> importGame() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    return importFromJsonString(utf8.decode(bytes));
  }

  /// Imports a single game export or a full backup from [jsonString].
  ///
  /// Imported games never overwrite existing ones: an ID collision gets a new
  /// ID and an "(Imported)" suffix. The first imported game becomes current.
  /// Throws [FormatException] or [UnsupportedSaveVersionException] on bad input.
  Future<Game?> importFromJsonString(String jsonString) async {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Not a Fe-Runners game or backup file');
    }

    final List<Map<String, dynamic>> gameJsons;
    if (decoded['format'] == backupFormat) {
      final version = (decoded['formatVersion'] as num?)?.toInt() ?? 0;
      if (version > backupFormatVersion) {
        throw UnsupportedSaveVersionException(version, backupFormatVersion);
      }
      final entries = decoded['games'];
      if (entries is! List ||
          entries.any((e) => e is! Map<String, dynamic>)) {
        throw const FormatException('Backup file has a malformed game entry');
      }
      gameJsons = entries.cast<Map<String, dynamic>>();
    } else if (decoded.containsKey('sessions') &&
        decoded.containsKey('characters')) {
      gameJsons = [decoded];
    } else {
      throw const FormatException('Not a Fe-Runners game or backup file');
    }
    if (gameJsons.isEmpty) return null;

    // Parse everything first so a bad file imports nothing.
    final takenIds = _gameSummaries.map((s) => s.id).toSet();
    final games = <Game>[];
    for (final raw in gameJsons) {
      final json = Map<String, dynamic>.of(raw);
      if (takenIds.contains(json['id'])) {
        json.remove('id');
        json['name'] = '${json['name']} (Imported)';
      }
      final game = Game.fromJson(json);
      takenIds.add(game.id);
      games.add(game);
    }

    if (_currentGame != null) {
      await _saveCurrentGame();
    }

    // Write every game and the updated game list, or nothing: a failure part
    // way through (e.g. storage full) would otherwise leave saves that no
    // game list points to.
    final prefs = await SharedPreferences.getInstance();
    final summariesBefore = List<GameSummary>.of(_gameSummaries);
    final written = <String>[];
    try {
      for (final game in games) {
        // Move any keys embedded in older exports into the key store.
        await _applyStoredApiKeys(game);
        written.add(game.id);
        await _store.write(game.id, game.toJsonString());
        _gameSummaries.add(GameSummary.fromGame(game));
      }
      await _saveSummaries(prefs);
    } catch (_) {
      _gameSummaries
        ..clear()
        ..addAll(summariesBefore);
      for (final id in written) {
        try {
          await _store.delete(id);
        } catch (_) {}
      }
      try {
        await _saveSummaries(prefs);
      } catch (_) {}
      rethrow;
    }

    // Later games may have added keys to the store after the first game
    // read it; refresh so saving the first game doesn't drop them.
    await _applyStoredApiKeys(games.first);

    _currentGame = games.first;
    _currentSession =
        _currentGame!.sessions.isNotEmpty ? _currentGame!.sessions.first : null;

    notifyListeners();
    await _saveCurrentGame();
    return _currentGame;
  }
}

/// A storage write that reported failure (returned false) without throwing.
