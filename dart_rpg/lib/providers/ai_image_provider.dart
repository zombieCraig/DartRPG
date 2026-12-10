import 'package:flutter/foundation.dart';
import 'package:collection/collection.dart';
import 'package:http/http.dart' as http;

import '../models/ai_config.dart';
import '../models/location.dart';
import '../services/ai_image/image_backend.dart';
import '../services/ai_image/openai_compatible_image_backend.dart';
import '../services/ai_image/openrouter_image_backend.dart';
import '../utils/logging_service.dart';

/// Generates images with the provider chosen in a game's [AiConfig]:
/// OpenRouter, or any OpenAI-compatible server.
class AiImageProvider extends ChangeNotifier {
  final http.Client? _client;

  /// Model lists by provider and endpoint, fetched once per app run.
  final Map<String, Future<List<ImageModelInfo>>> _modelCache = {};

  AiImageProvider({http.Client? client}) : _client = client;

  /// Builds the backend for [config]'s provider, or null if none is chosen.
  ImageBackend? backendFor(AiConfig config) {
    switch (config.aiImageProvider) {
      case AiConfig.openRouterProvider:
        return OpenRouterImageBackend(
            apiKey: config.imageApiKey, client: _client);
      case AiConfig.customProvider:
        final endpoint = config.customImageEndpoint;
        if (endpoint == null || endpoint.trim().isEmpty) return null;
        return OpenAiCompatibleImageBackend(
            baseUrl: endpoint, apiKey: config.imageApiKey, client: _client);
      default:
        return null;
    }
  }

  String _cacheKey(AiConfig config) =>
      '${config.aiImageProvider}|${config.customImageEndpoint ?? ''}';

  /// Models available for [config]'s provider. Failed lookups aren't
  /// cached, so the next call retries.
  Future<List<ImageModelInfo>> listModels(AiConfig config,
      {bool refresh = false}) {
    final backend = backendFor(config);
    if (backend == null) return Future.value(const []);
    final key = _cacheKey(config);
    if (refresh) _modelCache.remove(key);
    return _modelCache[key] ??= backend.listModels().catchError(
      (Object e) {
        _modelCache.remove(key);
        throw e;
      },
    );
  }

  /// The model generation will use: the saved choice, else (OpenRouter
  /// only) the preferred default if listed, else the first listed model.
  String? effectiveModel(AiConfig config, List<ImageModelInfo> models) {
    final saved = config.imageModel;
    if (saved != null && saved.isNotEmpty) return saved;
    if (config.aiImageProvider != AiConfig.openRouterProvider) return null;
    final preferred = models.firstWhereOrNull(
        (m) => m.id == OpenRouterImageBackend.preferredDefaultModel);
    return preferred?.id ?? models.firstOrNull?.id;
  }

  /// Generates one image for [prompt]. A square image is requested when
  /// the model supports choosing; [referenceImage] is sent only to models
  /// that accept one. Returns the image and the model used.
  Future<({GeneratedImage image, String model, bool usedReference})> generate(
    AiConfig config,
    String prompt, {
    Uint8List? referenceImage,
  }) async {
    final backend = backendFor(config);
    if (backend == null) {
      throw const ImageGenerationException(
          'Choose an image provider in Game Settings first.');
    }

    List<ImageModelInfo> models = const [];
    try {
      models = await listModels(config);
    } catch (e) {
      // Generation can still work with a saved model; capabilities just
      // aren't known, so optional parameters are left out.
      LoggingService().warning('Could not list image models: $e',
          tag: 'AiImageProvider');
    }

    final model = effectiveModel(config, models) ??
        (config.aiImageProvider == AiConfig.openRouterProvider
            ? OpenRouterImageBackend.preferredDefaultModel
            : null);
    if (model == null) {
      throw const ImageGenerationException(
          'Choose an image model in Game Settings first.');
    }
    final info = models.firstWhereOrNull((m) => m.id == model);
    final aspectRatio =
        (info?.aspectRatios.contains('1:1') ?? false) ? '1:1' : null;
    final useReference =
        referenceImage != null && (info?.supportsReferenceImages ?? false);

    LoggingService().info(
      'Generating image with ${config.aiImageProvider} model $model'
      '${useReference ? ' (with reference image)' : ''}',
      tag: 'AiImageProvider',
    );
    final image = await backend.generate(
      prompt: prompt,
      model: model,
      aspectRatio: aspectRatio,
      referenceImage: useReference ? referenceImage : null,
    );
    return (image: image, model: model, usedReference: useReference);
  }

  /// Generate a context-aware prompt based on the provided object.
  /// 
  /// [contextObject] - The object to generate a prompt from (Character, Location, JournalEntry, etc.)
  /// [contextType] - The type of context object (e.g., "character", "location", "journal")
  /// [game] - The game object containing settings like artistic direction
  /// 
  /// Returns a prompt string that can be used for image generation.
  String generateContextAwarePrompt(dynamic contextObject, String contextType, dynamic game) {
    switch (contextType.toLowerCase()) {
      case 'character':
        return _generateCharacterPrompt(contextObject, game);
      case 'location':
        return _generateLocationPrompt(contextObject, game);
      case 'journal':
        return _generateJournalPrompt(contextObject, game);
      default:
        return _generateGenericPrompt(game);
    }
  }
  
