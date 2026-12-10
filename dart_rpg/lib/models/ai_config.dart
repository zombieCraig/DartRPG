import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../utils/logging_service.dart';

/// Encapsulates all AI-related configuration for a Game.
class AiConfig {
  // Sentient AI settings
  bool sentientAiEnabled;
  String? sentientAiName;
  String? sentientAiPersona;
  String? sentientAiImagePath;

  // AI image generation settings
  bool aiImageGenerationEnabled;

  /// [openRouterProvider], [customProvider], or null.
  String? aiImageProvider;

  /// Model id for the chosen provider. For OpenRouter, null means the
  /// app's preferred default.
  String? imageModel;

  /// Base URL of an OpenAI-compatible server, for [customProvider].
  String? customImageEndpoint;

  /// Display name of a provider this game used that the app no longer
  /// supports, so settings can explain why images stopped working.
  String? retiredImageProvider;

  // AI text settings (oracle interpretation, Sentient AI voice)
  bool aiTextEnabled;

  /// [openRouterProvider], [customProvider], [onDeviceProvider], or null.
  String? aiTextProvider;

  /// Model id for the text provider. For OpenRouter, null means the app's
  /// preferred default.
  String? textModel;

  /// Base URL of an OpenAI-compatible chat server, for [customProvider].
  /// Separate from the image endpoint so text can run on a local server
  /// while images come from elsewhere.
  String? customTextEndpoint;

  /// Whether text requests may include the character, location and the
  /// journal text being written.
  bool aiTextShareJournal;

  Map<String, String> aiApiKeys;

  /// Style text appended to image prompts. Older saves kept one per
  /// provider; the game now uses one, stored under [_directionKey].
  Map<String, String> aiArtisticDirections;

  static const String openRouterProvider = 'openrouter';
  static const String customProvider = 'custom';

  /// Text only: the browser's built-in model (Chrome's Prompt API).
  static const String onDeviceProvider = 'on_device';

  /// Key slot for the custom text endpoint (the image endpoint uses
  /// [customProvider]).
  static const String customTextKey = 'custom_text';
  static const String _directionKey = 'all';
  static const String defaultArtisticDirection =
      'cyberpunk scene, digital art, detailed illustration';

  /// Providers removed in favour of OpenRouter, with display names.
  static const Map<String, String> retiredProviders = {
    'minimax': 'MiniMax',
    'stability': 'Stability AI',
    'google_imagen': 'Google Imagen',
    'fal': 'FAL.ai',
  };

  AiConfig({
    this.sentientAiEnabled = false,
    this.sentientAiName,
    this.sentientAiPersona,
    this.sentientAiImagePath,
    this.aiImageGenerationEnabled = false,
    this.aiImageProvider,
    this.imageModel,
    this.customImageEndpoint,
    this.retiredImageProvider,
    this.aiTextEnabled = false,
    this.aiTextProvider,
    this.textModel,
    this.customTextEndpoint,
    this.aiTextShareJournal = true,
    Map<String, String>? aiApiKeys,
    Map<String, String>? aiArtisticDirections,
  })  : aiApiKeys = aiApiKeys != null ? Map.from(aiApiKeys) : {},
        aiArtisticDirections = aiArtisticDirections != null
            ? Map.from(aiArtisticDirections)
            : {};

  void setAiApiKey(String provider, String apiKey) {
    aiApiKeys[provider] = apiKey;
  }

  String? getAiApiKey(String provider) => aiApiKeys[provider];

  void removeAiApiKey(String provider) {
    aiApiKeys.remove(provider);
  }

  /// The key used for the current image provider. A custom endpoint
  /// pointing at OpenAI falls back to a key saved for the old OpenAI option.
  String? get imageApiKey {
    switch (aiImageProvider) {
      case openRouterProvider:
        return aiApiKeys[openRouterProvider];
      case customProvider:
        final key = aiApiKeys[customProvider];
        if (key != null && key.isNotEmpty) return key;
        final endpoint = customImageEndpoint?.trim() ?? '';
        if (Uri.tryParse(endpoint)?.host == 'api.openai.com') {
          return aiApiKeys['openai'];
        }
        return null;
      default:
        return null;
    }
  }

  /// Whether the picker can generate: OpenRouter needs a key; a custom
  /// endpoint needs a URL and a model (local servers may need no key).
  bool isAiImageGenerationAvailable() {
    if (!aiImageGenerationEnabled) return false;
    switch (aiImageProvider) {
      case openRouterProvider:
        return (imageApiKey ?? '').isNotEmpty;
      case customProvider:
        return (customImageEndpoint ?? '').trim().isNotEmpty &&
            (imageModel ?? '').trim().isNotEmpty;
      default:
        return false;
    }
  }

