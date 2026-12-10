import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../models/ai_config.dart';
import '../services/oracle_service.dart';
import 'datasworn_provider.dart';
import 'game_provider.dart';

/// Provider for AI configuration (sentient AI + image generation).
///
/// Delegates persistence to [GameProvider] since all state lives in the
/// [Game] model which is saved as a single JSON blob.
class AiConfigProvider extends ChangeNotifier {
  GameProvider _gameProvider;

  AiConfigProvider(this._gameProvider);

  /// Called by [ChangeNotifierProxyProvider] when [GameProvider] updates.
  void update(GameProvider gameProvider) {
    _gameProvider = gameProvider;
    notifyListeners();
  }

  /// The current game's AI config, or null if no game is loaded.
  AiConfig? get aiConfig => _gameProvider.currentGame?.aiConfig;

  // ---------------------------------------------------------------------------
  // Sentient AI methods
  // ---------------------------------------------------------------------------

  Future<void> updateSentientAiEnabled(bool enabled) async {
    if (_gameProvider.currentGame == null) throw Exception('No game selected');
    if (_gameProvider.currentGame!.aiConfig.sentientAiEnabled == enabled) return;
    _gameProvider.currentGame!.aiConfig.sentientAiEnabled = enabled;
    notifyListeners();
    _gameProvider.notifyListeners();
    await _gameProvider.saveGame();
  }

  Future<void> updateSentientAiName(String? name) async {
    if (_gameProvider.currentGame == null) throw Exception('No game selected');
    if (_gameProvider.currentGame!.aiConfig.sentientAiName == name) return;
    _gameProvider.currentGame!.aiConfig.sentientAiName = name;
    notifyListeners();
    _gameProvider.notifyListeners();
    await _gameProvider.saveGame();
  }

  Future<void> updateSentientAiPersona(String? persona) async {
    if (_gameProvider.currentGame == null) throw Exception('No game selected');
    if (_gameProvider.currentGame!.aiConfig.sentientAiPersona == persona) return;
    _gameProvider.currentGame!.aiConfig.sentientAiPersona = persona;
    notifyListeners();
    _gameProvider.notifyListeners();
    await _gameProvider.saveGame();
  }

  Future<void> updateSentientAiImagePath(String? imagePath) async {
    if (_gameProvider.currentGame == null) throw Exception('No game selected');
    if (_gameProvider.currentGame!.aiConfig.sentientAiImagePath == imagePath) return;
    _gameProvider.currentGame!.aiConfig.sentientAiImagePath = imagePath;
    notifyListeners();
    _gameProvider.notifyListeners();
    await _gameProvider.saveGame();
  }

  // ---------------------------------------------------------------------------
  // AI Image Generation methods
  // ---------------------------------------------------------------------------

  Future<void> _updateAiSettings(void Function(AiConfig config) change) async {
    if (_gameProvider.currentGame == null) throw Exception('No game selected');
    change(_gameProvider.currentGame!.aiConfig);
    notifyListeners();
    _gameProvider.notifyListeners();
    await _gameProvider.saveGame();
  }

  Future<void> updateAiImageGenerationEnabled(bool enabled) =>
      _updateAiSettings((c) => c.aiImageGenerationEnabled = enabled);

  /// Switching provider forgets the model, which belongs to the old one.
  Future<void> updateAiImageProvider(String? provider) =>
      _updateAiSettings((c) {
        if (c.aiImageProvider != provider) c.imageModel = null;
        c.aiImageProvider = provider;
        c.retiredImageProvider = null;
      });

  Future<void> updateImageModel(String? model) => _updateAiSettings(
      (c) => c.imageModel = (model == null || model.trim().isEmpty) ? null : model.trim());

  Future<void> updateCustomImageEndpoint(String? url) => _updateAiSettings(
      (c) => c.customImageEndpoint = (url == null || url.trim().isEmpty) ? null : url.trim());

  Future<void> updateArtisticDirection(String direction) =>
      _updateAiSettings((c) => c.artisticDirection = direction);

  Future<void> updateAiApiKey(String provider, String apiKey) =>
      _updateAiSettings((c) => c.setAiApiKey(provider, apiKey));

  Future<void> removeAiApiKey(String provider) =>
      _updateAiSettings((c) => c.removeAiApiKey(provider));

  Future<void> updateAiTextEnabled(bool enabled) =>
      _updateAiSettings((c) => c.aiTextEnabled = enabled);

  /// Switching provider forgets the model, which belongs to the old one.
  Future<void> updateAiTextProvider(String? provider) =>
      _updateAiSettings((c) {
        if (c.aiTextProvider != provider) c.textModel = null;
        c.aiTextProvider = provider;
      });

  Future<void> updateTextModel(String? model) => _updateAiSettings(
      (c) => c.textModel = (model == null || model.trim().isEmpty) ? null : model.trim());

  Future<void> updateCustomTextEndpoint(String? url) => _updateAiSettings(
      (c) => c.customTextEndpoint = (url == null || url.trim().isEmpty) ? null : url.trim());

  Future<void> updateAiTextShareJournal(bool share) =>
      _updateAiSettings((c) => c.aiTextShareJournal = share);

  /// Applies image settings chosen on the new-game screen in one save.
  Future<void> updateAiConfig({
    bool? aiImageGenerationEnabled,
    String? aiImageProvider,
    String? imageModel,
    String? customImageEndpoint,
    Map<String, String>? apiKeys,
    String? artisticDirection,
  }) =>
      _updateAiSettings((c) {
        if (aiImageGenerationEnabled != null) {
          c.aiImageGenerationEnabled = aiImageGenerationEnabled;
        }
        if (aiImageProvider != null) c.aiImageProvider = aiImageProvider;
        if (imageModel != null) c.imageModel = imageModel;
        if (customImageEndpoint != null) {
          c.customImageEndpoint = customImageEndpoint;
        }
        apiKeys?.forEach(c.setAiApiKey);
        if (artisticDirection != null) c.artisticDirection = artisticDirection;
      });

  bool isAiImageGenerationAvailable() {
    if (_gameProvider.currentGame == null) return false;
    return _gameProvider.currentGame!.aiConfig.isAiImageGenerationAvailable();
  }

  /// Get AI personas from the datasworn provider.
  List<Map<String, String>> getAiPersonas(DataswornProvider dataswornProvider) {
    final personaTable = OracleService.findOracleTableByKeyAnywhere('persona', dataswornProvider);
    if (personaTable == null) return [];

    return personaTable.rows.map((row) {
      final text = row.result;
      final parts = text.split(' - ');
      final name = parts[0];
      final description = parts.length > 1 ? parts[1] : '';

      return {
        'id': text,
        'name': name,
        'description': description,
      };
    }).toList();
  }

  /// Get a random AI persona.
  String? getRandomAiPersona(DataswornProvider dataswornProvider) {
    final personas = getAiPersonas(dataswornProvider);
    if (personas.isEmpty) return null;

    final random = math.Random();
    final randomIndex = random.nextInt(personas.length);
    return personas[randomIndex]['id'];
  }
}
