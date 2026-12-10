import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_rpg/models/ai_config.dart';
import 'package:dart_rpg/providers/ai_image_provider.dart';
import 'package:dart_rpg/services/ai_image/image_backend.dart';
import 'package:dart_rpg/services/ai_image/openai_compatible_image_backend.dart';
import 'package:dart_rpg/services/ai_image/openrouter_image_backend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
final _jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 9]);

String _modelsFixture() =>
    File('test/fixtures/openrouter_image_models.json').readAsStringSync();

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('OpenRouterImageBackend', () {
    test('lists models with their options and skips edit-only models',
        () async {
      final client = MockClient((request) async {
        expect(request.url.toString(),
            'https://openrouter.ai/api/v1/images/models');
        return http.Response(_modelsFixture(), 200);
      });
      final models =
          await OpenRouterImageBackend(client: client).listModels();

      expect(models.map((m) => m.id), isNot(contains('krea/k3-edit')));
      final gemini =
          models.firstWhere((m) => m.id == 'google/gemini-3.1-flash-image');
      expect(gemini.name, contains('Nano Banana 2'));
      expect(gemini.aspectRatios, contains('1:1'));
      expect(gemini.supportsReferenceImages, isTrue);
      final panorama =
          models.firstWhere((m) => m.id == 'tencent/hy-world-2.1-panorama');
      expect(panorama.aspectRatios, isEmpty);
      expect(panorama.supportsReferenceImages, isFalse);
    });

    test('sends the prompt and options and decodes the base64 image',
        () async {
      late Map<String, dynamic> sent;
      late Map<String, String> headers;
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.toString(), 'https://openrouter.ai/api/v1/images');
        headers = request.headers;
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'data': [
            {'b64_json': base64Encode(_png), 'media_type': 'image/png'}
          ]
        });
      });

      final image = await OpenRouterImageBackend(apiKey: 'sk-or', client: client)
          .generate(
        prompt: 'a neon alley',
        model: 'google/gemini-3.1-flash-image',
        aspectRatio: '1:1',
        referenceImage: _jpeg,
      );

      expect(image.bytes, _png);
      expect(image.mediaType, 'image/png');
      expect(headers['Authorization'], 'Bearer sk-or');
      expect(sent['model'], 'google/gemini-3.1-flash-image');
      expect(sent['prompt'], 'a neon alley');
      expect(sent['n'], 1);
      expect(sent['response_format'], 'b64_json');
      expect(sent['aspect_ratio'], '1:1');
      final ref = (sent['input_references'] as List).single as Map;
      expect(ref['type'], 'image_url');
      expect((ref['image_url'] as Map)['url'],
          startsWith('data:image/jpeg;base64,'));
    });

    test('leaves out options that were not given', () async {
      late Map<String, dynamic> sent;
      final client = MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'data': [
            {'b64_json': base64Encode(_png)}
          ]
        });
      });
      await OpenRouterImageBackend(apiKey: 'k', client: client)
          .generate(prompt: 'p', model: 'm');
      expect(sent.containsKey('aspect_ratio'), isFalse);
      expect(sent.containsKey('input_references'), isFalse);
    });

    test('refuses to generate without a key', () async {
      final client = MockClient((_) async => fail('no request expected'));
      expect(
        () => OpenRouterImageBackend(client: client)
            .generate(prompt: 'p', model: 'm'),
        throwsA(isA<ImageGenerationException>()),
      );
    });

    test('explains a payment error', () async {
      final client = MockClient((_) async => _json({
            'error': {'message': 'Insufficient credits', 'code': 402}
          }, 402));
      await expectLater(
        OpenRouterImageBackend(apiKey: 'k', client: client)
            .generate(prompt: 'p', model: 'm'),
        throwsA(isA<ImageGenerationException>()
            .having((e) => e.statusCode, 'statusCode', 402)
            .having((e) => e.message, 'message',
                'Not enough credit on the account: Insufficient credits')),
      );
    });
  });

  group('OpenAiCompatibleImageBackend', () {
    test('only lists image models from OpenAI', () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://api.openai.com/v1/models');
        expect(request.headers['Authorization'], 'Bearer sk-1');
        return _json({
          'data': [
            {'id': 'gpt-5'},
            {'id': 'gpt-image-2'},
            {'id': 'chatgpt-image-latest'},
          ]
        });
      });
      final models = await OpenAiCompatibleImageBackend(
        baseUrl: 'https://api.openai.com/v1/',
        apiKey: 'sk-1',
        client: client,
      ).listModels();
      expect(models.map((m) => m.id), ['chatgpt-image-latest', 'gpt-image-2']);
    });

    test('lists every model from other servers, without a key', () async {
      final client = MockClient((request) async {
        expect(request.headers.containsKey('Authorization'), isFalse);
        return _json({
          'data': [
            {'id': 'flux-schnell'},
            {'id': 'sdxl'},
          ]
        });
      });
      final models = await OpenAiCompatibleImageBackend(
        baseUrl: 'http://localhost:8080/v1',
        client: client,
      ).listModels();
      expect(models.map((m) => m.id), ['flux-schnell', 'sdxl']);
    });

    test('generates without response_format and downloads URL results',
        () async {
      final client = MockClient((request) async {
        if (request.url.toString() == 'http://localhost:8080/v1/images/generations') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body, {'model': 'sdxl', 'prompt': 'p', 'n': 1});
          return _json({
            'data': [
              {'url': 'http://localhost:8080/files/1.png'}
            ]
          });
        }
        expect(request.url.toString(), 'http://localhost:8080/files/1.png');
        return http.Response.bytes(_png, 200);
      });
      final image = await OpenAiCompatibleImageBackend(
        baseUrl: 'http://localhost:8080/v1',
        client: client,
      ).generate(prompt: 'p', model: 'sdxl');
      expect(image.bytes, _png);
    });
  });

  group('AiImageProvider.generate', () {
    AiConfig openRouterConfig() => AiConfig(
          aiImageGenerationEnabled: true,
          aiImageProvider: AiConfig.openRouterProvider,
          aiApiKeys: {'openrouter': 'sk-or'},
        );

    test('uses the preferred default model with a square image', () async {
      Map<String, dynamic>? sent;
      final client = MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(_modelsFixture(), 200);
        }
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'data': [
            {'b64_json': base64Encode(_png)}
          ]
        });
      });
      final provider = AiImageProvider(client: client);

      final result = await provider.generate(openRouterConfig(), 'p',
          referenceImage: _png);

      expect(result.model, OpenRouterImageBackend.preferredDefaultModel);
      expect(result.usedReference, isTrue);
      expect(sent!['aspect_ratio'], '1:1');
      expect(sent!['input_references'], hasLength(1));
    });

    test('drops options a model does not support', () async {
      Map<String, dynamic>? sent;
      final client = MockClient((request) async {
        if (request.method == 'GET') {
          return http.Response(_modelsFixture(), 200);
        }
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return _json({
          'data': [
            {'b64_json': base64Encode(_png)}
          ]
        });
      });
      final config = openRouterConfig()
        ..imageModel = 'tencent/hy-world-2.1-panorama';

      final result = await AiImageProvider(client: client)
          .generate(config, 'p', referenceImage: _png);

      expect(result.model, 'tencent/hy-world-2.1-panorama');
      expect(result.usedReference, isFalse);
      expect(sent!.containsKey('aspect_ratio'), isFalse);
      expect(sent!.containsKey('input_references'), isFalse);
    });

    test('still generates with the saved model if the list fails', () async {
      var listCalls = 0;
      final client = MockClient((request) async {
        if (request.method == 'GET') {
          listCalls++;
          return http.Response('down', 503);
        }
        return _json({
          'data': [
            {'b64_json': base64Encode(_png)}
          ]
        });
      });
      final provider = AiImageProvider(client: client);
      final config = openRouterConfig()..imageModel = 'openai/gpt-image-2.6-flare';

      final result = await provider.generate(config, 'p');
      expect(result.model, 'openai/gpt-image-2.6-flare');

      // A failed list isn't cached; the next lookup asks again.
      await expectLater(provider.listModels(config), throwsA(anything));
      expect(listCalls, 2);
    });

    test('a custom endpoint without a model asks the player to pick one',
        () async {
      final client = MockClient((request) async => _json({'data': []}));
      final config = AiConfig(
        aiImageGenerationEnabled: true,
        aiImageProvider: AiConfig.customProvider,
        customImageEndpoint: 'http://localhost:8080/v1',
      );
      await expectLater(
        AiImageProvider(client: client).generate(config, 'p'),
        throwsA(isA<ImageGenerationException>().having(
            (e) => e.message, 'message', contains('Choose an image model'))),
      );
    });
  });
}
