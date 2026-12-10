import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'image_backend.dart';

/// Image generation through OpenRouter's Image API.
///
/// One key gives access to many providers' models, and the model list is
/// fetched live, so retired models drop out instead of breaking the app.
class OpenRouterImageBackend implements ImageBackend {
  static const String baseUrl = 'https://openrouter.ai/api/v1';

  /// Preselected when the player hasn't chosen a model yet, if still listed.
  static const String preferredDefaultModel = 'google/gemini-3.1-flash-image';

  final String? apiKey;
  final http.Client _client;

  OpenRouterImageBackend({this.apiKey, http.Client? client})
      : _client = client ?? http.Client();

  Map<String, String> get _headers => {
        if (apiKey != null) 'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
        'X-Title': 'Fe-Runners Journal',
      };

  @override
  Future<List<ImageModelInfo>> listModels() async {
    final response = await _client.get(
      Uri.parse('$baseUrl/images/models'),
      headers: _headers,
    );
    if (response.statusCode != 200) throw errorFromResponse(response);
    final body = jsonDecode(response.body);
    final data = body is Map ? body['data'] : null;
    if (data is! List) return [];
    final models = <ImageModelInfo>[];
    for (final entry in data) {
      if (entry is! Map) continue;
      final id = entry['id'];
      if (id is! String) continue;
      final params = entry['supported_parameters'];
      final paramMap = params is Map ? params : const {};
      final aspect = paramMap['aspect_ratio'];
      final refs = paramMap['input_references'];
      // Edit-only models need at least one reference image; they can't
      // generate from a prompt alone, so they aren't offered.
      if (refs is Map && (refs['min'] is num) && (refs['min'] as num) >= 1) {
        continue;
      }
      models.add(ImageModelInfo(
        id: id,
        name: (entry['name'] as String?) ?? id,
        aspectRatios: aspect is Map && aspect['values'] is List
            ? (aspect['values'] as List).whereType<String>().toList()
            : const [],
        supportsReferenceImages: refs is Map,
      ));
    }
    return models;
  }

  @override
  Future<GeneratedImage> generate({
    required String prompt,
    required String model,
    String? aspectRatio,
    Uint8List? referenceImage,
  }) async {
    if (apiKey == null || apiKey!.isEmpty) {
      throw const ImageGenerationException('Connect an OpenRouter account first.');
    }
    final payload = <String, dynamic>{
      'model': model,
      'prompt': prompt,
      'n': 1,
      'response_format': 'b64_json',
      if (aspectRatio != null) 'aspect_ratio': aspectRatio,
      if (referenceImage != null)
        'input_references': [
          {
            'type': 'image_url',
            'image_url': {'url': imageDataUrl(referenceImage)},
          }
        ],
    };
    final response = await _client.post(
      Uri.parse('$baseUrl/images'),
      headers: _headers,
      body: jsonEncode(payload),
    );
    if (response.statusCode != 200) throw errorFromResponse(response);
    return readFirstImage(
        Map<String, dynamic>.from(jsonDecode(response.body) as Map), _client);
  }
}
