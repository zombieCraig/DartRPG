import 'dart:convert';

import 'package:dart_rpg/models/ai_config.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/journal_entry.dart';
import 'package:dart_rpg/models/session.dart';
import 'package:dart_rpg/providers/ai_config_provider.dart';
import 'package:dart_rpg/providers/ai_text_provider.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/services/ai_text/chat_backend.dart';
import 'package:dart_rpg/services/ai_text/on_device_text.dart';
import 'package:dart_rpg/services/ai_text/story_prompts.dart';
import 'package:dart_rpg/widgets/ai/ai_text_settings_widget.dart';
import 'package:dart_rpg/widgets/ai/session_recap_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../mocks/mock_game_provider.dart';
import '../mocks/shared_preferences_mock.dart';

class _RecordingGameProvider extends MockGameProvider {
  @override
  Future<JournalEntry> createJournalEntry(String content) async {
    final entry = currentSession!.createNewEntry(content);
    notifyListeners();
    return entry;
  }
}

http.Response _reply(String text) => http.Response(
      jsonEncode({
        'choices': [
          {
            'message': {'content': text},
          },
        ],
      }),
      200,
    );

void main() {
  setUp(setupSharedPreferencesMock);

  group('on-device model', () {
    AiConfig onDevice() => AiConfig(
        aiTextEnabled: true, aiTextProvider: AiConfig.onDeviceProvider);

    test('is saved and restored', () {
      final restored = AiConfig.fromJson(onDevice().toJson());
      expect(restored.aiTextProvider, AiConfig.onDeviceProvider);
    });

    test('only counts as set up in a browser', () {
      // Tests run outside a browser.
      expect(onDevice().isAiTextAvailable(), isFalse);
    });

    test('answers when the model is ready', () async {
      final seen = <String>[];
      final provider = AiTextProvider(
        onDeviceStatus: () async => OnDeviceStatus.available,
        onDevicePrompt: ({required system, required user}) async {
          seen.addAll([system, user]);
          return 'Static on the line.';
        },
      );
      final text = await provider
          .generate(onDevice(), (system: 'sys', user: 'usr'), feature: 'test');
      expect(text, 'Static on the line.');
      expect(seen, ['sys', 'usr']);
    });

    for (final (status, message) in [
      (OnDeviceStatus.downloadable, 'Download the on-device model'),
      (OnDeviceStatus.downloading, 'still downloading'),
      (OnDeviceStatus.unavailable, "can't run"),
      (OnDeviceStatus.unsupported, 'Chrome 148'),
    ]) {
      test('explains a model that is ${status.name}', () async {
        var prompted = false;
        final provider = AiTextProvider(
          onDeviceStatus: () async => status,
          onDevicePrompt: ({required system, required user}) async {
            prompted = true;
            return 'x';
          },
        );
        await expectLater(
          provider.generate(onDevice(), (system: 's', user: 'u'),
              feature: 'test'),
          throwsA(isA<AiTextException>()
              .having((e) => e.message, 'message', contains(message))),
        );
        expect(prompted, isFalse);
      });
    }

    testWidgets('settings download the model with progress', (tester) async {
      final game = Game(name: 'G')..aiConfig = onDevice();
      final gameProvider = MockGameProvider()..setCurrentGameForTest(game);
      var status = OnDeviceStatus.downloadable;
      final progress = <double>[];

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
          ChangeNotifierProvider<AiConfigProvider>(
              create: (_) => AiConfigProvider(gameProvider)),
          ChangeNotifierProvider<AiTextProvider>(
            create: (_) => AiTextProvider(
              onDeviceStatus: () async => status,
              onDeviceDownload: ({onProgress}) async {
                for (final p in [0.25, 1.0]) {
                  onProgress?.call(p);
                  progress.add(p);
                }
                status = OnDeviceStatus.available;
              },
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Builder(
                builder: (context) => AiTextSettingsWidget(
                  game: game,
                  aiConfigProvider: context.read<AiConfigProvider>(),
                  initiallyExpanded: true,
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('one-time download'), findsOneWidget);
      expect(find.textContaining('nothing is sent anywhere'), findsOneWidget);

      await tester.tap(find.text('Download model'));
      await tester.pumpAndSettle();
      expect(progress, [0.25, 1.0]);
      expect(find.textContaining('Ready.'), findsOneWidget);
      expect(find.text('Download model'), findsNothing);
    });
  });

  group('session recap', () {
    test('prompt lists entries oldest first without oracle links', () {
      final prompt = StoryPrompts.sessionRecap(
        sessionTitle: 'Night 1',
        entries: ['Broke into [Arasaka](datasworn:x).', 'Escaped.'],
        context: const StoryContext(characterName: 'Vex'),
      );
      expect(prompt.user, contains('Session: Night 1'));
      expect(prompt.user, contains('Player character: Vex'));
      expect(prompt.user.indexOf('Broke into Arasaka.'),
          lessThan(prompt.user.indexOf('Escaped.')));
      expect(prompt.user, isNot(contains('datasworn')));
    });

    test('a long session keeps its end', () {
      final prompt = StoryPrompts.sessionRecap(
        sessionTitle: 'S',
        entries: ['a' * 20000, 'FINAL SCENE'],
      );
      expect(prompt.user, contains('(earlier entries omitted)'));
      expect(prompt.user, contains('FINAL SCENE'));
      expect(prompt.user.length, lessThan(StoryPrompts.recapLimit + 1000));
    });

    testWidgets('a recap is saved as a new journal entry', (tester) async {
      final game = Game(name: 'G');
      game.aiConfig
        ..aiTextEnabled = true
        ..aiTextProvider = AiConfig.openRouterProvider
        ..setAiApiKey(AiConfig.openRouterProvider, 'k');
      final session = Session(title: 'Night 1', gameId: game.id);
      session.entries
        ..add(JournalEntry(content: 'Jacked into the corp grid.'))
        ..add(JournalEntry(content: 'Lost the trace in the darknet.'));
      game.sessions.add(session);
      final gameProvider = _RecordingGameProvider()
        ..setCurrentGameForTest(game)
        ..setCurrentSessionForTest(session);
      final requests = <http.Request>[];

      await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
          ChangeNotifierProvider<AiTextProvider>(
            create: (_) => AiTextProvider(
              client: MockClient((request) async {
                requests.add(request);
                return _reply('You slipped into the grid and out again.');
              }),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => SessionRecapDialog.show(context, session),
                child: const Text('recap'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('recap'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 journal entries'), findsOneWidget);
      expect(requests, isEmpty, reason: 'nothing is sent until asked');

      await tester.tap(find.text('Write recap'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      final sent = requests.single.body;
      expect(sent, contains('Jacked into the corp grid.'));
      expect(sent, contains('Lost the trace in the darknet.'));

      await tester.tap(find.text('Save as journal entry'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionRecapDialog), findsNothing);
      expect(session.entries.last.content,
          '**Session recap**\n\nYou slipped into the grid and out again.');
    });
  });
}
