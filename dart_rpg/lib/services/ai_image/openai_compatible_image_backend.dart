import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'image_backend.dart';

/// Image generation through any server that speaks OpenAI's images API:
/// OpenAI itself, or a local or self-hosted server.
class OpenAiCompatibleImageBackend implements ImageBackend {
  static const String openAiBaseUrl = 'https://api.openai.com/v1';

  /// Base URL up to and including the version segment, e.g.
  /// `https://api.openai.com/v1` or `http://localhost:8080/v1`.
  final String baseUrl;
  final String? apiKey;
  final http.Client _client;

  OpenAiCompatibleImageBackend({
    required String baseUrl,
    this.apiKey,
    http.Client? client,
  })  : baseUrl = normalizeBaseUrl(baseUrl),
        _client = client ?? http.Client();

  /// Trims whitespace and trailing slashes.
  static String normalizeBaseUrl(String url) =>
      url.trim().replaceAll(RegExp(r'/+$'), '');

  static bool isOpenAi(String? url) =>
      url != null && Uri.tryParse(normalizeBaseUrl(url))?.host == 'api.openai.com';

  Map<String, String> get _headers => {
        if (apiKey != null && apiKey!.isNotEmpty)
          'Authorization': 'Bearer $apiKey',
        'Content-Type': 'application/json',
      };

  /// Lists the server's models. OpenAI lists every model it has, so for
  /// OpenAI only image models are kept; other servers are listed as-is.
  @override
  Future<List<ImageModelInfo>> listModels() async {
    final response =
        await _client.get(Uri.parse('$baseUrl/models'), headers: _headers);
    if (response.statusCode != 200) throw errorFromResponse(response);
    final body = jsonDecode(response.body);
    final data = body is Map ? body['data'] : null;
    if (data is! List) return [];
    final ids = data
        .whereType<Map<dynamic, dynamic>>()
        .map((m) => m['id'])
        .whereType<String>()
        .where((id) => !isOpenAi(baseUrl) || id.contains('image'))
        .toList()
      ..sort();
    return [for (final id in ids) ImageModelInfo(id: id, name: id)];
  }

  @override
  Future<GeneratedImage> generate({
    required String prompt,
    required String model,
    String? aspectRatio,
    Uint8List? referenceImage,
  }) async {
    // response_format is left out: newer OpenAI image models reject it and
    // always answer in base64; older servers may answer with a URL instead.
    final response = await _client.post(
      Uri.parse('$baseUrl/images/generations'),
      headers: _headers,
      body: jsonEncode({'model': model, 'prompt': prompt, 'n': 1}),
    );
    if (response.statusCode != 200) throw errorFromResponse(response);
    return readFirstImage(
        Map<String, dynamic>.from(jsonDecode(response.body) as Map), _client);
  }
}
