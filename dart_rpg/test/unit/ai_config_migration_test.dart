import 'package:dart_rpg/models/ai_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AiConfig image settings from older saves', () {
    test('OpenAI becomes a custom endpoint at api.openai.com', () {
      final config = AiConfig.fromJson({
        'aiImageGenerationEnabled': true,
        'aiImageProvider': 'openai',
        'openaiModel': 'dall-e-2',
      });

      expect(config.aiImageProvider, AiConfig.customProvider);
      expect(config.customImageEndpoint, 'https://api.openai.com/v1');
      // DALL-E is shut down, so the player picks a current model.
      expect(config.imageModel, isNull);
      expect(config.retiredImageProvider, isNull);
    });

    test('a key saved for the old OpenAI option is used for that endpoint',
        () {
      final config = AiConfig.fromJson({'aiImageProvider': 'openai'})
        ..setAiApiKey('openai', 'sk-old');
      expect(config.imageApiKey, 'sk-old');

      config.setAiApiKey(AiConfig.customProvider, 'sk-new');
      expect(config.imageApiKey, 'sk-new');

      config
        ..removeAiApiKey(AiConfig.customProvider)
        ..customImageEndpoint = 'http://localhost:8080/v1';
      expect(config.imageApiKey, isNull,
          reason: 'an OpenAI key is never sent to another server');
    });

    for (final entry in {
      'minimax': 'MiniMax',
      'stability': 'Stability AI',
      'google_imagen': 'Google Imagen',
      'fal': 'FAL.ai',
    }.entries) {
      test('${entry.key} is retired with a notice', () {
        final config = AiConfig.fromJson({
          'aiImageGenerationEnabled': true,
          'aiImageProvider': entry.key,
        });
        expect(config.aiImageProvider, isNull);
        expect(config.retiredImageProvider, entry.value);
        expect(config.aiImageGenerationEnabled, isTrue);
        expect(config.isAiImageGenerationAvailable(), isFalse);
      });
    }

    test('a per-provider artistic direction carries over', () {
      final config = AiConfig.fromJson({
        'aiImageProvider': 'minimax',
        'aiArtisticDirections': {'minimax': 'grimy neon'},
      });
      expect(config.artisticDirection, 'grimy neon');

      config.artisticDirection = 'clean vector art';
      expect(config.aiArtisticDirections, {'all': 'clean vector art'});
    });

    test('no saved direction falls back to the default', () {
      final config = AiConfig();
      expect(config.savedArtisticDirection, isNull);
      expect(config.artisticDirection, AiConfig.defaultArtisticDirection);
    });
  });

  group('isAiImageGenerationAvailable', () {
    test('OpenRouter needs a key', () {
      final config = AiConfig(
        aiImageGenerationEnabled: true,
        aiImageProvider: AiConfig.openRouterProvider,
      );
      expect(config.isAiImageGenerationAvailable(), isFalse);
      config.setAiApiKey(AiConfig.openRouterProvider, 'sk-or-1');
      expect(config.isAiImageGenerationAvailable(), isTrue);
    });

    test('a custom endpoint needs a URL and a model, not a key', () {
      final config = AiConfig(
        aiImageGenerationEnabled: true,
        aiImageProvider: AiConfig.customProvider,
        customImageEndpoint: 'http://localhost:8080/v1',
      );
      expect(config.isAiImageGenerationAvailable(), isFalse);
      config.imageModel = 'flux-local';
      expect(config.isAiImageGenerationAvailable(), isTrue);
    });

    test('nothing is available while disabled', () {
      final config = AiConfig(
        aiImageProvider: AiConfig.openRouterProvider,
        aiApiKeys: {'openrouter': 'k'},
      );
      expect(config.isAiImageGenerationAvailable(), isFalse);
    });
  });
}
