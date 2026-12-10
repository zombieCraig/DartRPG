import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'dart:convert';

import 'package:dart_rpg/models/ai_config.dart';
import 'package:dart_rpg/models/game.dart';
import 'package:dart_rpg/providers/ai_text_provider.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dart_rpg/providers/ai_config_provider.dart';
import 'package:dart_rpg/providers/datasworn_provider.dart';
import 'package:dart_rpg/providers/game_provider.dart';
import 'package:dart_rpg/widgets/sentient_ai_dialog.dart';
import '../mocks/shared_preferences_mock.dart';
import '../mocks/mock_game_provider.dart';
import '../mocks/mock_datasworn_provider.dart';

void main() {
  late MockGameProvider gameProvider;
  late Game game;

  setUp(() {
    setupSharedPreferencesMock();
    gameProvider = MockGameProvider();
    game = Game(name: 'Test');
    gameProvider.setCurrentGameForTest(game);
  });

  Future<void> trigger(WidgetTester tester,
      {DataswornProvider? datasworn}) async {
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(
            value: datasworn ?? MockDataswornProvider()),
        ChangeNotifierProvider<AiConfigProvider>(
            create: (_) => AiConfigProvider(gameProvider)),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () =>
                  SentientAiDialog.handleTrigger(context, onOutcome: (_) {}),
              child: const Text('roll'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('roll'));
    await tester.pumpAndSettle();
  }

  testWidgets('does nothing when the Sentient AI is turned off',
      (tester) async {
    game.aiConfig.sentientAiEnabled = false;
    await trigger(tester);
    expect(find.byType(SentientAiDialog), findsNothing);
  });

  testWidgets('shows the dialog with the configured AI name', (tester) async {
    game.aiConfig.sentientAiEnabled = true;
    game.aiConfig.sentientAiName = 'GHOST';
    await trigger(tester);
    expect(find.byType(SentientAiDialog), findsOneWidget);
    expect(find.text('GHOST has appeared!'), findsOneWidget);
  });

  // MoveDialog closes its move picker and hands the picker's own context to
  // the roll flow; by the time the player picks an AI outcome that context
  // is gone. The outcome must still reach the journal.
  testWidgets('delivers the AI outcome after the triggering dialog closed',
      (tester) async {
    game.aiConfig.sentientAiEnabled = true;
    game.aiConfig.sentientAiName = 'GHOST';
    final datasworn = DataswornProvider();
    await tester
        .runAsync(() => datasworn.loadDatasworn('assets/data/fe_runners.json'));

    String? outcome;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(value: datasworn),
        ChangeNotifierProvider<AiConfigProvider>(
            create: (_) => AiConfigProvider(gameProvider)),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (screenContext) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: screenContext,
                builder: (pickerContext) => TextButton(
                  onPressed: () {
                    Navigator.pop(pickerContext);
                    SentientAiDialog.handleTrigger(pickerContext,
                        onOutcome: (text) => outcome = text);
                  },
                  child: const Text('roll'),
                ),
              ),
              child: const Text('open picker'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open picker'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('roll'));
    await tester.pumpAndSettle();

    expect(find.text('roll'), findsNothing); // picker gone
    await tester.tap(find.text('Positive Explorative'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(outcome, contains('**AI Outcome:**'));
  });

  // With AI text set up the outcome is rolled inside the dialog, so the
  // AI can speak before anything goes into the journal.
  testWidgets('with AI text, the AI speaks before the outcome is added',
      (tester) async {
    game.aiConfig
      ..sentientAiEnabled = true
      ..sentientAiName = 'GHOST'
      ..sentientAiPersona = 'Trickster - speaks in riddles'
      ..aiTextEnabled = true
      ..aiTextProvider = AiConfig.openRouterProvider
      ..setAiApiKey(AiConfig.openRouterProvider, 'or-key');
    final datasworn = DataswornProvider();
    await tester
        .runAsync(() => datasworn.loadDatasworn('assets/data/fe_runners.json'));

    final requests = <http.Request>[];
    String? outcome;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<GameProvider>.value(value: gameProvider),
        ChangeNotifierProvider<DataswornProvider>.value(value: datasworn),
        ChangeNotifierProvider<AiConfigProvider>(
            create: (_) => AiConfigProvider(gameProvider)),
        ChangeNotifierProvider<AiTextProvider>(
          create: (_) => AiTextProvider(
            client: MockClient((request) async {
              requests.add(request);
              return http.Response(
                  jsonEncode({
                    'choices': [
                      {
                        'message': {
                          'content': 'What is locked can still sing.'
                        },
                      },
                    ],
                  }),
                  200);
            }),
          ),
        ),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => SentientAiDialog.handleTrigger(context,
                  onOutcome: (text) => outcome = text),
              child: const Text('roll'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('roll'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Positive Explorative'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(outcome, isNull, reason: 'nothing added until the player chooses');
    expect(find.byType(SentientAiDialog), findsOneWidget);

    final speak = find.text('Let GHOST speak');
    await tester.ensureVisible(speak);
    await tester.tap(speak);
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    final sent = jsonEncode(jsonDecode(requests.single.body)['messages']);
    expect(sent, contains('GHOST'));
    expect(sent, contains('Trickster - speaks in riddles'));
    expect(sent, contains('Positive Explorative'));

    await tester.ensureVisible(find.text('Use'));
    await tester.tap(find.text('Use'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add to Journal'));
    await tester.tap(find.text('Add to Journal'));
    await tester.pumpAndSettle();

    expect(find.byType(SentientAiDialog), findsNothing);
    expect(outcome, contains('**AI Outcome:**'));
    expect(outcome, contains('> **GHOST:** What is locked can still sing.'));
  });
}
