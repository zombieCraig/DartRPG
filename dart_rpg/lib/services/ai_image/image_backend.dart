import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// An image model a backend can generate with.
class ImageModelInfo {
  final String id;
  final String name;

  /// Aspect ratios the model accepts, or empty when unknown / not settable.
  final List<String> aspectRatios;

  /// Whether the model accepts reference images (e.g. a character portrait).
  final bool supportsReferenceImages;

  const ImageModelInfo({
    required this.id,
    required this.name,
    this.aspectRatios = const [],
    this.supportsReferenceImages = false,
  });
}

/// One generated image, already downloaded.
class GeneratedImage {
  final Uint8List bytes;
  final String? mediaType;

  const GeneratedImage(this.bytes, {this.mediaType});
}

/// A failed image request, with a message fit to show the player.
class ImageGenerationException implements Exception {
  final String message;
  final int? statusCode;

  const ImageGenerationException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// A service that turns a text prompt into images.
abstract class ImageBackend {
  /// Models the player can pick from.
  Future<List<ImageModelInfo>> listModels();

  /// Generates one image for [prompt] with [model].
  ///
  /// [aspectRatio] is sent only if the model supports it. [referenceImage]
  /// (PNG/JPEG bytes) is sent only if the model accepts reference images.
  Future<GeneratedImage> generate({
    required String prompt,
    required String model,
    String? aspectRatio,
    Uint8List? referenceImage,
  });
}

/// Reads the `data` array of an images response: inline base64 or, failing
/// that, a URL which is downloaded straight away (provider URLs expire).
Future<GeneratedImage> readFirstImage(
  Map<String, dynamic> body,
  http.Client client,
) async {
  final data = body['data'];
  if (data is! List || data.isEmpty || data.first is! Map) {
    throw const ImageGenerationException('The service returned no image.');
  }
  final first = Map<String, dynamic>.from(data.first as Map);
  final mediaType = first['media_type'] as String?;
  final b64 = first['b64_json'];
  if (b64 is String && b64.isNotEmpty) {
    return GeneratedImage(base64Decode(b64), mediaType: mediaType);
  }
  final url = first['url'];
  if (url is String && url.isNotEmpty) {
    if (url.startsWith('data:')) {
      return GeneratedImage(UriData.parse(url).contentAsBytes(),
          mediaType: mediaType);
    }
    final response = await client.get(Uri.parse(url));
    if (response.statusCode != 200) {
      throw ImageGenerationException(
          'Could not download the generated image (HTTP ${response.statusCode}).');
    }
    return GeneratedImage(response.bodyBytes, mediaType: mediaType);
  }
  throw const ImageGenerationException('The service returned no image.');
}

/// Turns an error response into a short message for the player.
ImageGenerationException errorFromResponse(
  http.Response response, {
  String service = 'image service',
}) {
  String? detail;
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map && decoded['error'] is Map) {
      detail = (decoded['error'] as Map)['message']?.toString();
    } else if (decoded is Map && decoded['error'] is String) {
      detail = decoded['error'] as String;
    }
  } catch (_) {
    // Not JSON; fall through to the status-based message.
  }
  final status = response.statusCode;
  final prefix = switch (status) {
    401 => 'The API key was rejected',
    402 => 'Not enough credit on the account',
    403 => 'The request was refused',
    404 => 'Model or endpoint not found',
    429 => 'Too many requests; try again shortly',
    _ => 'The $service answered HTTP $status',
  };
  return ImageGenerationException(
    detail == null || detail.isEmpty ? '$prefix.' : '$prefix: $detail',
    statusCode: status,
  );
}

/// `data:` URL for reference image bytes, guessing PNG vs JPEG.
String imageDataUrl(Uint8List bytes) {
  final isJpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  return 'data:image/${isJpeg ? 'jpeg' : 'png'};base64,${base64Encode(bytes)}';
}
