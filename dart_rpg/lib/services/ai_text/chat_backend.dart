import 'dart:convert';

import 'package:http/http.dart' as http;

import '../ai_image/image_backend.dart' show errorFromResponse;
import '../ai_image/openai_compatible_image_backend.dart'
    show OpenAiCompatibleImageBackend;
import '../ai_image/openrouter_image_backend.dart' show OpenRouterImageBackend;

/// A text model the player can pick from.
class TextModelInfo {
  final String id;
  final String name;

  /// US dollars per million input / output tokens, when the service says.
  final double? inputPricePerMillion;
  final double? outputPricePerMillion;

  const TextModelInfo({
    required this.id,
    required this.name,
    this.inputPricePerMillion,
    this.outputPricePerMillion,
  });

  /// Short price note for menus, e.g. "\$0.10 / \$0.50 per M tokens".
  String? get priceLabel {
    final input = inputPricePerMillion;
    final output = outputPricePerMillion;
    if (input == null || output == null) return null;
    if (input == 0 && output == 0) return 'free';
    return '\$${_money(input)} / \$${_money(output)} per M tokens';
  }

  /// Two decimals, or three for sub-cent prices like \$0.045.
  static String _money(double value) {
    final mills = (value * 1000).round();
    return mills % 10 == 0
        ? (mills / 1000).toStringAsFixed(2)
        : (mills / 1000).toStringAsFixed(3);
  }
}

/// A failed text request, with a message fit to show the player.
class AiTextException implements Exception {
  final String message;
  final int? statusCode;

  const AiTextException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Client for OpenAI-style `chat/completions`, which OpenRouter, OpenAI,
/// Ollama, LM Studio and most other servers accept.
class ChatBackend {
  final String baseUrl;
  final String? apiKey;

  /// OpenRouter: filters its model list to text models and adds an app
  /// title header so the player can recognise the app's usage.
  final bool isOpenRouter;
  final http.Client client;

  ChatBackend({
    required String baseUrl,
    required this.apiKey,
    required this.isOpenRouter,
    required this.client,
  }) : baseUrl = OpenAiCompatibleImageBackend.normalizeBaseUrl(baseUrl);

  factory ChatBackend.openRouter(String? apiKey, http.Client client) =>
      ChatBackend(
        baseUrl: OpenRouterImageBackend.baseUrl,
        apiKey: apiKey,
        isOpenRouter: true,
        client: client,
      );

  /// A cheap, capable model; an alias OpenRouter keeps pointed at the
  /// newest version, so it won't be retired the way image models were.
  static const String preferredOpenRouterModel =
      '~anthropic/claude-haiku-latest';

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (apiKey != null && apiKey!.isNotEmpty)
          'Authorization': 'Bearer $apiKey',
        if (isOpenRouter) 'X-Title': 'Fe-Runners Journal',
      };

  Future<List<TextModelInfo>> listModels() async {
    final http.Response response;
    try {
      response =
          await client.get(Uri.parse('$baseUrl/models'), headers: _headers);
    } catch (e) {
      throw AiTextException(_unreachable(e));
    }
    if (response.statusCode != 200) throw _error(response);

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final data = decoded is Map ? decoded['data'] : null;
    if (data is! List) return const [];

    final models = <TextModelInfo>[];
    for (final item in data.whereType<Map<dynamic, dynamic>>()) {
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      if (isOpenRouter && !_isOpenRouterTextModel(item, id)) continue;
      final pricing = item['pricing'];
      models.add(TextModelInfo(
        id: id,
        name: (item['name'] as String?) ?? id,
        inputPricePerMillion: _perMillion(pricing, 'prompt'),
        outputPricePerMillion: _perMillion(pricing, 'completion'),
      ));
    }
    models.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return models;
  }

  /// Text-only output, and not a batch/TEE variant or a pay-per-route
  /// router whose price is unknown.
  static bool _isOpenRouterTextModel(Map<dynamic, dynamic> item, String id) {
    final colon = id.indexOf(':');
    if (colon != -1 && id.substring(colon) != ':free') return false;
    final architecture = item['architecture'];
    final outputs =
        architecture is Map ? architecture['output_modalities'] : null;
    if (outputs is List && (outputs.length != 1 || outputs.first != 'text')) {
      return false;
    }
    final price = _perMillion(item['pricing'], 'prompt');
    return price == null || price >= 0;
  }

  static double? _perMillion(dynamic pricing, String field) {
    if (pricing is! Map) return null;
    final value = double.tryParse('${pricing[field]}');
    return value == null ? null : value * 1000000;
  }

  /// Sends one system + user message and returns the reply text.
  Future<String> complete({
    required String model,
    required String system,
    required String user,
    int maxTokens = 300,
  }) async {
    final body = {
      'model': model,
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': user},
      ],
      'max_tokens': maxTokens,
      'temperature': 0.9,
    };
    final http.Response response;
    try {
      response = await client.post(
        Uri.parse('$baseUrl/chat/completions'),
        headers: _headers,
        body: jsonEncode(body),
      );
    } catch (e) {
      throw AiTextException(_unreachable(e));
    }
    if (response.statusCode != 200) throw _error(response);

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    final choices = decoded is Map ? decoded['choices'] : null;
    if (choices is List && choices.isNotEmpty && choices.first is Map) {
      final message = (choices.first as Map)['message'];
      final content = message is Map ? message['content'] : null;
      final text = _contentText(content).trim();
      if (text.isNotEmpty) return text;
    }
    throw const AiTextException('The AI service returned no text.');
  }

  /// `content` is usually a string; some servers send a list of parts.
  static String _contentText(dynamic content) {
    if (content is String) return content;
    if (content is List) {
      return content
          .whereType<Map<dynamic, dynamic>>()
          .map((part) => part['text'])
          .whereType<String>()
          .join();
    }
    return '';
  }

  String _unreachable(Object e) =>
      'Could not reach $baseUrl. Check the address and that the server '
      'allows requests from this app. ($e)';

  static AiTextException _error(http.Response response) {
    final e = errorFromResponse(response, service: 'AI service');
    return AiTextException(e.message, statusCode: e.statusCode);
  }
}
