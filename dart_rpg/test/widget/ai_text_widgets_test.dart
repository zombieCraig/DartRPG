import 'dart:convert';

import 'package:dart_rpg/models/ai_config.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/models/journal_entry.dart';
import 'package:dart_rpg/models/oracle.dart';
import 'package:dart_rpg/models/session.dart';
import 'package:dart_rpg/providers/ai_config_provider.dart';
import 'package:dart_rpg/providers/ai_text_provider.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/services/ai_text/story_prompts.dart';
import 'package:dart_rpg/widgets/ai/ai_suggestion_panel.dart';
import 'package:dart_rpg/widgets/ai/ai_text_settings_widget.dart';
import 'package:dart_rpg/widgets/oracles/oracle_result_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../mocks/mock_game_provider.dart';
import '../mocks/shared_preferences_mock.dart';

http.Response _reply(String text, [int status = 200]) => http.Response(
      jsonEncode(status == 200
          ? {
              'choices': [
                {
                  'message': {'content': text},
                },
              ],
            }
          : {
              'error': {'message': text},
            }),
      status,
    );

void main() {
  late MockGameProvider gameProvider;
  late Game game;
  late List<http.Request> requests;
  late http.Response Function() respond;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = MockGameProvider();
    game = Game(name: 'Test');
    gameProvider.setCurrentGameForTest(game);
    requests = [];
    respond = () => _reply('The broker sold you out.');
  });

  void enableAiText() {
    game.aiConfig
      ..aiTextEnabled = true
      ..aiTextProvider = AiConfig.openRouterProvider
      ..setAiApiKey(AiConfig.openRouterProvider, 'or-key');
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<AiConfigProvider>(
            create: (_) => AiConfigProvider(gameProvider)),
        ChangeNotifierProvider<AiTextProvider>(
          create: (_) => AiTextProvider(
            client: MockClient((request) async {
              requests.add(request);
              return respond();
            }),
          ),
        ),
      ],
      child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child))),
    ));
  }

  Widget panel({void Function(String)? onInsert}) => AiSuggestionPanel(
        buttonLabel: 'Interpret with AI',
        feature: 'test',
        buildPrompt: (context) => StoryPrompts.interpretOracle(
            oracleName: 'Action', result: 'Betray', context: context),
        onInsert: onInsert,
      );

  Future<void> generate(WidgetTester tester) async {
    await tester.tap(find.text('Interpret with AI'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  group('AiSuggestionPanel', () {
    testWidgets('is hidden unless AI text is set up', (tester) async {
      await pump(tester, panel(onInsert: (_) {}));
      expect(find.text('Interpret with AI'), findsNothing);

      game.aiConfig
        ..aiTextEnabled = true
        ..aiTextProvider = AiConfig.openRouterProvider;
      await pump(tester, panel(onInsert: (_) {}));
      expect(find.text('Interpret with AI'), findsNothing,
          reason: 'no key yet');
    });

    testWidgets('shows a suggestion and inserts it as a quote', (tester) async {
      enableAiText();
      String? inserted;
      await pump(
          tester,
          panel(
              onInsert: (t) => inserted = AiSuggestionPanel.asJournalQuote(t)));

      await generate(tester);
      expect(find.text('The broker sold you out.'), findsOneWidget);
      expect(inserted, isNull, reason: 'nothing is added until chosen');

      await tester.tap(find.text('Insert'));
      await tester.pumpAndSettle();
      expect(inserted, '\n\n> The broker sold you out.\n\n');
      expect(find.text('The broker sold you out.'), findsNothing);
      expect(find.text('Interpret with AI'), findsOneWidget);
    });

    testWidgets('regenerate asks again and discard clears', (tester) async {
      enableAiText();
      await pump(tester, panel(onInsert: (_) {}));
      await generate(tester);

      respond = () => _reply('A drone circles twice.');
      await tester.tap(find.text('Regenerate'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(requests, hasLength(2));
      expect(find.text('A drone circles twice.'), findsOneWidget);

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('A drone circles twice.'), findsNothing);
    });

    testWidgets('offers Copy when there is nowhere to insert', (tester) async {
      enableAiText();
      await pump(tester, panel());
      await generate(tester);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Insert'), findsNothing);
    });

    testWidgets('shows the service error', (tester) async {
      enableAiText();
      respond = () => _reply('Insufficient credits', 402);
      await pump(tester, panel(onInsert: (_) {}));
      await generate(tester);
      expect(
          find.text('Not enough credit on the account: Insufficient credits'),
          findsOneWidget);
      expect(find.text('Interpret with AI'), findsOneWidget);
    });

    testWidgets('sends journal text only when sharing is on', (tester) async {
      enableAiText();
      final session = Session(title: 'S', gameId: game.id);
      session.entries.add(JournalEntry(content: 'Secret plans for the vault.'));
      game.sessions.add(session);

      await pump(tester, panel(onInsert: (_) {}));
      await generate(tester);
      expect(requests.last.body, contains('Secret plans for the vault.'));

      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      game.aiConfig.aiTextShareJournal = false;
      await generate(tester);
      expect(requests, hasLength(2));
      expect(requests.last.body, isNot(contains('Secret plans')));
    });
  });

  testWidgets('oracle result dialog interprets the roll', (tester) async {
    enableAiText();
    final table = OracleTable(
        id: 'action', name: 'Action', rows: const [], diceFormat: '1d100');
    final roll =
        OracleRoll(oracleName: 'Action', dice: const [42], result: 'Betray');
    String? inserted;
    await pump(
      tester,
      OracleResultView(
        table: table,
        oracleRoll: roll,
        onClose: () {},
        onRollAgain: () {},
        onAddToJournal: (_) {},
        onInsertText: (t) => inserted = t,
      ),
    );

    await generate(tester);
    final sent = jsonDecode(requests.single.body) as Map;
    expect(jsonEncode(sent['messages']), contains('Result: Betray'));

    await tester.tap(find.text('Insert'));
    await tester.pumpAndSettle();
    expect(inserted, '\n\n> The broker sold you out.\n\n');
  });

  group('AiTextSettingsWidget', () {
    testWidgets('turning on and choosing OpenRouter saves to the game',
        (tester) async {
      await pump(
        tester,
        Builder(
          builder: (context) => AiTextSettingsWidget(
            game: game,
            aiConfigProvider: context.read<AiConfigProvider>(),
            initiallyExpanded: true,
          ),
        ),
      );
      expect(find.text('Disabled'), findsOneWidget);

      await tester.tap(find.text('Enable AI Text'));
      await tester.pumpAndSettle();
      expect(game.aiConfig.aiTextEnabled, isTrue);
      expect(find.text('Needs setup'), findsOneWidget);

      await tester.tap(find.text('OpenRouter'));
      await tester.pumpAndSettle();
      expect(game.aiConfig.aiTextProvider, AiConfig.openRouterProvider);

      await tester.enterText(
          find.widgetWithText(TextField, 'OpenRouter API key'), 'or-key');
      await tester.tap(find.text('Save key'));
      await tester.pumpAndSettle();
      expect(game.aiConfig.getAiApiKey(AiConfig.openRouterProvider), 'or-key');
      expect(find.text('Ready'), findsOneWidget);
      expect(find.text('Connected to OpenRouter'), findsOneWidget);
    });

    testWidgets('a local server needs only a URL and model', (tester) async {
      game.aiConfig
        ..aiTextEnabled = true
        ..aiTextProvider = AiConfig.customProvider;
      await pump(
        tester,
        Builder(
          builder: (context) => AiTextSettingsWidget(
            game: game,
            aiConfigProvider: context.read<AiConfigProvider>(),
            initiallyExpanded: true,
          ),
        ),
      );
      await tester.enterText(find.widgetWithText(TextField, 'Server URL'),
          'http://localhost:11434/v1');
      await tester.enterText(
          find.widgetWithText(TextField, 'Model'), 'llama3.2');
      await tester.pumpAndSettle();

      expect(game.aiConfig.customTextEndpoint, 'http://localhost:11434/v1');
      expect(game.aiConfig.textModel, 'llama3.2');
      expect(game.aiConfig.isAiTextAvailable(), isTrue);
      expect(find.text('Ready'), findsOneWidget);
    });
  });
}
