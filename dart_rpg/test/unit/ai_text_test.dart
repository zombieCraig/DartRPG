import 'dart:convert';
import 'dart:io';

import 'package:dart_rpg/models/ai_config.dart';
import 'package:dart_rpg/models/character.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/journal_entry.dart';
import 'package:dart_rpg/models/session.dart';
import 'package:dart_rpg/providers/ai_text_provider.dart';
import 'package:dart_rpg/services/ai_text/chat_backend.dart';
import 'package:dart_rpg/services/ai_text/story_prompts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, dynamic> _reply(Object content) => {
      'choices': [
        {
          'message': {'role': 'assistant', 'content': content},
        },
      ],
    };

AiConfig _openRouterConfig({String? model}) => AiConfig(
      aiTextEnabled: true,
      aiTextProvider: AiConfig.openRouterProvider,
      textModel: model,
      aiApiKeys: {AiConfig.openRouterProvider: 'or-key'},
    );

void main() {
  group('AiConfig text settings', () {
    test('round-trips through JSON without keys', () {
      final config = AiConfig(
        aiTextEnabled: true,
        aiTextProvider: AiConfig.customProvider,
        textModel: 'llama3.2',
        customTextEndpoint: 'http://localhost:11434/v1',
        aiTextShareJournal: false,
        aiApiKeys: {AiConfig.customTextKey: 'secret'},
      );
      final json = config.toJson();
      expect(jsonEncode(json), isNot(contains('secret')));

      final restored = AiConfig.fromJson(json);
      expect(restored.aiTextEnabled, isTrue);
      expect(restored.aiTextProvider, AiConfig.customProvider);
      expect(restored.textModel, 'llama3.2');
      expect(restored.customTextEndpoint, 'http://localhost:11434/v1');
      expect(restored.aiTextShareJournal, isFalse);
    });

    test('older saves load with text off and sharing on', () {
      final restored = AiConfig.fromJson({'sentientAiEnabled': true});
      expect(restored.aiTextEnabled, isFalse);
      expect(restored.aiTextProvider, isNull);
      expect(restored.aiTextShareJournal, isTrue);
    });

    test('an unknown provider is dropped', () {
      expect(AiConfig.fromJson({'aiTextProvider': 'gemini'}).aiTextProvider,
          isNull);
    });

    test('OpenRouter is ready once it has a key, shared with images', () {
      final config = AiConfig(
          aiTextEnabled: true, aiTextProvider: AiConfig.openRouterProvider);
      expect(config.isAiTextAvailable(), isFalse);
      config.setAiApiKey(AiConfig.openRouterProvider, 'or-key');
      expect(config.isAiTextAvailable(), isTrue);
      config.aiTextEnabled = false;
      expect(config.isAiTextAvailable(), isFalse);
    });

    test('a custom endpoint needs a URL and a model, but no key', () {
      final config = AiConfig(
          aiTextEnabled: true, aiTextProvider: AiConfig.customProvider);
      config.customTextEndpoint = 'http://localhost:11434/v1';
      expect(config.isAiTextAvailable(), isFalse);
      config.textModel = 'llama3.2';
      expect(config.isAiTextAvailable(), isTrue);
      expect(config.textApiKey, isNull);
    });

    test('a custom endpoint at OpenAI falls back to the old OpenAI key', () {
      final config = AiConfig(
        aiTextEnabled: true,
        aiTextProvider: AiConfig.customProvider,
        customTextEndpoint: 'https://api.openai.com/v1',
        aiApiKeys: {'openai': 'old-key'},
      );
      expect(config.textApiKey, 'old-key');
      config.setAiApiKey(AiConfig.customTextKey, 'new-key');
      expect(config.textApiKey, 'new-key');
    });
  });

  group('ChatBackend', () {
    test('lists only OpenRouter text models, using real model data', () async {
      final fixture =
          File('test/fixtures/openrouter_text_models.json').readAsStringSync();
      late http.Request seen;
      final backend = ChatBackend.openRouter(
        'or-key',
        MockClient((request) async {
          seen = request;
          return http.Response(fixture, 200);
        }),
      );

      final models = await backend.listModels();
      final ids = models.map((m) => m.id).toSet();

      expect(seen.url.toString(), 'https://openrouter.ai/api/v1/models');
      expect(ids, contains('~anthropic/claude-haiku-latest'));
      expect(ids, contains('deepseek/deepseek-v4.1-flash-1017'));
      expect(ids, contains('~recursive/flint-latest:free'));
      // Image output, batch/TEE variants and unknown-price routers are out.
      expect(ids, isNot(contains('google/gemini-nano-banana-3')));
      expect(ids, isNot(contains('anthropic/claude-haiku-5.5:batch')));
      expect(ids, isNot(contains('~deepseek/deepseek-flash-latest:tee')));
      expect(ids, isNot(contains('~unbiased/pareto-latest')));

      final haiku =
          models.firstWhere((m) => m.id == '~anthropic/claude-haiku-latest');
      expect(haiku.priceLabel, r'$0.10 / $0.50 per M tokens');
      expect(
          models
              .firstWhere((m) => m.id == '~recursive/flint-latest:free')
              .priceLabel,
          'free');
    });

    test('custom servers list every model they report', () async {
      final backend = ChatBackend(
        baseUrl: 'http://localhost:11434/v1/',
        apiKey: null,
        isOpenRouter: false,
        client: MockClient((request) async {
          expect(request.url.toString(), 'http://localhost:11434/v1/models');
          expect(request.headers.containsKey('Authorization'), isFalse);
          return _json({
            'data': [
              {'id': 'llama3.2'},
              {'id': 'gemma3'},
            ],
          });
        }),
      );
      final models = await backend.listModels();
      expect(models.map((m) => m.id), ['gemma3', 'llama3.2']);
      expect(models.first.priceLabel, isNull);
    });

    test('sends a chat request and returns the reply', () async {
      late Map<String, dynamic> body;
      late http.Request seen;
      final backend = ChatBackend.openRouter(
        'or-key',
        MockClient((request) async {
          seen = request;
          body = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(_reply('  A ghost in the wire.  '));
        }),
      );

      final text = await backend.complete(
          model: 'm', system: 'sys', user: 'usr', maxTokens: 50);

      expect(text, 'A ghost in the wire.');
      expect(
          seen.url.toString(), 'https://openrouter.ai/api/v1/chat/completions');
      expect(seen.headers['Authorization'], 'Bearer or-key');
      expect(seen.headers['X-Title'], 'Fe-Runners Journal');
      expect(body['model'], 'm');
      expect(body['max_tokens'], 50);
      expect(body['messages'], [
        {'role': 'system', 'content': 'sys'},
        {'role': 'user', 'content': 'usr'},
      ]);
    });

    test('accepts replies split into content parts', () async {
      final backend = ChatBackend.openRouter(
        'k',
        MockClient((_) async => _json(_reply([
              {'type': 'text', 'text': 'Neon '},
              {'type': 'text', 'text': 'rain.'},
            ]))),
      );
      expect(await backend.complete(model: 'm', system: 's', user: 'u'),
          'Neon rain.');
    });

    test('decodes UTF-8 replies', () async {
      final backend = ChatBackend.openRouter(
        'k',
        MockClient((_) async => http.Response.bytes(
            utf8.encode(jsonEncode(_reply('Café — naïve…'))), 200)),
      );
      expect(await backend.complete(model: 'm', system: 's', user: 'u'),
          'Café — naïve…');
    });

    test('explains errors', () async {
      final backend = ChatBackend.openRouter(
        'k',
        MockClient((_) async => _json({
              'error': {'message': 'Insufficient credits'},
            }, 402)),
      );
      await expectLater(
        backend.complete(model: 'm', system: 's', user: 'u'),
        throwsA(isA<AiTextException>()
            .having((e) => e.message, 'message',
                'Not enough credit on the account: Insufficient credits')
            .having((e) => e.statusCode, 'status', 402)),
      );
    });

    test('an empty reply is an error', () async {
      final backend = ChatBackend.openRouter(
          'k', MockClient((_) async => _json(_reply(''))));
      await expectLater(
        backend.complete(model: 'm', system: 's', user: 'u'),
        throwsA(isA<AiTextException>()),
      );
    });

    test('an unreachable server gets a readable message', () async {
      final backend = ChatBackend(
        baseUrl: 'http://localhost:11434/v1',
        apiKey: null,
        isOpenRouter: false,
        client: MockClient((_) async => throw http.ClientException('refused')),
      );
      await expectLater(
        backend.complete(model: 'm', system: 's', user: 'u'),
        throwsA(isA<AiTextException>()
            .having((e) => e.message, 'message', contains('Could not reach'))),
      );
    });
  });

  group('AiTextProvider', () {
    test('uses the default OpenRouter model when none is chosen', () async {
      String? model;
      final provider = AiTextProvider(
        client: MockClient((request) async {
          model = (jsonDecode(request.body) as Map)['model'] as String;
          return _json(_reply('ok'));
        }),
      );
      await provider.generate(_openRouterConfig(), (system: 's', user: 'u'),
          feature: 'test');
      expect(model, ChatBackend.preferredOpenRouterModel);

      await provider.generate(
          _openRouterConfig(model: 'deepseek/x'), (system: 's', user: 'u'),
          feature: 'test');
      expect(model, 'deepseek/x');
    });

    test('refuses to call out when AI text is not set up', () async {
      var called = false;
      final provider = AiTextProvider(
        client: MockClient((_) async {
          called = true;
          return _json(_reply('ok'));
        }),
      );
      await expectLater(
        provider.generate(_openRouterConfig()..aiTextEnabled = false,
            (system: 's', user: 'u'),
            feature: 'test'),
        throwsA(isA<AiTextException>()),
      );
      expect(called, isFalse);
    });
  });

  group('StoryPrompts', () {
    test('oracle links are reduced to their labels', () {
      expect(
        plainOracleText('[Theme](datasworn:oracle_rollable:fe_runners/core/'
            'theme) + [Focus](datasworn:oracle_rollable:fe_runners/core/focus)'),
        'Theme + Focus',
      );
    });

    test('oracle prompt includes the result, details and context', () {
      final prompt = StoryPrompts.interpretOracle(
        oracleName: 'Action',
        result: 'Betray',
        details: ['Theme: [Secrets](datasworn:x)'],
        context: const StoryContext(
            characterName: 'Vex', recentJournal: 'I jacked in.'),
      );
      expect(prompt.user, contains('Oracle: Action'));
      expect(prompt.user, contains('Result: Betray'));
      expect(prompt.user, contains('Also rolled: Theme: Secrets'));
      expect(prompt.user, contains('Player character: Vex'));
      expect(prompt.user, contains('I jacked in.'));
      expect(prompt.system, contains('Fe-Runners'));
    });

    test('Sentient AI prompt uses the name and persona', () {
      final prompt = StoryPrompts.sentientAiVoice(
        outcomeType: 'Positive Combat',
        outcome: 'It disables a turret.',
        aiName: 'GHOST',
        persona: 'Trickster - speaks in riddles',
      );
      expect(prompt.user, contains('GHOST'));
      expect(prompt.user, contains('Trickster - speaks in riddles'));
      expect(prompt.user, contains('Positive Combat'));
      expect(prompt.user, contains('It disables a turret.'));
    });

    group('StoryContext.fromGame', () {
      Game gameWithJournal(String text) {
        final game = Game(name: 'G');
        final character =
            Character(name: 'Vex', handle: 'v3x', bio: 'Ex-corp.');
        game.characters.add(character);
        game.mainCharacter = character;
        final session = Session(title: 'S', gameId: game.id);
        session.entries.add(JournalEntry(content: text));
        game.sessions.add(session);
        return game;
      }

      test('uses the character and latest journal entry', () {
        final context = StoryContext.fromGame(gameWithJournal('Rain again.'));
        expect(context.characterName, 'Vex ("v3x")');
        expect(context.characterBio, 'Ex-corp.');
        expect(context.recentJournal, 'Rain again.');
      });

      test('prefers the text being written', () {
        final context = StoryContext.fromGame(gameWithJournal('Old.'),
            currentText: 'New draft.');
        expect(context.recentJournal, 'New draft.');
      });

      test('keeps only the end of long journal text', () {
        final long = 'a' * 5000 + 'THE END';
        final context = StoryContext.fromGame(gameWithJournal(long));
        expect(context.recentJournal!.length,
            StoryContext.journalLimit + 1); // plus the ellipsis
        expect(context.recentJournal, endsWith('THE END'));
      });

      test('shares nothing when the player turned sharing off', () {
        final game = gameWithJournal('Secret plans.');
        game.aiConfig.aiTextShareJournal = false;
        expect(StoryContext.fromGame(game).isEmpty, isTrue);
      });
    });
  });
}