  /// The key used for the current text provider. OpenRouter shares the key
  /// used for images; a custom endpoint at OpenAI falls back to a key saved
  /// for the old OpenAI option.
  String? get textApiKey {
    switch (aiTextProvider) {
      case openRouterProvider:
        return aiApiKeys[openRouterProvider];
      case customProvider:
        final key = aiApiKeys[customTextKey];
        if (key != null && key.isNotEmpty) return key;
        final endpoint = customTextEndpoint?.trim() ?? '';
        if (Uri.tryParse(endpoint)?.host == 'api.openai.com') {
          return aiApiKeys['openai'];
        }
        return null;
      default:
        return null;
    }
  }

  /// Whether text features can run: OpenRouter needs a key; a custom
  /// endpoint needs a URL and a model (local servers may need no key).
  bool isAiTextAvailable() {
    if (!aiTextEnabled) return false;
    switch (aiTextProvider) {
      case openRouterProvider:
        return (textApiKey ?? '').isNotEmpty;
      case customProvider:
        return (customTextEndpoint ?? '').trim().isNotEmpty &&
            (textModel ?? '').trim().isNotEmpty;
      case onDeviceProvider:
        // Only browsers have a built-in model; whether this one is ready
        // is checked when a request is made.
        return kIsWeb;
      default:
        return false;
    }
  }

  /// The player's style text, or null if they haven't set one.
  String? get savedArtisticDirection {
    final direction = aiArtisticDirections[_directionKey] ??
        aiArtisticDirections[aiImageProvider ?? ''] ??
        aiArtisticDirections.values.firstOrNull;
    return (direction == null || direction.trim().isEmpty) ? null : direction;
  }

  String get artisticDirection =>
      savedArtisticDirection ?? defaultArtisticDirection;

  set artisticDirection(String value) {
    aiArtisticDirections
      ..clear()
      ..[_directionKey] = value;
  }

  // --- Serialization ---

  Map<String, dynamic> toJson() {
    return {
      'sentientAiEnabled': sentientAiEnabled,
      'sentientAiName': sentientAiName,
      'sentientAiPersona': sentientAiPersona,
      'sentientAiImagePath': sentientAiImagePath,
      'aiImageGenerationEnabled': aiImageGenerationEnabled,
      'aiImageProvider': aiImageProvider,
      'imageModel': imageModel,
      'customImageEndpoint': customImageEndpoint,
      'retiredImageProvider': retiredImageProvider,
      'aiTextEnabled': aiTextEnabled,
      'aiTextProvider': aiTextProvider,
      'textModel': textModel,
      'customTextEndpoint': customTextEndpoint,
      'aiTextShareJournal': aiTextShareJournal,
      // aiApiKeys are intentionally not serialized: they live in ApiKeyStore
      // so exported or shared saves never contain credentials.
      'aiArtisticDirections': Map<String, dynamic>.from(aiArtisticDirections),
    };
  }

  factory AiConfig.fromJson(Map<String, dynamic> json) {
    String? provider = json['aiImageProvider'] as String?;
    String? model = json['imageModel'] as String?;
    String? endpoint = json['customImageEndpoint'] as String?;
    String? retired = json['retiredImageProvider'] as String?;

    // Older saves named the image service directly. OpenAI becomes a custom
    // endpoint (its old models are shut down, so the model is chosen again);
    // the other services are no longer supported.
    if (provider == 'openai') {
      provider = customProvider;
      endpoint ??= 'https://api.openai.com/v1';
      model = null;
    } else if (retiredProviders.containsKey(provider)) {
      retired = retiredProviders[provider];
      provider = null;
      model = null;
    }

    return AiConfig(
      sentientAiEnabled: json['sentientAiEnabled'] ?? false,
      sentientAiName: json['sentientAiName'],
      sentientAiPersona: json['sentientAiPersona'],
      sentientAiImagePath: json['sentientAiImagePath'],
      aiImageGenerationEnabled: json['aiImageGenerationEnabled'] ?? false,
      aiImageProvider: provider,
      imageModel: model,
      customImageEndpoint: endpoint,
      retiredImageProvider: retired,
      aiTextEnabled: json['aiTextEnabled'] == true,
      aiTextProvider: _knownProvider(json['aiTextProvider']),
      textModel: json['textModel'] as String?,
      customTextEndpoint: json['customTextEndpoint'] as String?,
      aiTextShareJournal: json['aiTextShareJournal'] != false,
      aiArtisticDirections:
          _parseStringMap(json['aiArtisticDirections'], 'artistic directions'),
    );
  }

  static String? _knownProvider(dynamic value) =>
      value == openRouterProvider ||
              value == customProvider ||
              value == onDeviceProvider
          ? value as String
          : null;

  static Map<String, String> _parseStringMap(dynamic value, String label) {
    if (value == null) return {};
    try {
      final map = Map<String, dynamic>.from(value);
      return map.map((k, v) => MapEntry(k, v.toString()));
    } catch (e) {
      LoggingService().error(
        'Failed to parse $label from JSON',
        tag: 'AiConfig',
        error: e,
        stackTrace: StackTrace.current,
      );
      return {};
    }
  }
}