  /// Generate a prompt for a character.
  String _generateCharacterPrompt(dynamic character, dynamic game) {
    final List<String> promptParts = [];
    
    // Add name
    promptParts.add(character.name);
    
    // Add character type (cyberpunk hacker, etc.)
    promptParts.add("cyberpunk hacker");
    
    // Add physical description from bio if available
    if (character.bio != null && character.bio!.isNotEmpty) {
      promptParts.add(character.bio!);
    }
    
    // Add other details if available (for NPCs)
    if (character.firstLook != null && character.firstLook!.isNotEmpty) {
      promptParts.add(character.firstLook!);
    }
    
    if (character.trademarkAvatar != null && character.trademarkAvatar!.isNotEmpty) {
      promptParts.add("with ${character.trademarkAvatar}");
    }
    
    // Add artistic direction from game settings
    final artisticDirection =
        game?.aiConfig.savedArtisticDirection ?? "detailed portrait, cyberpunk style, digital art";
    promptParts.add(artisticDirection);
    
    return promptParts.join(", ");
  }
  
  /// Generate a prompt for a location.
  String _generateLocationPrompt(dynamic location, dynamic game) {
    final List<String> promptParts = [];
    
    // Add name
    promptParts.add(location.name);
    
    // Add description if available
    if (location.description != null && location.description!.isNotEmpty) {
      promptParts.add(location.description!);
    }
    
    // Add segment information
    String segmentDescription = "digital environment";
    if (location.segment != null) {
      if (location.segment == LocationSegment.core) {
        segmentDescription = "secure digital environment, clean interface";
      } else if (location.segment == LocationSegment.corpNet) {
        segmentDescription = "corporate network, sleek and professional, high security";
      } else if (location.segment == LocationSegment.govNet) {
        segmentDescription = "government system, bureaucratic, heavily monitored";
      } else if (location.segment == LocationSegment.darkNet) {
        segmentDescription = "dark web, chaotic, dangerous digital space";
      }
    }
    promptParts.add(segmentDescription);
    
    // Add artistic direction from game settings
    final artisticDirection =
        game?.aiConfig.savedArtisticDirection ?? "cyberpunk digital location, detailed illustration";
    promptParts.add(artisticDirection);
    
    return promptParts.join(", ");
  }
  
  /// Generate a prompt for a journal entry.
  String _generateJournalPrompt(dynamic entry, dynamic game) {
    final List<String> promptParts = [];
    
    // Remove markdown formatting more comprehensively
    String plainText = entry.content;
    
    // Remove bold formatting
    plainText = plainText.replaceAll(RegExp(r'\*\*(.*?)\*\*'), r'$1');
    
    // Remove italic formatting
    plainText = plainText.replaceAll(RegExp(r'\*(.*?)\*'), r'$1');
    
    // Remove heading formatting (all levels)
    plainText = plainText.replaceAll(RegExp(r'#{1,6}\s(.*)'), r'$1');
    
    // Remove images
    plainText = plainText.replaceAll(RegExp(r'!\[(.*?)\]\(.*?\)'), '');
    
    // Remove links but keep the text
    plainText = plainText.replaceAll(RegExp(r'\[(.*?)\]\(.*?\)'), r'$1');
    
    // Remove bullet points and numbered lists
    plainText = plainText.replaceAll(RegExp(r'^\s*[-*+]\s+', multiLine: true), '');
    plainText = plainText.replaceAll(RegExp(r'^\s*\d+\.\s+', multiLine: true), '');
    
    // Remove blockquotes
    plainText = plainText.replaceAll(RegExp(r'^\s*>\s+', multiLine: true), '');
    
    // Remove code blocks
    plainText = plainText.replaceAll(RegExp(r'```.*?```', dotAll: true), '');
    plainText = plainText.replaceAll(RegExp(r'`(.*?)`'), r'$1');
    
    // Remove horizontal rules
    plainText = plainText.replaceAll(RegExp(r'^\s*[-*_]{3,}\s*$', multiLine: true), '');
    
    // Remove extra whitespace and normalize
    plainText = plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    
    // Extract first 100-150 words or characters as a summary
    final words = plainText.split(' ');
    final summary = words.take(30).join(' ');
    
    // Add summary
    promptParts.add(summary);
    
    // Add artistic direction from game settings
    final artisticDirection =
        game?.aiConfig.savedArtisticDirection ?? "cyberpunk scene, digital art, detailed illustration";
    promptParts.add(artisticDirection);
    
    return promptParts.join(", ");
  }
  
  /// Generate a generic prompt.
  String _generateGenericPrompt(dynamic game) {
    return game?.aiConfig.savedArtisticDirection ??
        "cyberpunk digital scene, detailed illustration, digital art";
  }
}
