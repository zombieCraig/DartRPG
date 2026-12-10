import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/ai_config.dart';
import '../services/ai_text/chat_backend.dart';
import '../services/ai_text/story_prompts.dart';
import '../utils/logging_service.dart';

/// Optional AI text: oracle interpretation and the Sentient AI's voice,
/// through OpenRouter or any OpenAI-compatible chat server.
class AiTextProvider extends ChangeNotifier {
  final http.Client _client;

  /// Model lists by provider and endpoint, fetched once per app run.
  final Map<String, Future<List<TextModelInfo>>> _modelCache = {};

  AiTextProvider({http.Client? client}) : _client = client ?? http.Client();

  /// Builds the backend for [config]'s text provider, or null if none is
  /// chosen.
  ChatBackend? backendFor(AiConfig config) {
    switch (config.aiTextProvider) {
      case AiConfig.openRouterProvider:
        return ChatBackend.openRouter(config.textApiKey, _client);
      case AiConfig.customProvider:
        final endpoint = config.customTextEndpoint;
        if (endpoint == null || endpoint.trim().isEmpty) return null;
        return ChatBackend(
          baseUrl: endpoint,
          apiKey: config.textApiKey,
          isOpenRouter: false,
          client: _client,
        );
      default:
        return null;
    }
  }

  /// Models available for [config]'s provider. Failed lookups aren't
  /// cached, so the next call retries.
  Future<List<TextModelInfo>> listModels(AiConfig config,
      {bool refresh = false}) {
    final backend = backendFor(config);
    if (backend == null) return Future.value(const []);
    final key = '${config.aiTextProvider}|${config.customTextEndpoint ?? ''}';
    if (refresh) _modelCache.remove(key);
    return _modelCache[key] ??= backend.listModels().catchError(
      (Object e) {
        _modelCache.remove(key);
        throw e;
      },
    );
  }

  /// The model requests will use: the saved choice, else (OpenRouter only)
  /// the app's default.
  String? effectiveModel(AiConfig config) {
    final saved = config.textModel?.trim();
    if (saved != null && saved.isNotEmpty) return saved;
    return config.aiTextProvider == AiConfig.openRouterProvider
        ? ChatBackend.preferredOpenRouterModel
        : null;
  }

  /// Sends [prompt] and returns the reply.
  Future<String> generate(AiConfig config, StoryPrompt prompt,
      {required String feature, int maxTokens = 300}) async {
    final backend = backendFor(config);
    final model = effectiveModel(config);
    if (!config.isAiTextAvailable() || backend == null || model == null) {
      throw const AiTextException('Set up AI text in Game Settings first.');
    }
    final log = LoggingService();
    final watch = Stopwatch()..start();
    try {
      final text = await backend.complete(
        model: model,
        system: prompt.system,
        user: prompt.user,
        maxTokens: maxTokens,
      );
      log.info(
        'AI text ($feature) from $model in ${watch.elapsedMilliseconds} ms, '
        '${text.length} chars',
        tag: 'AiTextProvider',
      );
      return text;
    } catch (e) {
      log.warning('AI text ($feature) with $model failed: $e',
          tag: 'AiTextProvider');
      rethrow;
    }
  }
}
