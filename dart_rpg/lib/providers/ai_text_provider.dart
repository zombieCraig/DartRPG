import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/ai_config.dart';
import '../services/ai_text/chat_backend.dart';
import '../services/ai_text/on_device_text.dart';
import '../services/ai_text/story_prompts.dart';
import '../utils/logging_service.dart';

/// Optional AI text: oracle interpretation and the Sentient AI's voice,
/// through OpenRouter or any OpenAI-compatible chat server.
class AiTextProvider extends ChangeNotifier {
  final http.Client _client;

  /// Model lists by provider and endpoint, fetched once per app run.
  final Map<String, Future<List<TextModelInfo>>> _modelCache = {};

  /// The browser's built-in model; replaceable in tests.
  final Future<OnDeviceStatus> Function() _onDeviceStatus;
  final Future<String> Function({required String system, required String user})
      _onDevicePrompt;
  final Future<void> Function({void Function(double progress)? onProgress})
      _onDeviceDownload;

  AiTextProvider({
    http.Client? client,
    Future<OnDeviceStatus> Function()? onDeviceStatus,
    Future<String> Function({required String system, required String user})?
        onDevicePrompt,
    Future<void> Function({void Function(double progress)? onProgress})?
        onDeviceDownload,
  })  : _client = client ?? http.Client(),
        _onDeviceStatus = onDeviceStatus ?? OnDeviceText.status,
        _onDevicePrompt = onDevicePrompt ?? OnDeviceText.prompt,
        _onDeviceDownload = onDeviceDownload ?? OnDeviceText.download;

  /// Whether the browser's built-in model is ready, downloadable, etc.
  Future<OnDeviceStatus> onDeviceStatus() => _onDeviceStatus();

  /// Downloads the built-in model. Call from a button press.
  Future<void> downloadOnDeviceModel(
          {void Function(double progress)? onProgress}) =>
      _onDeviceDownload(onProgress: onProgress);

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
    if (config.aiTextProvider == AiConfig.onDeviceProvider &&
        config.aiTextEnabled) {
      return _generateOnDevice(prompt, feature);
    }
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

  Future<String> _generateOnDevice(StoryPrompt prompt, String feature) async {
    final status = await _onDeviceStatus();
    switch (status) {
      case OnDeviceStatus.available:
        break;
      case OnDeviceStatus.downloadable:
        throw const AiTextException('Download the on-device model in Game '
            'Settings → AI Text first.');
      case OnDeviceStatus.downloading:
        throw const AiTextException(
            'The on-device model is still downloading. Try again shortly.');
      case OnDeviceStatus.unavailable:
        throw const AiTextException(
            "This device can't run Chrome's built-in model. Choose "
            'OpenRouter or a custom server in Game Settings.');
      case OnDeviceStatus.unsupported:
        throw const AiTextException(
            "This browser has no built-in AI model. It needs Chrome 148 or "
            'newer on a computer.');
    }
    final log = LoggingService();
    final watch = Stopwatch()..start();
    try {
      final text =
          await _onDevicePrompt(system: prompt.system, user: prompt.user);
      if (text.isEmpty) {
        throw const AiTextException('The on-device model returned no text.');
      }
      log.info(
        'AI text ($feature) on device in ${watch.elapsedMilliseconds} ms, '
        '${text.length} chars',
        tag: 'AiTextProvider',
      );
      return text;
    } on AiTextException {
      rethrow;
    } catch (e) {
      log.warning('AI text ($feature) on device failed: $e',
          tag: 'AiTextProvider');
      throw AiTextException('The on-device model failed: $e');
    }
  }
}
